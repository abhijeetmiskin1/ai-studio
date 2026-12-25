#!/bin/bash
# Assemble the native AI Studio.app candidate (does not install it).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/Packaging/Info.plist")"
APP_NAME="${AI_STUDIO_APP_NAME:-AI Studio $VERSION.app}"
APP="$BUILD/$APP_NAME"
ICONSET="$BUILD/AppIcon.iconset"
PY_ICON="/Users/abhijeetmiskin/.local/share/uv/tools/mflux/bin/python"

echo "== build =="
cd "$ROOT"
swift build -c release --arch arm64
BIN="$ROOT/.build/release/AIStudio"
[ -x "$BIN" ] || { echo "binary missing"; exit 1; }

echo "== icon =="
mkdir -p "$BUILD" "$ICONSET"
"$PY_ICON" "$ROOT/Packaging/make_icon.py" "$BUILD/AppIcon-1024.png" >/dev/null
for s in 16 32 128 256 512; do
  sips -z $s $s "$BUILD/AppIcon-1024.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2))
  sips -z $d $d "$BUILD/AppIcon-1024.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$BUILD/AppIcon.icns"

echo "== bundle =="
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AIStudio"
chmod +x "$APP/Contents/MacOS/AIStudio"
cp "$ROOT/Packaging/Info.plist" "$APP/Contents/Info.plist"
cp "$BUILD/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "== sign (ad-hoc) =="
codesign --force --deep --sign - --identifier com.abhijeet.aistudio.native "$APP"
codesign --verify --verbose=2 "$APP" 2>&1 | tail -3

echo "== verify =="
/usr/bin/file "$APP/Contents/MacOS/AIStudio" | sed 's|.*: ||'
/usr/bin/codesign -dv "$APP" 2>&1 | grep -E "Identifier|Signature|TeamIdentifier" || true
echo "candidate: $APP"
