#!/usr/bin/env bash
# Spotify answers are read with a size cap and an overall deadline, so a huge
# or stalled response cannot exhaust memory or hang the helper.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# A huge answer is refused with an explanation.
run SPOTIFY_ACCESS_TOKEN="tok-HUGE" "$HELPER" top-tracks abc123
check_in_output "huge answer on artist songs" "Spotify's answer was too large."
run SPOTIFY_ACCESS_TOKEN="tok-HUGE" env -u SPOTIFY_ARTISTS "$HELPER" artists
check_in_output "huge answer on artists" "Spotify's answer was too large."

# A trickling answer is abandoned at the deadline, not when it ends.
start=$(date +%s)
run SPOTIFY_ACCESS_TOKEN="tok-SLOW" "$HELPER" top-tracks abc123
elapsed=$(( $(date +%s) - start ))
check_in_output "slow answer on artist songs" "Spotify took too long to answer."
[[ "$elapsed" -le 16 ]] || { echo "FAIL: slow answer held the helper for ${elapsed}s"; fail=1; }

# Every curl transfer is capped in size and in total time.
: >"$ARGV_LOG"
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" search radiohead
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" playlists
run SPOTIFY_CLIENT_ID="cid" SPOTIFY_CLIENT_SECRET="csecret" "$HELPER" search radiohead
calls=$(grep -c '^curl ' "$ARGV_LOG" || true)
capped=$(grep '^curl ' "$ARGV_LOG" | grep -c -- '--max-filesize 2097152 --max-time 10' || true)
[[ "$calls" -ge 4 && "$calls" == "$capped" ]] \
  || { echo "FAIL: $capped of $calls curl calls are capped:"; sed 's/^/  /' "$ARGV_LOG"; fail=1; }

# Normal answers still load.
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" top-tracks abc123
check_in_output "artist songs" "$PRIVATE_TRACK for tok-USER"
run SPOTIFY_ACCESS_TOKEN="tok-USER" "$HELPER" playlists
check_in_output "playlists" "$PRIVATE_PLAYLIST"

finish "Spotify answers are capped in size and time"
