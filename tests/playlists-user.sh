#!/usr/bin/env bash
# `playlists` lists the user's own playlists (/v1/me/playlists). Spotify closed
# featured playlists to new apps in Nov 2024, and /me needs a user token, so
# client credentials alone get a clear error instead of an empty list.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

expect_exit() {
  local label="$1" want="$2" got="$3"
  if [[ "$got" != "$want" ]]; then echo "FAIL: $label: exit $got, expected $want"; fail=1; fi
}
requests() { grep -c "$1" "$STDIN_LOG" || true; }

# User token: the user's playlists, never the closed featured endpoint.
: >"$STDIN_LOG"
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" playlists
check_in_output "user playlist" "$PRIVATE_PLAYLIST"
check_not_in_output "error with a user token" '"error"'
[[ "$(requests 'v1/me/playlists')" == 1 ]] || { echo "FAIL: /v1/me/playlists was not requested once"; fail=1; }
[[ "$(requests 'featured-playlists')" == 0 ]] || { echo "FAIL: featured-playlists is still requested"; fail=1; }

# Client credentials only: explain that a user token is needed, call nothing.
: >"$STDIN_LOG"; : >"$ARGV_LOG"
run SPOTIFY_CLIENT_ID="cid" SPOTIFY_CLIENT_SECRET="csecret" "$HELPER" playlists
check_in_output "client-credentials error" "Your playlists need a Spotify Access Token"
[[ "$(requests 'playlists')" == 0 ]] || { echo "FAIL: playlists requested without a user token"; fail=1; }

# No credentials at all: same message, exit 0 so the panel shows it.
code=0
env -u SPOTIFY_ACCESS_TOKEN -u SPOTIFY_CLIENT_ID -u SPOTIFY_CLIENT_SECRET \
  PATH="$SCRATCH/bin:$PATH" XDG_RUNTIME_DIR="$SCRATCH/run" "$HELPER" playlists >"$OUT_LOG" 2>&1 || code=$?
expect_exit "no credentials" 0 "$code"
check_in_output "no-credentials error" "Your playlists need a Spotify Access Token"

# A user token saved in the runtime token file is used like the setting.
: >"$STDIN_LOG"
printf '{"access_token": "tok-FROM-FILE"}' >"$SCRATCH/run/spotify-plugin-token.json"
run "$HELPER" playlists
check_in_output "playlists via token file" "$PRIVATE_PLAYLIST"
grep -qF "tok-FROM-FILE" "$STDIN_LOG" || { echo "FAIL: token file was not used for /me/playlists"; fail=1; }
rm -f "$SCRATCH/run/spotify-plugin-token.json"

# Rejected token: say so instead of showing an empty list.
run SPOTIFY_ACCESS_TOKEN="tok-EXPIRED" "$HELPER" playlists
check_in_output "rejected-token error" "Could not load your playlists"
check_not_in_output "rejected token value in output" "tok-EXPIRED"

finish "playlists come from the user's library with clear errors"
