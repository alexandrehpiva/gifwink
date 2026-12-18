#!/bin/bash
# Builds a drag-to-Applications disk image with a styled Finder window.
# If Finder scripting is not allowed, it still produces a working but plain image.
# Usage: make-dmg.sh <Gifwink.app> <background.png> <destination.dmg>
set -euo pipefail

APP="$1"
BACKGROUND="$2"
DEST="$3"
APP_NAME="$(basename "$APP")"
VOLUME="Gifwink"
STAGE="$(mktemp -d)"
RW_DIR="$(mktemp -d)"
RW="$RW_DIR/gifwink-rw.dmg"

cleanup() {
  hdiutil detach "/Volumes/$VOLUME" >/dev/null 2>&1 || true
  rm -rf "$STAGE" "$RW_DIR"
}
trap cleanup EXIT

mkdir -p "$(dirname "$DEST")"
rm -f "$DEST"
mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/$APP_NAME"
ln -s /Applications "$STAGE/Applications"
cp "$BACKGROUND" "$STAGE/.background/background.png"

hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -ov -format UDRW "$RW" >/dev/null
hdiutil attach "$RW" -nobrowse -mountpoint "/Volumes/$VOLUME" >/dev/null

if ! osascript >/dev/null 2>&1 <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOLUME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 542}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set background picture of viewOptions to file ".background:background.png"
    set position of item "$APP_NAME" of container window to {170, 190}
    set position of item "Applications" of container window to {490, 190}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
then
  echo "warning: Finder scripting failed; the disk image will have a plain layout" >&2
fi

sync
hdiutil detach "/Volumes/$VOLUME" >/dev/null
trap - EXIT
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DEST" >/dev/null
rm -rf "$STAGE" "$RW_DIR"
echo "Disk image: $DEST"
