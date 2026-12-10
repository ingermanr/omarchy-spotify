#!/usr/bin/env bash
# The bar tooltip text (Tooltip.js), checked with Qt's qmltestrunner.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER="$(command -v qmltestrunner || echo /usr/lib/qt6/bin/qmltestrunner)"
if [[ ! -x "$RUNNER" ]]; then
  echo "SKIP: qmltestrunner not found"
  exit 0
fi
QT_QPA_PLATFORM=offscreen "$RUNNER" -input "$HERE/qml/tst_tooltip.qml" -silent
echo "PASS: the bar tooltip shows one short fact per line"
