#!/bin/bash
# Build a release binary, wrap it in a .app bundle, install to /Applications,
# and register a LaunchAgent so NetBar starts at login.
#
# Re-runnable: it kills any running instance, rebuilds, and re-installs.

set -euo pipefail

APP_NAME="NetBar"
BUNDLE_ID="local.netbar"
BUILD_PATH=".build/release/${APP_NAME}"
APP_BUNDLE="${APP_NAME}.app"
INSTALL_DIR="/Applications"
LAUNCH_AGENT="${HOME}/Library/LaunchAgents/${BUNDLE_ID}.plist"

cd "$(dirname "$0")"

echo "==> Building release…"
swift build -c release

echo "==> Assembling ${APP_BUNDLE}…"
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
cp "${BUILD_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cat > "${APP_BUNDLE}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key>                <string>${APP_NAME}</string>
  <key>CFBundleExecutable</key>          <string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key>          <string>${BUNDLE_ID}</string>
  <key>CFBundlePackageType</key>         <string>APPL</string>
  <key>CFBundleVersion</key>             <string>1</string>
  <key>CFBundleShortVersionString</key>  <string>1.0</string>
  <key>LSMinimumSystemVersion</key>      <string>10.15</string>
  <key>LSUIElement</key>                 <true/>
</dict></plist>
PLIST

echo "==> Ad-hoc signing…"
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "==> Stopping any running instance…"
killall -q "${APP_NAME}" 2>/dev/null || true
launchctl unload "${LAUNCH_AGENT}" 2>/dev/null || true

echo "==> Installing to ${INSTALL_DIR}…"
rm -rf "${INSTALL_DIR}/${APP_BUNDLE}"
cp -R "${APP_BUNDLE}" "${INSTALL_DIR}/"
xattr -cr "${INSTALL_DIR}/${APP_BUNDLE}"

echo "==> Registering LaunchAgent (autostart at login)…"
mkdir -p "$(dirname "${LAUNCH_AGENT}")"
cat > "${LAUNCH_AGENT}" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key>            <string>${BUNDLE_ID}</string>
  <key>ProgramArguments</key>
  <array>
    <string>${INSTALL_DIR}/${APP_BUNDLE}/Contents/MacOS/${APP_NAME}</string>
  </array>
  <key>RunAtLoad</key>        <true/>
  <key>ProcessType</key>      <string>Interactive</string>
</dict></plist>
PLIST
launchctl load "${LAUNCH_AGENT}"

echo ""
echo "✓ NetBar installed to ${INSTALL_DIR}/${APP_BUNDLE}"
echo "✓ Will start automatically at every login."
echo ""
echo "It is now running — look for the icon in your menu bar."
echo ""
echo "To uninstall later: ./uninstall.sh"