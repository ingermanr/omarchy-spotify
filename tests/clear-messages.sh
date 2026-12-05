#!/usr/bin/env bash
# Messages name the plugin settings a user can actually change, and Spotify
# API failures are explained instead of shown as raw HTTP or parse errors.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

NEED_CREDS="set Spotify Client ID and Spotify Client Secret, or Spotify Access Token, in the plugin settings"

# no_creds <args...>: run the helper with no Spotify credentials at all.
no_creds() {
  env -u SPOTIFY_ACCESS_TOKEN -u SPOTIFY_CLIENT_ID -u SPOTIFY_CLIENT_SECRET -u SPOTIFY_ARTISTS \
    PATH="$SCRATCH/bin:$PATH" PYTHONPATH="$SCRATCH/py" XDG_RUNTIME_DIR="$SCRATCH/run" XDG_STATE_HOME="$SCRATCH/state" \
    https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 \
    "$HELPER" "$@" >"$OUT_LOG" 2>&1 || true
}

for args in "search radiohead" "artists" "top-tracks abc123"; do
  # shellcheck disable=SC2086
  no_creds $args
  check_in_output "settings named for '$args'" "$NEED_CREDS"
  check_not_in_output "env var names for '$args'" "SPOTIFY_CLIENT_ID/SECRET"
done

# Top artists need a user token; client credentials alone get guidance, no request.
: >"$HTTP_LOG"
run SPOTIFY_CLIENT_ID="cid" SPOTIFY_CLIENT_SECRET="csecret" SPOTIFY_ARTISTS="" "$HELPER" artists
check_in_output "top artists guidance" "Set Main artists in the plugin settings, or log in to Spotify to load your top artists."
if grep -q "me/top" "$HTTP_LOG"; then echo "FAIL: /me/top called with client credentials"; fail=1; fi

# Rejected and rate-limited tokens are explained.
run SPOTIFY_ACCESS_TOKEN="tok-EXPIRED" "$HELPER" artists
check_in_output "401 on artists" "Spotify rejected the access token. It may have expired."
check_not_in_output "raw HTTP error on artists" "HTTP Error"
run SPOTIFY_ACCESS_TOKEN="tok-EXPIRED" "$HELPER" top-tracks abc123
check_in_output "401 on artist songs" "Spotify rejected the access token. It may have expired."
run SPOTIFY_ACCESS_TOKEN="tok-LIMITED" "$HELPER" top-tracks abc123
check_in_output "429 on artist songs" "Spotify is limiting requests. Try again in a minute."

# A search that never gets a response says so instead of "parse error".
run SPOTIFY_ACCESS_TOKEN="tok-EXPIRED" "$HELPER" search radiohead
check_in_output "failed search" "Spotify did not answer the search"
check_not_in_output "parse error on failed search" "parse error"

# The previous success paths still work.
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" search radiohead
check_in_output "search results" "$SEARCH_RESULT"
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" artists
check_in_output "top artists" "$PRIVATE_ARTIST for tok-USER"

finish "messages name the plugin settings and explain API failures"
