#!/bin/bash
# Builds Meow and puts it together as an app at the path given (install.sh runs it).
# Usage: bash scripts/bundle.sh <path to Meow.app>
# Its version is the highest number in WHATS-NEW.md (or MEOW_VERSION): Meow compares it with the one on GitHub.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${1:?Usage: bash scripts/bundle.sh <path to Meow.app>}"
BUNDLE_ID="local.meow.beta"
VERSION="${MEOW_VERSION:-$(sed -n 's/^## \([0-9][0-9]*\)$/\1/p' WHATS-NEW.md | sort -n | tail -1)}"

swift build -c release
BIN="$(swift build -c release --show-bin-path)"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
rm -rf "$APP/Contents/Frameworks" # (of versions before 2)
# (Put in place in one step: a copy written over the running app could take it down mid-save.)
cp "$BIN/Meow" "$APP/Contents/MacOS/Meow.new"
mv -f "$APP/Contents/MacOS/Meow.new" "$APP/Contents/MacOS/Meow"
cp LICENSE "$APP/Contents/Resources/LICENSE"
# What the "Set Up Meow" window installs: the hook scripts, and the extension Chrome loads (from here).
cp scripts/meow-hook.sh scripts/meow-ask.sh "$APP/Contents/Resources/"
rm -rf "$APP/Contents/Resources/chrome-extension"
cp -R chrome-extension "$APP/Contents/Resources/chrome-extension"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Meow</string>
  <key>CFBundleDisplayName</key><string>Meow</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>Meow</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Meow brings the right Chrome tab, terminal tab or Claude window to the front when you click a session.</string>
</dict>
</plist>
PLIST
# Signed for this Mac only ("ad hoc").
# (With this Mac's own certificate when there is one: see local-signing.sh.)
bash scripts/local-signing.sh --sign "$APP" >/dev/null 2>&1 || codesign --force --sign - "$APP" >/dev/null 2>&1 || true
touch "$APP" # so Finder and System Settings pick up the icon
