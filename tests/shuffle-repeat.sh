#!/usr/bin/env bash
# `shuffle` toggles the MPRIS Shuffle property, `repeat` cycles LoopStatus
# None -> Playlist -> Track -> None, and `status` reports both so the panel can
# show them. Nothing is set when Spotify is not running.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

SET_LOG="$SCRATCH/gdbus-set.log"

# fake_gdbus <shuffle|absent> <loop>: answer like Spotify; record every Set.
fake_gdbus() {
  local shuffle="$1" loop="$2"
  : >"$SET_LOG"
  cat >"$SCRATCH/bin/gdbus" <<GD
#!/usr/bin/env bash
[[ "$shuffle" == absent ]] && exit 1
case "\$*" in
  *Properties.Set*) printf '%s %s\n' "\${@: -2:1}" "\${@: -1}" >>"$SET_LOG"; echo "()" ;;
  *Metadata*) echo "({'xesam:title': <'Song T'>, 'xesam:artist': <['Artist A']>},)" ;;
  *PlaybackStatus*) echo "(<'Playing'>,)" ;;
  *Shuffle*) echo "(<$shuffle>,)" ;;
  *LoopStatus*) echo "(<'$loop'>,)" ;;
esac
GD
  chmod +x "$SCRATCH/bin/gdbus"
}

expect_set() {
  local label="$1" want="$2" got
  got="$(cat "$SET_LOG")"
  if [[ "$got" != "$want" ]]; then
    echo "FAIL: $label: set '${got}', expected '${want}'"
    fail=1
  fi
}

field() { "$REAL_PYTHON" -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], "<missing>"))' "$OUT_LOG" "$1"; }
expect() {
  local label="$1" key="$2" want="$3" got
  got="$(field "$key")"
  if [[ "$got" != "$want" ]]; then
    echo "FAIL: $label: $key is '$got', expected '$want'"
    fail=1
  fi
}

fake_gdbus false None
run "$HELPER" shuffle
expect_set "shuffle off turns on" "Shuffle <true>"

fake_gdbus true None
run "$HELPER" shuffle
expect_set "shuffle on turns off" "Shuffle <false>"

fake_gdbus false None
run "$HELPER" repeat
expect_set "repeat none -> playlist" "LoopStatus <'Playlist'>"

fake_gdbus false Playlist
run "$HELPER" repeat
expect_set "repeat playlist -> track" "LoopStatus <'Track'>"

fake_gdbus false Track
run "$HELPER" repeat
expect_set "repeat track -> none" "LoopStatus <'None'>"

fake_gdbus false Weird
run "$HELPER" repeat
expect_set "unknown loop status sets nothing" ""

fake_gdbus absent None
run "$HELPER" shuffle
expect_set "shuffle with Spotify not running sets nothing" ""
run "$HELPER" repeat
expect_set "repeat with Spotify not running sets nothing" ""

fake_gdbus true Track
run "$HELPER" status
expect "status shuffle" shuffle True
expect "status loop" loop Track
expect "status title still reported" title "Song T"

fake_gdbus false Weird
run "$HELPER" status
expect "status unknown loop" loop None

finish "shuffle toggles and repeat cycles the MPRIS loop status"
