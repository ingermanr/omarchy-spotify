#!/usr/bin/env bash
# `search` asks Spotify for tracks, artists and playlists in one call, at most
# 5 of each, and returns them grouped. Entries Spotify leaves null and URIs
# that are not plain Spotify IDs of the expected type are dropped, since URIs
# end up in the JSON body that `play-uri` sends.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cat >"$SCRATCH/bin/curl" <<EOF
#!/usr/bin/env bash
cfg=\$(cat)
printf '%s\n' "\$cfg" >>"$STDIN_LOG"
cat <<'JSON'
{
  "tracks": {"items": [
    {"name": "Creep", "artists": [{"name": "Radiohead"}], "album": {"name": "Pablo Honey"}, "uri": "spotify:track:6b2oQwSGFkzsMtQruIWm2p", "id": "6b2oQwSGFkzsMtQruIWm2p"},
    {"name": "Bad", "artists": [{"name": "X"}], "album": {"name": "Y"}, "uri": "spotify:track:abc\"}, \"x\": \"1", "id": "bad"}
  ]},
  "artists": {"items": [
    {"name": "Radiohead", "uri": "spotify:artist:4Z8W4fKeB5YxbusRsdQVPb", "id": "4Z8W4fKeB5YxbusRsdQVPb"},
    null,
    {"name": "Wrong type", "uri": "spotify:track:4Z8W4fKeB5YxbusRsdQVPb", "id": "x"}
  ]},
  "playlists": {"items": [
    null,
    {"name": "This Is Radiohead", "owner": {"display_name": "Spotify"}, "uri": "spotify:playlist:37i9dQZF1DZ06evO3nMr04", "id": "37i9dQZF1DZ06evO3nMr04"}
  ]}
}
JSON
EOF
chmod +x "$SCRATCH/bin/curl"

run env SPOTIFY_ACCESS_TOKEN=tok-A "$HELPER" search radiohead

expect() {
  local label="$1" got="$2" want="$3"
  if [[ "$got" != "$want" ]]; then
    printf 'FAIL: %s\n  got:      %s\n  expected: %s\n' "$label" "$got" "$want"
    fail=1
  fi
}

expect "one call for all three types, 5 each" \
  "$(grep -o 'type=[^&"]*&limit=[0-9]*' "$STDIN_LOG")" "type=track%2Cartist%2Cplaylist&limit=5"
expect "tracks" "$(jq -c '[.tracks[] | [.name, .artist, .uri]]' "$OUT_LOG")" \
  '[["Creep","Radiohead","spotify:track:6b2oQwSGFkzsMtQruIWm2p"]]'
expect "artists: nulls and other types dropped" "$(jq -c '[.artists[] | [.name, .uri]]' "$OUT_LOG")" \
  '[["Radiohead","spotify:artist:4Z8W4fKeB5YxbusRsdQVPb"]]'
expect "playlists: nulls dropped, owner kept" "$(jq -c '[.playlists[] | [.name, .owner, .uri]]' "$OUT_LOG")" \
  '[["This Is Radiohead","Spotify","spotify:playlist:37i9dQZF1DZ06evO3nMr04"]]'

finish "search returns tracks, artists and playlists grouped"
