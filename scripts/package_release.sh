#!/bin/bash
# Build a self-contained, multi-user macOS AI Studio.app and distributable DMG.
set -euo pipefail
export COPYFILE_DISABLE=1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "${SCRIPT_DIR}/.." && pwd)"
NATIVE_DIR="${REPO}/native/AIStudio"
DIST_DIR="${REPO}/dist"
APP_BUNDLE="${DIST_DIR}/AI Studio.app"
DMG_PATH="${DIST_DIR}/AI-Studio-macOS.dmg"
STAGE_DIR="/tmp/ai_studio_dmg_stage_$$"

echo "==> Building Swift release binary..."
cd "${NATIVE_DIR}"
swift build --disable-sandbox -c release \
  --cache-path /tmp/swiftpm-cache \
  --config-path /tmp/swiftpm-config \
  --security-path /tmp/swiftpm-sec

BIN="${NATIVE_DIR}/.build/release/AIStudio"
[ -x "${BIN}" ] || { echo "ERROR: release binary missing at ${BIN}" >&2; exit 1; }

echo "==> Assembling self-contained AI Studio.app..."
rm -rf "${APP_BUNDLE}"
mkdir -p \
  "${APP_BUNDLE}/Contents/MacOS" \
  "${APP_BUNDLE}/Contents/Resources/scripts" \
  "${APP_BUNDLE}/Contents/Resources/integrations" \
  "${APP_BUNDLE}/Contents/Resources/reports" \
  "${APP_BUNDLE}/Contents/Resources/ui"

cp -f "${BIN}" "${APP_BUNDLE}/Contents/MacOS/AIStudio"

# Copy AppIcon if present
if [ -f "${NATIVE_DIR}/build/AppIcon.icns" ]; then
  cp -f "${NATIVE_DIR}/build/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

# Write Info.plist
cat > "${APP_BUNDLE}/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>AIStudio</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.abhijeet.aistudio.native</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>AI Studio</string>
    <key>CFBundleDisplayName</key>
    <string>AI Studio</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.7.0</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Bundle backend scripts and read-only resources
cp -f "${REPO}/scripts/"*.py "${REPO}/scripts/"*.sh "${REPO}/scripts/"*.sql \
  "${REPO}/scripts/ai-studio" "${REPO}/scripts/ai-studio-candidate" "${REPO}/scripts/job-worker" \
  "${APP_BUNDLE}/Contents/Resources/scripts/" 2>/dev/null || true
chmod +x "${APP_BUNDLE}/Contents/Resources/scripts/ai-studio" \
  "${APP_BUNDLE}/Contents/Resources/scripts/ai-studio-candidate" \
  "${APP_BUNDLE}/Contents/Resources/scripts/job-worker" \
  "${APP_BUNDLE}/Contents/Resources/scripts/"*.sh 2>/dev/null || true

[ -d "${REPO}/integrations" ] && rsync -a --exclude '__pycache__' --exclude '*.pyc' "${REPO}/integrations/" "${APP_BUNDLE}/Contents/Resources/integrations/"
[ -f "${REPO}/reports/MODEL_REGISTRY.json" ] && cp -f "${REPO}/reports/MODEL_REGISTRY.json" "${APP_BUNDLE}/Contents/Resources/reports/"
[ -f "${REPO}/reports/API_CAPABILITIES.json" ] && cp -f "${REPO}/reports/API_CAPABILITIES.json" "${APP_BUNDLE}/Contents/Resources/reports/"
[ -d "${REPO}/ui" ] && rsync -a "${REPO}/ui/" "${APP_BUNDLE}/Contents/Resources/ui/"

# Strip any __pycache__/.pyc files before signing so sealed resources stay intact
find "${APP_BUNDLE}/Contents/Resources" -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
find "${APP_BUNDLE}/Contents/Resources" -type f -name "*.pyc" -delete 2>/dev/null || true

# World-readable permissions for all macOS user accounts
chmod -R a+rX "${APP_BUNDLE}"
xattr -cr "${APP_BUNDLE}" 2>/dev/null || true
codesign --force --deep --sign - "${APP_BUNDLE}"

ZIP_PATH="${DIST_DIR}/AI-Studio-macOS.zip"
echo "==> Creating distributable ZIP at ${ZIP_PATH}..."
rm -f "${ZIP_PATH}"
ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"

echo "==> Creating distributable DMG at ${DMG_PATH} (when hdiutil is available)..."
rm -rf "${STAGE_DIR}" "${DMG_PATH}"
mkdir -p "${STAGE_DIR}"
ditto "${APP_BUNDLE}" "${STAGE_DIR}/AI Studio.app"
ln -s /Applications "${STAGE_DIR}/Applications"
if hdiutil create -volname "AI Studio" -srcfolder "${STAGE_DIR}" -ov -format UDZO "${DMG_PATH}" >/dev/null 2>&1; then
  echo "    DMG: ${DMG_PATH}"
else
  echo "    (Skipped DMG in sandboxed shell; run ./scripts/package_release.sh in Terminal to also build .dmg)"
fi
rm -rf "${STAGE_DIR}"

echo "==> Release artifacts ready:"
ls -lh "${ZIP_PATH}"
echo "    App bundle: ${APP_BUNDLE}"
