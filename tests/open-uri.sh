#!/usr/bin/env bash
# `open-uri <uri>` opens the URI in the running client through MPRIS OpenUri,
# or starts Spotify with it when the client is not running.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

OPEN_LOG="$SCRATCH/openuri.log"
SPOTIFY_LOG="$SCRATCH/spotify.log"
URI="spotify:playlist:37i9dQZF1DXcBWIGoYBM5M"

# fake_env <running|stopped>
fake_env() {
  local owner=false
  [[ "$1" == running ]] && owner=true
  : >"$OPEN_LOG"
  : >"$SPOTIFY_LOG"
  cat >"$SCRATCH/bin/gdbus" <<GD
#!/usr/bin/env bash
case "\$*" in
  *NameHasOwner*) echo "($owner,)" ;;
  *OpenUri*) printf '%s\n' "\${@: -1}" >>"$OPEN_LOG"; echo "()" ;;
esac
GD
  cat >"$SCRATCH/bin/spotify" <<SP
#!/usr/bin/env bash
printf 'spotify %s\n' "\$*" >>"$SPOTIFY_LOG"
SP
  chmod +x "$SCRATCH/bin/gdbus" "$SCRATCH/bin/spotify"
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

fake_env running
run "$HELPER" open-uri "$URI"
expect "running: no shell error" "$(cat "$OUT_LOG")" ""
expect "running: opened through MPRIS" "$(cat "$OPEN_LOG")" "$URI"

fake_env stopped
run "$HELPER" open-uri "$URI"
expect "stopped: no shell error" "$(cat "$OUT_LOG")" ""
expect "stopped: Spotify started with the URI" "$(spotify_calls)" "spotify $URI"

fake_env running
run "$HELPER" open-uri ""
expect "empty URI: nothing opened" "$(cat "$OPEN_LOG")" ""

# play-uri without a usable token opens the chosen song of a playlist in the
# client, not the whole playlist.
fake_env running
run "$HELPER" play-uri spotify:playlist:p spotify:track:pt
expect "play-uri fallback: no shell error" "$(cat "$OUT_LOG")" ""
expect "play-uri fallback: the chosen song opened" "$(cat "$OPEN_LOG")" "spotify:track:pt"

fake_env running
run "$HELPER" play-uri spotify:playlist:p
expect "play-uri fallback: the playlist opened" "$(cat "$OPEN_LOG")" "spotify:playlist:p"

finish "open-uri opens the URI in the client or starts Spotify with it, and play-uri falls back to it"
