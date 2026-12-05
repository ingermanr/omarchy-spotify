#!/usr/bin/env bash
# Status reports the playback position and the track length in milliseconds,
# from MPRIS Position and mpris:length (both in microseconds), so the panel can
# draw a progress bar. Missing or malformed values become 0.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# fake_gdbus <length entry> <Position answer>: answer like Spotify does.
fake_gdbus() {
  local length_entry="$1" position="$2"
  cat >"$SCRATCH/bin/gdbus" <<GD
#!/usr/bin/env bash
case "\$*" in
  *Metadata*) echo "({'mpris:trackid': <'/com/spotify/track/x'>, 'xesam:title': <'Song T'>, 'xesam:artist': <['Artist A']>$length_entry},)" ;;
  *PlaybackStatus*) echo "(<'Paused'>,)" ;;
  *Position*) echo "$position" ;;
esac
GD
  chmod +x "$SCRATCH/bin/gdbus"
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

fake_gdbus ", 'mpris:length': <uint64 212653000>" "(<int64 31994000>,)"
run "$HELPER" status
expect "position" position_ms 31994
expect "length" length_ms 212653
expect "title still reported" title "Song T"
expect "paused still reported" playing False

fake_gdbus "" ""
run "$HELPER" status
expect "missing position" position_ms 0
expect "missing length" length_ms 0
expect "title without progress" title "Song T"

fake_gdbus ", 'mpris:length': <'long'>" "(<'soon'>,)"
run "$HELPER" status
expect "malformed position" position_ms 0
expect "malformed length" length_ms 0

fake_gdbus ", 'mpris:length': <int64 -5>" "(<int64 -1000>,)"
run "$HELPER" status
expect "negative position" position_ms 0
expect "negative length" length_ms 0

finish "status reports position and length in milliseconds"
