#!/usr/bin/env bash
# `login` saves a refreshable Spotify login outside the runtime directory, the
# helper refreshes its access token when it is about to expire, and `logout`
# forgets it. Tokens and refresh tokens never reach a process argv or output.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

LOGIN_DIR="$SCRATCH/state/omarchy-spotify"
LOGIN_FILE="$LOGIN_DIR/login.json"

# save_login <access> <refresh> <expires_at> <user_id>: write a login file.
save_login() {
  mkdir -p "$LOGIN_DIR"
  printf '{"client_id": "cid", "access_token": "%s", "refresh_token": "%s", "expires_at": %s, "user_id": "%s"}' \
    "$1" "$2" "$3" "$4" >"$LOGIN_FILE"
}
field() { jq -r ".$1" "$LOGIN_FILE"; }
now=$(date +%s)

# login without a Client ID explains which setting is missing.
run env -u SPOTIFY_CLIENT_ID "$HELPER" login
check_in_output "login needs a client id" "Set Spotify Client ID in the plugin settings"
[[ ! -e "$LOGIN_FILE" ]] || { echo "FAIL: login without a client id saved a file"; fail=1; }

# login runs the browser flow and saves a private, refreshable login.
: >"$HTTP_LOG"
run SPOTIFY_CLIENT_ID="cid" "$HELPER" login
check_in_output "login reports the user" '"ok": true'
check_in_output "login names the account" "Spotify User"
check_not_in_output "access token in login output" "tok-NEW"
check_not_in_output "refresh token in login output" "ref-NEW"
if [[ -f "$LOGIN_FILE" ]]; then
  [[ "$(field access_token)" == "tok-NEW" && "$(field refresh_token)" == "ref-NEW" && "$(field user_id)" == "user-of-tok-NEW" ]] \
    || { echo "FAIL: login file content: $(cat "$LOGIN_FILE")"; fail=1; }
  [[ "$(stat -c %a "$LOGIN_FILE")" == "600" ]] || { echo "FAIL: login file mode $(stat -c %a "$LOGIN_FILE")"; fail=1; }
  [[ "$(stat -c %a "$LOGIN_DIR")" == "700" ]] || { echo "FAIL: login dir mode $(stat -c %a "$LOGIN_DIR")"; fail=1; }
else
  echo "FAIL: login saved no file"; fail=1
fi
grep -q "code_verifier=" "$HTTP_LOG" || { echo "FAIL: login did not use PKCE"; fail=1; }
grep -qF "redirect_uri=http%3A%2F%2F127.0.0.1%3A8888%2Fcallback" "$HTTP_LOG" \
  || { echo "FAIL: login used another redirect URI"; fail=1; }

# A valid login token is used as is, with no refresh.
save_login tok-LOGIN ref-GOOD $((now + 3000)) u1
: >"$HTTP_LOG"; : >"$STDIN_LOG"
run "$HELPER" playlists
check_in_output "playlists with a valid login" "$PRIVATE_PLAYLIST"
grep -qF "tok-LOGIN" "$STDIN_LOG" || { echo "FAIL: valid login token was not used"; fail=1; }
if grep -q "token-request" "$HTTP_LOG"; then echo "FAIL: a valid login was refreshed"; fail=1; fi

# An expiring login is refreshed, saved, and the rotated refresh token kept.
save_login tok-OLD ref-GOOD $((now + 30)) u1
: >"$HTTP_LOG"; : >"$STDIN_LOG"
run "$HELPER" playlists
check_in_output "playlists after a refresh" "$PRIVATE_PLAYLIST"
grep -qF "tok-REFRESHED" "$STDIN_LOG" || { echo "FAIL: refreshed token was not used"; fail=1; }
grep -q "grant_type=refresh_token" "$HTTP_LOG" || { echo "FAIL: no refresh request"; fail=1; }
[[ "$(field access_token)" == "tok-REFRESHED" && "$(field refresh_token)" == "ref-ROTATED" ]] \
  || { echo "FAIL: refreshed login not saved: $(cat "$LOGIN_FILE")"; fail=1; }
[[ "$(field expires_at)" -gt $((now + 3000)) ]] || { echo "FAIL: refreshed expiry not saved"; fail=1; }
[[ "$(stat -c %a "$LOGIN_FILE")" == "600" ]] || { echo "FAIL: refreshed login file mode"; fail=1; }

# Two helpers refreshing at once make a single refresh request.
save_login tok-OLD ref-GOOD $((now - 10)) u1
: >"$HTTP_LOG"
run "$HELPER" playlists & run "$HELPER" playlists & wait
[[ "$(grep -c "grant_type=refresh_token" "$HTTP_LOG")" == "1" ]] \
  || { echo "FAIL: concurrent helpers refreshed $(grep -c "grant_type=refresh_token" "$HTTP_LOG") times"; fail=1; }

# A refresh token Spotify rejects asks to log in again.
save_login tok-OLD ref-REVOKED $((now - 10)) u1
run "$HELPER" playlists
check_in_output "revoked login" "Log in again"
check_in_output "revoked login offers the button" '"login":true'

# Without a Client ID the login cannot start: say so, and offer no button.
rm -f "$LOGIN_FILE"
run env -u SPOTIFY_ACCESS_TOKEN -u SPOTIFY_CLIENT_ID "$HELPER" playlists
check_in_output "playlists name the missing client id" "Set Spotify Client ID in the plugin settings, then log in to see your playlists."
check_not_in_output "no button without a client id" '"login":true'

# No login, with a Client ID, offers the login.
run env -u SPOTIFY_ACCESS_TOKEN SPOTIFY_CLIENT_ID="cid" "$HELPER" playlists
check_in_output "no login" "Log in to Spotify to see your playlists"
check_in_output "no login offers the button" '"login":true'

# The Access Token setting wins over the login.
save_login tok-LOGIN ref-GOOD $((now + 3000)) u1
: >"$STDIN_LOG"
run SPOTIFY_ACCESS_TOKEN="tok-SETTING" "$HELPER" playlists
grep -qF "tok-SETTING" "$STDIN_LOG" || { echo "FAIL: Access Token setting did not win over the login"; fail=1; }

# Cached top artists survive a refresh of the same account, not a new account.
rm -f "$SCRATCH/run/spotify-plugin-artists.json"
save_login tok-A1 ref-GOOD $((now + 3000)) u1
run env -u SPOTIFY_ARTISTS "$HELPER" artists
check_in_output "top artists with a login" "$PRIVATE_ARTIST for tok-A1"
save_login tok-A2 ref-GOOD $((now + 3000)) u1
run env -u SPOTIFY_ARTISTS "$HELPER" artists
check_in_output "cache kept across a refresh" "$PRIVATE_ARTIST for tok-A1"
save_login tok-B ref-GOOD $((now + 3000)) u2
run env -u SPOTIFY_ARTISTS "$HELPER" artists
check_in_output "cache dropped for another account" "$PRIVATE_ARTIST for tok-B"

# logout forgets the login.
run "$HELPER" logout
check_in_output "logout" '"ok": true'
[[ ! -e "$LOGIN_FILE" ]] || { echo "FAIL: logout kept the login file"; fail=1; }

for secret in tok-NEW ref-NEW ref-GOOD ref-ROTATED tok-REFRESHED tok-LOGIN CODE-OK; do
  check_absent "$secret" "$secret"
done

finish "login is saved privately, refreshed once when expiring, and forgotten on logout"
