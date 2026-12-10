#!/usr/bin/env bash
# Shared fixture for the helper tests. Source it from a test script.
#
# `curl` and `python3` are replaced by shims that record their argv. The curl
# shim also records the config it receives on stdin and answers from canned
# payloads. Python's HTTPS handler is patched through sitecustomize so the
# Web API calls made from python are answered locally and recorded with their
# Authorization header. Payloads that depend on the account embed the bearer
# token they were requested with, so tests can tell accounts apart. Network
# access is blocked through an unreachable proxy so nothing leaves the machine.
#
# Environment understood by the fake HTTPS handler:
#   FAKE_REDIRECT_TO   answer every api.spotify.com request with a 302 to this URL
#
# The fake token endpoint (accounts.spotify.com/api/token) answers the login
# code CODE-OK with tok-NEW/ref-NEW, rejects the refresh token ref-REVOKED with
# 400 invalid_grant, and refreshes any other one to tok-REFRESHED/ref-ROTATED.
# Token request bodies are recorded in HTTP_LOG. The bearer tok-HUGE gets a
# 3 MB answer and tok-SLOW one that trickles in over about 30 seconds. The xdg-open shim plays the
# browser: it calls the login's redirect URI back with code CODE-OK.

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER="$HERE/../bin/spotify-plugin"

SCRATCH="$(mktemp -d)"
trap 'rm -rf "$SCRATCH"' EXIT

REAL_PYTHON="$(command -v python3)"
PRIVATE_ARTIST="ARTIST-PRIVATE-Q7"
PRIVATE_TRACK="TRACK-PRIVATE-Q9"
PRIVATE_PLAYLIST="PLAYLIST-PRIVATE-Q3"
SEARCH_RESULT="SEARCH-RESULT-Q1"

mkdir -p "$SCRATCH/bin" "$SCRATCH/run" "$SCRATCH/py" "$SCRATCH/state"
ARGV_LOG="$SCRATCH/argv.log"
STDIN_LOG="$SCRATCH/stdin.log"
HTTP_LOG="$SCRATCH/http.log"
OUT_LOG="$SCRATCH/out.log"
: >"$ARGV_LOG"
: >"$STDIN_LOG"
: >"$HTTP_LOG"

cat >"$SCRATCH/bin/curl" <<EOF
#!/usr/bin/env bash
printf 'curl %s\n' "\$*" >>"$ARGV_LOG"
cfg=""
for a in "\$@"; do
  if [[ "\$a" == "-" ]]; then cfg=\$(cat); printf '%s\n' "\$cfg" >>"$STDIN_LOG"; fi
done
case "\$* \$cfg" in
  *tok-EXPIRED*) echo "curl: (22) The requested URL returned error: 401" >&2; exit 22 ;;
  *accounts.spotify.com*) echo '{"access_token": "tok-from-client-credentials"}' ;;
  *http_code*) printf '204' ;;
  *v1/search*)
    echo '{"tracks": {"items": [{"name": "$SEARCH_RESULT", "artists": [{"name": "A"}], "album": {"name": "B"}, "uri": "spotify:track:s", "id": "s"}]}}'
    ;;
  *v1/me/playlists*)
    echo '{"items": [{"name": "$PRIVATE_PLAYLIST", "owner": {"display_name": "A"}, "uri": "spotify:playlist:p", "id": "p"}]}'
    ;;
  *) echo '{}' ;;
esac
EOF

cat >"$SCRATCH/bin/python3" <<EOF
#!/usr/bin/env bash
printf 'python3 %s\n' "\$*" >>"$ARGV_LOG"
exec "$REAL_PYTHON" "\$@"
EOF
cat >"$SCRATCH/bin/xdg-open" <<EOF
#!/usr/bin/env bash
printf 'xdg-open %s\n' "\$*" >>"$ARGV_LOG"
"$REAL_PYTHON" -I -c '
import sys, time, urllib.parse, urllib.request
q = urllib.parse.parse_qs(urllib.parse.urlsplit(sys.argv[1]).query)
url = q["redirect_uri"][0] + "?" + urllib.parse.urlencode({"code": "CODE-OK", "state": q["state"][0]})
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
for _ in range(50):
    try:
        opener.open(url, timeout=5).read(); break
    except OSError:
        time.sleep(0.1)
' "\$1" >/dev/null 2>&1 &
EOF
chmod +x "$SCRATCH/bin/curl" "$SCRATCH/bin/python3" "$SCRATCH/bin/xdg-open"

cat >"$SCRATCH/py/sitecustomize.py" <<EOF
import email.message, io, os, time, urllib.error, urllib.parse, urllib.request, urllib.response

LOG = "$HTTP_LOG"
ARTIST = "$PRIVATE_ARTIST"
TRACK = "$PRIVATE_TRACK"


def _respond(req, code, body, location=None):
    headers = email.message.Message()
    headers["Content-Type"] = "application/json"
    if location:
        headers["Location"] = location
    resp = urllib.response.addinfourl(io.BytesIO(body.encode()), headers, req.full_url, code)
    resp.msg = {200: "OK", 302: "Found", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden"}.get(code, "Error")
    if code >= 400:
        raise urllib.error.HTTPError(req.full_url, code, resp.msg, headers, resp)
    return resp


class _Trickle(io.RawIOBase):
    # A body that arrives one small chunk per 0.5 s, for about 30 s in total.
    def __init__(self):
        self.left = 60

    def readable(self):
        return True

    def readinto(self, buf):
        if self.left == 0:
            return 0
        time.sleep(0.5)
        self.left -= 1
        data = b" " * min(len(buf), 16)
        buf[:len(data)] = data
        return len(data)


def _fake_https_open(self, req):
    url = req.full_url
    auth = req.get_header("Authorization") or ""
    with open(LOG, "a") as log:
        log.write("%s %s\n" % (url, auth))
    if url == "https://accounts.spotify.com/api/token":
        data = (req.data or b"").decode()
        form = urllib.parse.parse_qs(data)
        with open(LOG, "a") as log:
            log.write("token-request %s\n" % data)
        grant = form.get("grant_type", [""])[0]
        if grant == "authorization_code" and form.get("code") == ["CODE-OK"] and form.get("code_verifier"):
            return _respond(req, 200, '{"access_token": "tok-NEW", "refresh_token": "ref-NEW", "expires_in": 3600}')
        if grant == "refresh_token" and form.get("refresh_token") != ["ref-REVOKED"]:
            time.sleep(0.5)  # slow enough that concurrent refreshes overlap
            return _respond(req, 200, '{"access_token": "tok-REFRESHED", "refresh_token": "ref-ROTATED", "expires_in": 3600}')
        return _respond(req, 400, '{"error": "invalid_grant"}')
    redirect = os.environ.get("FAKE_REDIRECT_TO", "")
    if redirect and url.startswith("https://api.spotify.com/"):
        return _respond(req, 302, "", location=redirect)
    account = auth.rsplit(" ", 1)[-1]
    if account == "tok-HUGE":
        return _respond(req, 200, '{"pad": "%s"}' % ("x" * 3000000))
    if account == "tok-SLOW":
        headers = email.message.Message()
        headers["Content-Type"] = "application/json"
        resp = urllib.response.addinfourl(io.BufferedReader(_Trickle()), headers, url, 200)
        resp.msg = "OK"
        return resp
    if account == "tok-EXPIRED":
        return _respond(req, 401, '{"error": {"status": 401, "message": "The access token expired"}}')
    if account == "tok-LIMITED":
        return _respond(req, 429, '{"error": {"status": 429, "message": "Rate limited"}}')
    if "/v1/playlists/NOTMINE/" in url:
        # Spotify may refuse the songs of a playlist that is not yours.
        return _respond(req, 403, '{"error": {"status": 403, "message": "Forbidden"}}')
    if url == "https://api.spotify.com/v1/me":
        body = '{"id": "user-of-%s", "display_name": "Spotify User"}' % account
    elif "me/top/artists" in url:
        body = '{"items": [{"name": "%s for %s", "uri": "spotify:artist:a", "id": "a", "images": [], "genres": []}]}' % (ARTIST, account)
    elif "top-tracks" in url:
        # Closed to development-mode apps since March 2026.
        return _respond(req, 403, '{"error": {"status": 403, "message": "Forbidden"}}')
    elif "/v1/artists/" in url:
        artist_id = urllib.parse.urlsplit(url).path.rsplit("/", 1)[-1]
        body = '{"id": "%s", "name": "Name of %s"}' % (artist_id, artist_id)
    elif "/v1/search" in url and "type=track" in url:
        # One track by the requested artist, one by a namesake that must be dropped.
        body = ('{"tracks": {"items": ['
                '{"name": "%s for %s", "uri": "spotify:track:t", "artists": [{"id": "abc123", "name": "A"}], "album": {"name": "B"}, "duration_ms": 1},'
                '{"name": "NAMESAKE-TRACK", "uri": "spotify:track:n", "artists": [{"id": "other", "name": "A"}], "album": {"name": "C"}, "duration_ms": 1}'
                ']}}') % (TRACK, account)
    elif "/v1/playlists/" in url and "/items" in url:
        # A song, a removed song (null), a local file and a podcast episode.
        body = ('{"items": ['
                '{"item": {"type": "track", "name": "%s in playlist for %s", "uri": "spotify:track:pt", "artists": [{"name": "A"}], "album": {"name": "B"}, "duration_ms": 1}},'
                '{"item": null},'
                '{"is_local": true, "item": {"type": "track", "name": "LOCAL-FILE", "uri": "spotify:local:x", "artists": [], "album": {}}},'
                '{"item": {"type": "episode", "name": "PODCAST-EPISODE", "uri": "spotify:episode:e"}}'
                ']}') % (TRACK, account)
    else:
        body = "{}"
    return _respond(req, 200, body)


urllib.request.HTTPSHandler.https_open = _fake_https_open
EOF

# run <VAR=value...> <command...>: run with the shims, stdout+stderr to OUT_LOG.
run() {
  env PATH="$SCRATCH/bin:$PATH" PYTHONPATH="$SCRATCH/py" \
    XDG_RUNTIME_DIR="$SCRATCH/run" XDG_STATE_HOME="$SCRATCH/state" \
    https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 \
    "$@" >"$OUT_LOG" 2>&1 || true
}

fail=0
check_absent() {
  local label="$1" secret="$2"
  if grep -qF -- "$secret" "$ARGV_LOG"; then
    echo "FAIL: $label appears in a process argv:"
    grep -F -- "$secret" "$ARGV_LOG" | sed 's/^/  /'
    fail=1
  fi
}
check_present() {
  local label="$1" secret="$2"
  if ! grep -qF -- "$secret" "$STDIN_LOG"; then
    echo "FAIL: $label was not passed to curl on stdin"
    fail=1
  fi
}
check_in_output() {
  local label="$1" value="$2"
  if ! grep -qF -- "$value" "$OUT_LOG"; then
    echo "FAIL: $label is missing from the output:"
    sed 's/^/  /' "$OUT_LOG"
    fail=1
  fi
}
check_not_in_output() {
  local label="$1" value="$2"
  if grep -qF -- "$value" "$OUT_LOG"; then
    echo "FAIL: $label appears in the output:"
    sed 's/^/  /' "$OUT_LOG"
    fail=1
  fi
}

finish() {
  if [[ "$fail" -eq 0 ]]; then echo "PASS: $1"; fi
  exit "$fail"
}
