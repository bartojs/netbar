#!/bin/bash
# Remove the LaunchAgent and the .app bundle from /Applications.

set -euo pipefail

APP_NAME="NetBar"
BUNDLE_ID="local.netbar"
LAUNCH_AGENT="${HOME}/Library/LaunchAgents/${BUNDLE_ID}.plist"
INSTALL_DIR="/Applications"

echo "==> Stopping NetBar…"
launchctl unload "${LAUNCH_AGENT}" 2>/dev/null || true
killall -q "${APP_NAME}" 2>/dev/null || true

echo "==> Removing LaunchAgent…"
rm -f "${LAUNCH_AGENT}"

echo "==> Removing app bundle…"
rm -rf "${INSTALL_DIR}/${APP_NAME}.app"

echo ""
echo "✓ NetBar uninstalled."