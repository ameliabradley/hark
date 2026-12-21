#!/usr/bin/env bash
#
# Wraps the SPM binary into a real Hark.app bundle.
#
# This is not optional packaging. EventKit permission prompts are driven by
# NSCalendarsFullAccessUsageDescription, and TCC only reads that key from an
# app bundle's Info.plist. A bare `swift run` binary gets denied at the prompt
# with no explanation, so always launch via the bundle.
#
# Usage:  Scripts/bundle.sh [debug|release]

set -euo pipefail

CONFIG="${1:-debug}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/Hark.app"
VERSION="0.1.0"

echo "==> Building ($CONFIG)"
swift build -c "$CONFIG" --package-path "$ROOT"

BIN="$(swift build -c "$CONFIG" --package-path "$ROOT" --show-bin-path)/Hark"
if [[ ! -x "$BIN" ]]; then
  echo "error: no binary at $BIN" >&2
  exit 1
fi

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Hark"

if [[ -d "$ROOT/Resources" ]]; then
  echo "==> Copying resources"
  find "$ROOT/Resources" -maxdepth 1 -type f \
    \( -name '*.icns' -o -name '*.png' \) \
    -exec cp {} "$APP/Contents/Resources/" \;
fi

# macOS 26 draws app icons from a compiled asset catalog. Without one it
# falls back to AppIcon.icns, which cannot carry the layering or the glass
# treatment the .icon describes.
#
# actool only ships with full Xcode, so this is best-effort: when it isn't
# available the committed Resources/AppIcon.icns (flattened from the same
# layers) is used instead and the app still looks right, just flat.
if [[ -d "$ROOT/AppIcon.icon" ]] && xcrun -f actool >/dev/null 2>&1; then
  echo "==> Compiling AppIcon.icon"
  ICONTMP="$(mktemp -d)"
  if xcrun actool "$ROOT/AppIcon.icon" \
       --compile "$ICONTMP" \
       --app-icon AppIcon \
       --platform macosx \
       --minimum-deployment-target 26.0 \
       --output-partial-info-plist "$ICONTMP/partial.plist" >/dev/null 2>&1 \
     && [[ -f "$ICONTMP/Assets.car" ]]; then
    cp "$ICONTMP/Assets.car" "$APP/Contents/Resources/Assets.car"
    # actool also emits an .icns, but only at 16pt and 128pt — it assumes the
    # asset catalog does the work. Keep ours, which has every size, so older
    # systems that ignore Assets.car still get a usable icon.
    echo "    Assets.car installed (icns kept as fallback)"
  else
    echo "    actool failed — falling back to Resources/AppIcon.icns" >&2
  fi
  rm -rf "$ICONTMP"
else
  echo "==> actool unavailable — using Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>                   <string>Hark</string>
    <key>CFBundleDisplayName</key>            <string>Hark</string>
    <key>CFBundleIdentifier</key>             <string>com.ameliabradley.hark</string>
    <key>CFBundleExecutable</key>             <string>Hark</string>
    <key>CFBundlePackageType</key>            <string>APPL</string>
    <key>CFBundleShortVersionString</key>     <string>$VERSION</string>
    <key>CFBundleVersion</key>                <string>$VERSION</string>
    <key>CFBundleInfoDictionaryVersion</key>  <string>6.0</string>
    <key>CFBundleIconFile</key>               <string>AppIcon</string>
    <key>CFBundleIconName</key>               <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>         <string>14.0</string>

    <!-- Menu-bar only: no Dock icon, no main window. -->
    <key>LSUIElement</key>                    <true/>

    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Hark reads your calendar so it can alert you before meetings.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>Hark reads your calendar so it can alert you before meetings.</string>
    <key>NSFocusStatusUsageDescription</key>
    <string>Hark checks whether a Focus mode is active, so it can optionally stay quiet.</string>
</dict>
</plist>
PLIST

IDENTITY="${HARK_SIGN_IDENTITY:-}"
if [[ -n "$IDENTITY" ]]; then
  # A secure timestamp and the hardened runtime are both prerequisites for
  # notarization, so a real identity always gets them. Only a Developer ID
  # identity is worth using here — see the note below.
  echo "==> Signing as '$IDENTITY'"
  codesign --force --sign "$IDENTITY" --timestamp --options runtime "$APP"
else
  # Ad-hoc signatures cannot carry a timestamp; there is no identity to
  # countersign them.
  echo "==> Signing (ad-hoc)"
  codesign --force --sign - --timestamp=none "$APP"
fi

echo
echo "Built $APP"

if [[ -z "$IDENTITY" ]]; then
  echo
  echo "Note: ad-hoc signed, which is the right default for local use."
  echo "The signature changes on every rebuild, so macOS can treat each build as"
  echo "a new app. In practice TCC has held the calendar grant across rebuilds."
  echo
  echo "Do NOT fix this with a self-signed identity: 'security add-trusted-cert'"
  echo "writes to the user trust domain, tccd runs as root and never sees it, so"
  echo "the app silently loses calendar access. Only a Developer ID identity is"
  echo "worth setting HARK_SIGN_IDENTITY to. See README 'Signing'."
fi

echo
echo "Install to /Applications (do this before enabling launch-at-login):"
echo "    Scripts/install.sh"
