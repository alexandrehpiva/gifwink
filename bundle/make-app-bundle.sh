#!/bin/bash
# Packages the executable as a menu bar .app and signs it with the local identity.
# Usage: make-app-bundle.sh <executable> <Info.plist> <destination.app> [AppIcon.icns]
set -euo pipefail

EXECUTABLE="$1"
INFO_PLIST="$2"
APP_DIR="$3"
ICON="${4:-}"
REPO="$(cd "$(dirname "$0")/.." && pwd)"
BIN_NAME="$(basename "$EXECUTABLE")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INFO_PLIST")"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$INFO_PLIST" "$APP_DIR/Contents/Info.plist"
cp "$EXECUTABLE" "$APP_DIR/Contents/MacOS/$BIN_NAME"
chmod 755 "$APP_DIR/Contents/MacOS/$BIN_NAME"
# Debug symbols carry the build machine's absolute paths; a shipped binary does not need them.
strip -S -x "$APP_DIR/Contents/MacOS/$BIN_NAME"
if [ -n "$ICON" ] && [ -f "$ICON" ]; then
  cp "$ICON" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi
cp -R "$REPO/Sources/GifwinkCore/Locales" "$APP_DIR/Contents/Resources/Locales"

# GIFWINK_SIGN=adhoc is only for demonstrating why a stable identity matters. Never ship it.
if [ "${GIFWINK_SIGN:-identity}" = "adhoc" ]; then
  codesign --force --sign - --identifier "$BUNDLE_ID" "$APP_DIR"
else
  IDENTITY="$(bash "$(dirname "$0")/ensure-codesign-identity.sh")"
  KEYCHAIN="${GIFWINK_KEYCHAIN:-$HOME/Library/Keychains/gifwink-codesign.keychain-db}"

  # On current macOS, codesign only finds the identity while its keychain is on the search list.
  # Add it for the duration of the signing and put the original list back afterwards.
  ORIGINAL_LIST=()
  while IFS= read -r entry; do
    entry="${entry//\"/}"
    ORIGINAL_LIST+=("$(echo "$entry" | sed -e 's/^[[:space:]]*//')")
  done < <(security list-keychains -d user)
  restore_keychains() {
    if [ "${#ORIGINAL_LIST[@]}" -gt 0 ]; then
      security list-keychains -d user -s "${ORIGINAL_LIST[@]}"
    fi
  }
  trap restore_keychains EXIT
  if [ "${#ORIGINAL_LIST[@]}" -gt 0 ]; then
    security list-keychains -d user -s "${ORIGINAL_LIST[@]}" "$KEYCHAIN"
  else
    security list-keychains -d user -s "$KEYCHAIN"
  fi

  codesign --force --sign "$IDENTITY" --identifier "$BUNDLE_ID" \
    --options runtime --entitlements "$REPO/bundle/Gifwink.entitlements" "$APP_DIR"
fi

echo "Bundle: $APP_DIR"
