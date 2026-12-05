#!/usr/bin/env bash
# `playlists` lists the user's own playlists (/v1/me/playlists). Spotify closed
# featured playlists to new apps in Nov 2024, and /me needs a user token, so
# client credentials alone get a clear error, and the login offered, instead
# of an empty list.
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
check_in_output "client-credentials error" "Log in to Spotify to see your playlists"
[[ "$(requests 'playlists')" == 0 ]] || { echo "FAIL: playlists requested without a user token"; fail=1; }

# No credentials at all: name the Client ID setting, exit 0 so the panel shows it.
code=0
env -u SPOTIFY_ACCESS_TOKEN -u SPOTIFY_CLIENT_ID -u SPOTIFY_CLIENT_SECRET \
  PATH="$SCRATCH/bin:$PATH" XDG_RUNTIME_DIR="$SCRATCH/run" XDG_STATE_HOME="$SCRATCH/state" "$HELPER" playlists >"$OUT_LOG" 2>&1 || code=$?
expect_exit "no credentials" 0 "$code"
check_in_output "no-credentials error" "Set Spotify Client ID in the plugin settings, then log in to see your playlists."

# Rejected token: say so instead of showing an empty list.
run SPOTIFY_ACCESS_TOKEN="tok-EXPIRED" "$HELPER" playlists
check_in_output "rejected-token error" "Could not load your playlists"
check_not_in_output "rejected token value in output" "tok-EXPIRED"

finish "playlists come from the user's library with clear errors"
