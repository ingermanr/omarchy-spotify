#!/usr/bin/env bash
# Status exposes the MPRIS album art URL so the panel can show a thumbnail.
# Only https URLs are passed through: anything else (file://, data:, ...)
# is dropped so the panel never loads local files named by the player.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# fake_gdbus <artUrl>: answer Metadata and PlaybackStatus like Spotify does.
fake_gdbus() {
  local art="$1" art_entry=""
  if [[ -n "$art" ]]; then art_entry=", 'mpris:artUrl': <'$art'>"; fi
  cat >"$SCRATCH/bin/gdbus" <<GD
#!/usr/bin/env bash
case "\$*" in
  *Metadata*) echo "({'mpris:trackid': <'/com/spotify/track/x'>, 'xesam:title': <'Song T'>, 'xesam:artist': <['Artist A']>, 'xesam:album': <'Album B'>$art_entry},)" ;;
  *PlaybackStatus*) echo "(<'Playing'>,)" ;;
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

fake_gdbus "https://i.scdn.co/image/ab67616d0000b273abc"
run "$HELPER" status
expect "https art" art "https://i.scdn.co/image/ab67616d0000b273abc"
expect "title still reported" title "Song T"
expect "artist still reported" artist "Artist A"
expect "album still reported" album "Album B"

for bad in "file:///etc/passwd" "http://i.scdn.co/image/abc" "data:image/png;base64,AAAA" \
    "https://example.com/huge.jpg" "https://i.scdn.co.example.com/image/abc"; do
  fake_gdbus "$bad"
  run "$HELPER" status
  expect "art not from the Spotify CDN is dropped ($bad)" art ""
done

fake_gdbus ""
run "$HELPER" status
expect "missing art" art ""
expect "title without art" title "Song T"

finish "status exposes album art from the Spotify CDN only"
