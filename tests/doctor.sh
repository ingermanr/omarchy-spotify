#!/usr/bin/env bash
# `doctor` explains what works and what is missing, split between playback
# and the optional Spotify setup, with the command that fixes each problem.
# It reads the widget options through `omarchy bar get` when run from a
# shell, never prints a credential, and exits 1 only when something is broken.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

LOGIN_DIR="$SCRATCH/state/omarchy-spotify"
LOGIN_FILE="$LOGIN_DIR/login.json"
SETTINGS="$SCRATCH/settings"
mkdir -p "$SETTINGS"
now=$(date +%s)

# omarchy shim: `bar get <id> <key>` answers from $SETTINGS/<key>.
cat >"$SCRATCH/bin/omarchy" <<EOF
#!/usr/bin/env bash
[[ "\$1 \$2 \$3" == "bar get io.github.ingermanr.spotify" && -f "$SETTINGS/\$4" ]] || exit 1
cat "$SETTINGS/\$4"
EOF
chmod +x "$SCRATCH/bin/omarchy"

# spotify_running <yes|no>: gdbus answers like a running or a closed Spotify.
spotify_running() {
  if [[ "$1" == yes ]]; then
    printf '#!/usr/bin/env bash\ncase "$*" in *Metadata*) echo "({'"'"'xesam:title'"'"': <'"'"'T'"'"'>},)";; esac\n' >"$SCRATCH/bin/gdbus"
  else
    printf '#!/usr/bin/env bash\nexit 1\n' >"$SCRATCH/bin/gdbus"
  fi
  chmod +x "$SCRATCH/bin/gdbus"
}
save_login() {
  mkdir -p "$LOGIN_DIR"; chmod 700 "$LOGIN_DIR"
  printf '{"client_id": "cid", "access_token": "%s", "refresh_token": "%s", "expires_at": %s, "user_id": "u1"}' \
    "$1" "$2" "$3" >"$LOGIN_FILE"
  chmod 600 "$LOGIN_FILE"
}
# doctor [VAR=value...]: run doctor with the shims and record its exit code.
doctor() {
  code=0
  env -u SPOTIFY_ACCESS_TOKEN -u SPOTIFY_CLIENT_ID -u SPOTIFY_CLIENT_SECRET -u SPOTIFY_ARTISTS \
    PATH="$SCRATCH/bin:$PATH" PYTHONPATH="$SCRATCH/py" \
    XDG_RUNTIME_DIR="$SCRATCH/run" XDG_STATE_HOME="$SCRATCH/state" \
    https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 \
    "$@" "$HELPER" doctor >"$OUT_LOG" 2>&1 || code=$?
}
expect_code() {
  [[ "$code" == "$2" ]] || { echo "FAIL: $1: exit $code, expected $2"; sed 's/^/  /' "$OUT_LOG"; fail=1; }
}

# Fresh install: playback works, the Spotify setup is explained step by step.
spotify_running yes
doctor
expect_code "fresh install" 0
check_in_output "playback section" "Playback"
check_in_output "spotify running" "✓ Spotify is running"
check_in_output "setup section" "Search, artists and playlists"
check_in_output "client id missing" "! Spotify Client ID is not set"
check_in_output "client id fix" "omarchy bar set io.github.ingermanr.spotify spotifyClientId <client-id>"
check_in_output "not logged in" "! Not logged in"
check_in_output "redirect uri hint" "http://127.0.0.1:8888/callback"

# Spotify closed is a hint, not a failure.
spotify_running no
doctor
expect_code "spotify closed" 0
check_in_output "spotify closed" "! Spotify is not running"
spotify_running yes

# Client ID from the widget options, valid login: all good, nothing secret shown.
echo "cid-FROM-SETTINGS" >"$SETTINGS/spotifyClientId"
echo "secret-FROM-SETTINGS" >"$SETTINGS/spotifyClientSecret"
save_login tok-LOGIN ref-GOOD $((now + 3000))
doctor
expect_code "logged in" 0
check_in_output "client id from options" "✓ Spotify Client ID is set"
check_in_output "logged in" "✓ Logged in to Spotify"
for secret in cid-FROM-SETTINGS secret-FROM-SETTINGS tok-LOGIN ref-GOOD; do
  check_not_in_output "credential $secret" "$secret"
done

# An expiring login is renewed by doctor like by the panel.
save_login tok-OLD ref-GOOD $((now - 10))
doctor
check_in_output "renewed login" "✓ Logged in to Spotify"
check_not_in_output "renewed token" "tok-REFRESHED"

# A login Spotify rejects is broken: say how to fix it, exit 1.
save_login tok-OLD ref-REVOKED $((now - 10))
doctor
expect_code "revoked login" 1
check_in_output "revoked login" "✗ Spotify ended your login"
check_in_output "revoked login fix" "Log in to Spotify"

# A login file others can read is broken.
save_login tok-LOGIN ref-GOOD $((now + 3000))
chmod 644 "$LOGIN_FILE"
doctor
expect_code "readable login" 1
check_in_output "readable login" "✗ The login file can be read by other users"
chmod 600 "$LOGIN_FILE"

# The Access Token option overrides the login and expires: warn, never print it.
doctor SPOTIFY_ACCESS_TOKEN="tok-SETTING"
check_in_output "access token warning" "! Spotify Access Token is set"
check_not_in_output "access token value" "tok-SETTING"

# A missing playback dependency is broken.
MINBIN="$SCRATCH/minbin"
mkdir -p "$MINBIN"
for tool in bash env jq cat rm id stat date dirname; do ln -sf "$(command -v "$tool")" "$MINBIN/$tool"; done
for tool in curl python3 gdbus omarchy xdg-open; do ln -sf "$SCRATCH/bin/$tool" "$MINBIN/$tool"; done
code=0
env -u SPOTIFY_ACCESS_TOKEN -u SPOTIFY_CLIENT_ID PATH="$MINBIN" PYTHONPATH="$SCRATCH/py" \
  XDG_RUNTIME_DIR="$SCRATCH/run" XDG_STATE_HOME="$SCRATCH/state" \
  "$MINBIN/bash" "$HELPER" doctor >"$OUT_LOG" 2>&1 || code=$?
expect_code "spotify not installed" 1
check_in_output "spotify not installed" "✗ The Spotify client is not installed"

check_absent "login token in argv" "tok-LOGIN"
check_absent "refresh token in argv" "ref-GOOD"
finish "doctor explains playback and the Spotify setup without showing credentials"
