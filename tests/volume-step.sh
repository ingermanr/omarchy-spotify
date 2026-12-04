#!/usr/bin/env bash
# `volume <delta>` nudges the Spotify MPRIS volume by delta percentage points,
# clamped to 0..100%, and rejects anything that is not a small integer.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

SET_LOG="$SCRATCH/gdbus-set.log"

# fake_gdbus <volume|absent>: answer Volume like Spotify; record every Set.
fake_gdbus() {
  local vol="$1"
  : >"$SET_LOG"
  cat >"$SCRATCH/bin/gdbus" <<GD
#!/usr/bin/env bash
case "\$*" in
  *Properties.Set*) printf '%s\n' "\${@: -1}" >>"$SET_LOG"; echo "()" ;;
  *Volume*) [[ "$vol" == absent ]] && exit 1; echo "(<$vol>,)" ;;
esac
GD
  chmod +x "$SCRATCH/bin/gdbus"
}

expect_set() {
  local label="$1" want="$2" got
  got="$(cat "$SET_LOG")"
  if [[ "$got" != "$want" ]]; then
    echo "FAIL: $label: set '${got}', expected '${want}'"
    fail=1
  fi
}

fake_gdbus 0.47444876783398182
run "$HELPER" volume 5
expect_set "raise by 5" "<0.5244>"

fake_gdbus 0.47444876783398182
run "$HELPER" volume -5
expect_set "lower by 5" "<0.4244>"

fake_gdbus 0.98
run "$HELPER" volume 5
expect_set "clamped to 100%" "<1.0>"

fake_gdbus 0.02
run "$HELPER" volume -5
expect_set "clamped to 0%" "<0.0>"

for bad in abc 5.5 "" 101 -101 "5;rm" 08; do
  fake_gdbus 0.5
  run "$HELPER" volume "$bad"
  expect_set "invalid delta '$bad' sets nothing" ""
done

fake_gdbus absent
run "$HELPER" volume 5
expect_set "Spotify not running sets nothing" ""

finish "volume nudges the MPRIS volume within 0..100%"
