#!/usr/bin/env bash
# `notify-track` shows a desktop notification for the current track: the title
# as the headline and "artist · album" as the body, with the body's markup
# escaped. It sends nothing when Spotify is not running or there is no title.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

NOTIFY_LOG="$SCRATCH/notify.log"

# fake_env <title> <artist> <album> | fake_env stopped
fake_env() {
  : >"$NOTIFY_LOG"
  if [[ "$1" == stopped ]]; then
    printf '#!/usr/bin/env bash\nexit 1\n' >"$SCRATCH/bin/gdbus"
  else
    cat >"$SCRATCH/bin/gdbus" <<GD
#!/usr/bin/env bash
case "\$*" in
  *Metadata*) echo "({'mpris:trackid': <'/com/spotify/track/x'>, 'xesam:title': <'$1'>, 'xesam:artist': <['$2']>, 'xesam:album': <'$3'>},)" ;;
  *PlaybackStatus*) echo "(<'Playing'>,)" ;;
esac
GD
  fi
  cat >"$SCRATCH/bin/notify-send" <<NS
#!/usr/bin/env bash
for a in "\$@"; do printf '[%s]' "\$a" >>"$NOTIFY_LOG"; done
printf '\n' >>"$NOTIFY_LOG"
NS
  chmod +x "$SCRATCH/bin/gdbus" "$SCRATCH/bin/notify-send"
}

expect() {
  local label="$1" got="$2" want="$3"
  if [[ "$got" != "$want" ]]; then
    printf 'FAIL: %s\n  got:      %s\n  expected: %s\n' "$label" "$got" "$want"
    fail=1
  fi
}

OPTS='[-a][Spotify][-u][low][-e][-t][4000][-h][string:x-canonical-private-synchronous:spotify-track][--]'

fake_env "Song" "Band" "Record"
run "$HELPER" notify-track
expect "title, then artist · album" "$(cat "$NOTIFY_LOG")" "$OPTS[Song][Band · Record]"

fake_env "Song" "Band" ""
run "$HELPER" notify-track
expect "no album: artist alone" "$(cat "$NOTIFY_LOG")" "$OPTS[Song][Band]"

fake_env "-u critical" "A <b>&</b> B" "Record"
run "$HELPER" notify-track
expect "option-shaped title stays text, body markup escaped" "$(cat "$NOTIFY_LOG")" \
  "$OPTS[-u critical][A &lt;b&gt;&amp;&lt;/b&gt; B · Record]"

fake_env "" "Band" "Record"
run "$HELPER" notify-track
expect "no title: nothing sent" "$(cat "$NOTIFY_LOG")" ""

fake_env stopped
run "$HELPER" notify-track
expect "not running: nothing sent" "$(cat "$NOTIFY_LOG")" ""

finish "notify-track shows the current track as a notification"
