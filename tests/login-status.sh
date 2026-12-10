#!/usr/bin/env bash
# `login-status` tells the settings view whether a Spotify login is saved,
# without showing any token.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

LOGIN_DIR="$SCRATCH/state/omarchy-spotify"

# No saved login.
run "$HELPER" login-status
jq -e '.logged_in == false' "$OUT_LOG" >/dev/null || { echo "FAIL: no login reads as logged in:"; sed 's/^/  /' "$OUT_LOG"; fail=1; }

# A saved login with a refresh token.
mkdir -p "$LOGIN_DIR"
printf '{"client_id": "cid", "access_token": "tok-SECRET", "refresh_token": "ref-SECRET", "expires_at": 1, "user_id": "u"}' \
  >"$LOGIN_DIR/login.json"
run "$HELPER" login-status
jq -e '.logged_in == true' "$OUT_LOG" >/dev/null || { echo "FAIL: a saved login reads as logged out:"; sed 's/^/  /' "$OUT_LOG"; fail=1; }
check_not_in_output "the access token" "tok-SECRET"
check_not_in_output "the refresh token" "ref-SECRET"

# A broken login file is not a login.
echo 'not json' >"$LOGIN_DIR/login.json"
run "$HELPER" login-status
jq -e '.logged_in == false' "$OUT_LOG" >/dev/null || { echo "FAIL: a broken login reads as logged in"; fail=1; }

finish "login-status says whether a login is saved and never shows a token"
