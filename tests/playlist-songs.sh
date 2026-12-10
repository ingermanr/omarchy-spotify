#!/usr/bin/env bash
# `playlist-tracks <id>` lists the songs of a playlist through
# GET /playlists/{id}/items (Spotify removed /playlists/{id}/tracks in February
# 2026), and explains when Spotify refuses a playlist that is not yours.
# `play-uri <playlist> <track>` starts the playlist at that song so it keeps
# playing the playlist afterwards.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# The songs of a playlist: only real songs, from the items endpoint.
: >"$HTTP_LOG"
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" playlist-tracks p
check_in_output "the playlist's song" "$PRIVATE_TRACK in playlist for tok-USER"
check_not_in_output "a local file" "LOCAL-FILE"
check_not_in_output "a podcast episode" "PODCAST-EPISODE"
check_not_in_output "an error" '"error"'
jq -e '.tracks | length == 1 and .[0].uri == "spotify:track:pt" and .[0].artist == "A"' "$OUT_LOG" >/dev/null \
  || { echo "FAIL: unexpected tracks:"; sed 's/^/  /' "$OUT_LOG"; fail=1; }
grep -q "/v1/playlists/p/items?limit=20" "$HTTP_LOG" \
  || { echo "FAIL: the items endpoint was not requested with limit=20"; sed 's/^/  /' "$HTTP_LOG"; fail=1; }
if grep -q "/tracks" "$HTTP_LOG"; then echo "FAIL: the removed /tracks endpoint is still called"; fail=1; fi

# Someone else's playlist: say why there are no songs.
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" playlist-tracks NOTMINE
check_in_output "not-yours message" "Spotify does not share the songs of this playlist."

# Without a user token: offer the login and call nothing.
: >"$HTTP_LOG"
run SPOTIFY_CLIENT_ID="cid" SPOTIFY_CLIENT_SECRET="csecret" "$HELPER" playlist-tracks p
check_in_output "login needed" "Log in to Spotify to see your playlists"
jq -e '.login == true' "$OUT_LOG" >/dev/null || { echo "FAIL: login not offered"; fail=1; }
[[ ! -s "$HTTP_LOG" ]] || { echo "FAIL: requested without a user token"; fail=1; }

# Without an id.
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" playlist-tracks
check_in_output "missing id" "missing playlist id"

# Playing a song of a playlist starts the playlist at that song.
: >"$ARGV_LOG"
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" play-uri spotify:playlist:p spotify:track:pt
grep -qF '"context_uri":"spotify:playlist:p","offset":{"uri":"spotify:track:pt"}' "$ARGV_LOG" \
  || { echo "FAIL: playlist not started at the song:"; grep "me/player/play" "$ARGV_LOG" | sed 's/^/  /'; fail=1; }

# play-uri with one argument keeps its previous bodies.
: >"$ARGV_LOG"
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" play-uri spotify:track:t
grep -qF -- '-d {"uris": ["spotify:track:t"]}' "$ARGV_LOG" || { echo "FAIL: single track body changed"; fail=1; }
: >"$ARGV_LOG"
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" play-uri spotify:playlist:p
grep -qF -- '-d {"context_uri": "spotify:playlist:p"}' "$ARGV_LOG" || { echo "FAIL: context body changed"; fail=1; }

finish "playlist songs come from the items endpoint and play inside the playlist"
