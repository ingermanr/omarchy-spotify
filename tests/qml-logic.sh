#!/usr/bin/env bash
# The panel's JavaScript logic (Tooltip.js, TrackChange.js, PlaybackModes.js,
# Settings.js, PlaylistSongs.js, LoginStatus.js), checked with Qt's qmltestrunner.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RUNNER="$(command -v qmltestrunner || echo /usr/lib/qt6/bin/qmltestrunner)"
if [[ ! -x "$RUNNER" ]]; then
  echo "SKIP: qmltestrunner not found"
  exit 0
fi
QT_QPA_PLATFORM=offscreen "$RUNNER" -input "$HERE/qml" -silent
echo "PASS: the tooltip, track-change, playback-mode, settings, playlist-songs and login-status logic behave"
