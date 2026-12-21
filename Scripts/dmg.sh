#!/usr/bin/env bash
#
# Packages build/Hark.app into a distributable disk image.
#
# The result is NOT notarized. Gatekeeper quarantines anything downloaded from
# the internet, and an ad-hoc signed app under quarantine is refused outright
# with "Apple could not verify Hark is free of malware". Since macOS 15 there
# is no Control-click bypass, so whoever downloads this has to clear the
# quarantine flag by hand or approve it in System Settings. Release notes have
# to say so.
#
# Fixing that properly means a Developer ID identity and notarytool; see
# README "Signing". bundle.sh already applies the hardened runtime and a
# secure timestamp when HARK_SIGN_IDENTITY is set, which is what notarization
# requires.
#
# Usage:  Scripts/bundle.sh release && Scripts/dmg.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/Hark.app"
DIST="$ROOT/dist"

if [[ ! -d "$APP" ]]; then
  echo "error: $APP not found — run Scripts/bundle.sh release first" >&2
  exit 1
fi

# Take the version from the bundle rather than repeating it here, so the file
# name can never disagree with what is inside it.
VERSION="$(defaults read "$APP/Contents/Info" CFBundleShortVersionString)"
DMG="$DIST/Hark-$VERSION.dmg"

echo "==> Packaging Hark $VERSION"

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/Hark.app"
# Drag-to-install target. Without it the window is just a loose .app and
# people run it from the mounted image, which breaks on eject.
ln -s /Applications "$STAGE/Applications"

mkdir -p "$DIST"
rm -f "$DMG"
hdiutil create \
  -volname "Hark $VERSION" \
  -srcfolder "$STAGE" \
  -fs HFS+ \
  -format UDZO \
  -quiet \
  "$DMG"

# Verify the image actually mounts and carries the app, rather than trusting
# that hdiutil exited 0.
echo "==> Verifying"
MOUNT="$(mktemp -d)"
hdiutil attach "$DMG" -mountpoint "$MOUNT" -nobrowse -quiet
if [[ ! -x "$MOUNT/Hark.app/Contents/MacOS/Hark" ]]; then
  hdiutil detach "$MOUNT" -quiet || true
  echo "error: image mounted but has no runnable Hark.app" >&2
  exit 1
fi
codesign --verify --deep --strict "$MOUNT/Hark.app" 2>/dev/null \
  && echo "    signature verifies" \
  || echo "    warning: signature did not verify" >&2
hdiutil detach "$MOUNT" -quiet
rmdir "$MOUNT" 2>/dev/null || true

echo
echo "Built $DMG ($(du -h "$DMG" | cut -f1))"
echo
echo "Unnotarized. Tell people to run this after dragging it across:"
echo "    xattr -d com.apple.quarantine /Applications/Hark.app"
