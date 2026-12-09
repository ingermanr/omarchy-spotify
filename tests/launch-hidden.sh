#!/usr/bin/env bash
# `launch` starts Spotify on a hidden Hyprland special workspace (Lua dispatcher
# first, the classic one as fallback, a plain start outside Hyprland), ignoring
# the activation request Spotify sends once loaded so the workspace stays hidden,
# and does nothing when Spotify is already started. `show` brings the Spotify window to
# the active workspace and focuses it, or starts Spotify visibly when it is not
# started yet.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

HYPR_LOG="$SCRATCH/hyprctl.log"
SPOTIFY_LOG="$SCRATCH/spotify.log"
ADDR="0x55d1c0ffee"

# fake_env <running|stopped> <lua|legacy>: Spotify's MPRIS name and process,
# and a hyprctl that accepts Lua dispatchers (0.57+) or only classic ones.
fake_env() {
  local state="$1" dialect="$2" owner=false
  [[ "$state" == running ]] && owner=true
  : >"$HYPR_LOG"
  : >"$SPOTIFY_LOG"
  cat >"$SCRATCH/bin/gdbus" <<GD
#!/usr/bin/env bash
case "\$*" in
  *NameHasOwner*) echo "($owner,)" ;;
esac
GD
  cat >"$SCRATCH/bin/pgrep" <<PG
#!/usr/bin/env bash
[[ "$state" == running ]]
PG
  cat >"$SCRATCH/bin/spotify" <<SP
#!/usr/bin/env bash
printf 'spotify %s\n' "\$*" >>"$SPOTIFY_LOG"
SP
  cat >"$SCRATCH/bin/hyprctl" <<HY
#!/usr/bin/env bash
case "\$1" in
  clients) echo '[{"class": "kitty", "address": "0x1"}, {"class": "Spotify", "address": "$ADDR"}]' ;;
  activeworkspace) echo '{"id": 3, "name": "3"}' ;;
  dispatch)
    shift
    printf '%s\n' "\$*" >>"$HYPR_LOG"
    case "$dialect:\$1" in
      legacy:hl.*) echo "error: invalid dispatcher" ;;
      lua:hl.*|legacy:*) echo ok ;;
      *) echo "error: invalid dispatcher" ;;
    esac
    ;;
esac
HY
  chmod +x "$SCRATCH/bin/gdbus" "$SCRATCH/bin/pgrep" "$SCRATCH/bin/spotify" "$SCRATCH/bin/hyprctl"
}

# Spotify is started in the background, so give the shim a moment to record.
spotify_calls() {
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    [[ -s "$SPOTIFY_LOG" ]] && break
    sleep 0.1
  done
  cat "$SPOTIFY_LOG"
}

expect() {
  local label="$1" got="$2" want="$3"
  if [[ "$got" != "$want" ]]; then
    printf 'FAIL: %s\n  got:      %s\n  expected: %s\n' "$label" "$got" "$want"
    fail=1
  fi
}

in_hypr() { run env HYPRLAND_INSTANCE_SIGNATURE=test "$@"; }
no_hypr() { run env -u HYPRLAND_INSTANCE_SIGNATURE "$@"; }

fake_env stopped lua
in_hypr "$HELPER" launch
expect "launch (Lua): hidden exec" "$(cat "$HYPR_LOG")" \
  'hl.dsp.exec_cmd("spotify", { workspace = "special:spotify silent", suppress_event = "activate activatefocus maximize" })'
expect "launch (Lua): no visible start" "$(spotify_calls)" ""

fake_env stopped legacy
in_hypr "$HELPER" launch
expect "launch (classic): falls back to the classic exec" "$(sed -n 2p "$HYPR_LOG")" \
  'exec [workspace special:spotify silent; suppressevent activate activatefocus maximize] spotify'
expect "launch (classic): no visible start" "$(spotify_calls)" ""

fake_env stopped lua
no_hypr "$HELPER" launch
expect "launch outside Hyprland: plain start" "$(spotify_calls)" "spotify "
expect "launch outside Hyprland: hyprctl untouched" "$(cat "$HYPR_LOG")" ""

fake_env running lua
in_hypr "$HELPER" launch
expect "launch when started: no dispatch" "$(cat "$HYPR_LOG")" ""
expect "launch when started: no second start" "$(spotify_calls)" ""

fake_env running lua
in_hypr "$HELPER" show
expect "show (Lua): move and focus the window" "$(cat "$HYPR_LOG")" \
  "hl.dsp.window.move({ workspace = \"3\", follow = true, window = \"address:$ADDR\" })
hl.dsp.focus({ window = \"address:$ADDR\" })"

fake_env running legacy
in_hypr "$HELPER" show
expect "show (classic): classic move and focus" "$(sed -n '2p;4p' "$HYPR_LOG")" \
  "movetoworkspace 3,address:$ADDR
focuswindow address:$ADDR"

fake_env stopped lua
in_hypr "$HELPER" show
expect "show when stopped: visible start" "$(spotify_calls)" "spotify "
expect "show when stopped: no dispatch" "$(cat "$HYPR_LOG")" ""

finish "launch starts Spotify hidden and show brings its window forward"
