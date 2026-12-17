#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

APP_PATH="$ROOT_DIR/dist/ColabPilot.app"
if [ ! -d "$APP_PATH" ]; then
    "$ROOT_DIR/scripts/package_app.sh"
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PATH/Contents/Info.plist")"
ARCH="$(uname -m)"
DMG_NAME="ColabPilot-${VERSION}-${ARCH}.dmg"
DMG_PATH="$ROOT_DIR/dist/$DMG_NAME"
SHA_PATH="$ROOT_DIR/dist/${DMG_NAME}.sha256"

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -R "$APP_PATH" "$STAGE_DIR/ColabPilot.app"
ln -s /Applications "$STAGE_DIR/Applications"

rm -f "$DMG_PATH" "$SHA_PATH"
echo "Creating $DMG_NAME..."
hdiutil create \
    -volname "Colab Pilot ${VERSION}" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG_PATH"

(cd "$ROOT_DIR/dist" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")

echo "Done!"
ls -lh "$DMG_PATH" "$SHA_PATH"
cat "$SHA_PATH"
