#!/usr/bin/env bash
#
# Installs build/Hark.app to /Applications and relaunches it.
#
# Launch-at-login registers a specific path. Running Hark out of the build
# folder means the next `swift build` swaps the binary underneath macOS and a
# `rm -rf build/` breaks startup silently — so anything you actually rely on
# should live in /Applications.
#
# Usage:  Scripts/install.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$ROOT/build/Hark.app"
DEST="/Applications/Hark.app"

if [[ ! -d "$SRC" ]]; then
  echo "error: $SRC not found — run Scripts/bundle.sh first" >&2
  exit 1
fi

# Only ever replace something that is actually Hark.
if [[ -e "$DEST" ]]; then
  EXISTING="$(defaults read "$DEST/Contents/Info" CFBundleIdentifier 2>/dev/null || echo "")"
  if [[ "$EXISTING" != "com.ameliabradley.hark" ]]; then
    echo "error: $DEST exists and is not Hark (id: ${EXISTING:-unknown}) — refusing" >&2
    exit 1
  fi
  echo "==> Replacing existing $DEST"
fi

if pgrep -f "Hark.app/Contents/MacOS/Hark" >/dev/null; then
  echo "==> Quitting the running copy"
  osascript -e 'quit app "Hark"' 2>/dev/null || pkill -f "Hark.app/Contents/MacOS/Hark" || true
  sleep 1
fi

rm -rf "$DEST"
cp -R "$SRC" "$DEST"
echo "==> Installed $DEST"

open "$DEST"
echo "==> Launched"
echo
echo "If you turn on 'Open Hark at login', macOS may list it under"
echo "System Settings → General → Login Items as needing approval."
