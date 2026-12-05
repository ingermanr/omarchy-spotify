#!/usr/bin/env bash
# `top-tracks <artist id>` lists the artist's best-known songs through track
# search: Spotify removed GET /artists/{id}/top-tracks for development-mode
# apps in March 2026. Results are filtered by artist id, so a namesake's
# songs never show up.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" top-tracks abc123
check_in_output "the artist's song" "$PRIVATE_TRACK for tok-USER"
check_not_in_output "a namesake's song" "NAMESAKE-TRACK"
check_not_in_output "an error" '"error"'
grep -q "/v1/artists/abc123 " "$HTTP_LOG" || { echo "FAIL: the artist name was not looked up by id"; fail=1; }
grep -q 'v1/search?q=artist%3A%22Name%20of%20abc123%22&type=track' "$HTTP_LOG" \
  || { echo "FAIL: tracks were not searched by the quoted artist name"; sed 's/^/  /' "$HTTP_LOG"; fail=1; }
if grep -q "top-tracks" "$HTTP_LOG"; then echo "FAIL: the removed top-tracks endpoint is still called"; fail=1; fi

finish "artist songs come from track search, filtered by artist id"
