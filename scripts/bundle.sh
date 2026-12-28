#!/bin/bash
# Builds Meow and puts it together as an app at the path given (install.sh, CI's download, release.sh).
# Usage: bash scripts/bundle.sh <path to Meow.app>
#
# Read from the environment, all optional (release.sh sets them; a build from source needs none):
#   MEOW_VERSION       the version people see (CFBundleShortVersionString), default 0.1
#   MEOW_BUILD         the build number updates are compared by (CFBundleVersion), default the commit count
#   MEOW_UNIVERSAL=1   build for Apple silicon and Intel Macs in one app (else for this Mac only)
#   SPARKLE_FEED_URL and SPARKLE_PUBLIC_KEY
#                        where updates are published and the key they are signed with. Only with both does
#                        the app look for updates (Sources/Meow/Updates.swift); without them it never
#                        connects anywhere and shows no update item.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${1:?Usage: bash scripts/bundle.sh <path to Meow.app>}"
BUNDLE_ID="local.meow.beta"
VERSION="${MEOW_VERSION:-0.1}"
BUILD="${MEOW_BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"

if [ "${MEOW_UNIVERSAL:-}" = "1" ]; then
  ARCHES=(--arch arm64 --arch x86_64)
else
  ARCHES=()
fi
swift build -c release ${ARCHES[@]+"${ARCHES[@]}"}
BIN="$(swift build -c release ${ARCHES[@]+"${ARCHES[@]}"} --show-bin-path)"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
# (Put in place in one step: a copy written over the running app could take it down mid-save.)
cp "$BIN/Meow" "$APP/Contents/MacOS/Meow.new"
mv -f "$APP/Contents/MacOS/Meow.new" "$APP/Contents/MacOS/Meow"
cp LICENSE "$APP/Contents/Resources/LICENSE"
# What the "Set Up Meow" window installs: the hook scripts, and the extension Chrome loads (from here).
cp scripts/meow-hook.sh scripts/meow-ask.sh "$APP/Contents/Resources/"
rm -rf "$APP/Contents/Resources/chrome-extension"
cp -R chrome-extension "$APP/Contents/Resources/chrome-extension"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Sparkle, as built (ditto keeps the framework's links, which its signature covers), without its XPC
# services: only a sandboxed app uses them, and Meow isn't sandboxed. That changes the framework, so it
# is signed again (for this Mac; release.sh signs it with the Developer ID).
FRAMEWORK="$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$FRAMEWORK"
ditto "$BIN/Sparkle.framework" "$FRAMEWORK"
rm -rf "$FRAMEWORK/XPCServices" "$FRAMEWORK/Versions/B/XPCServices"
codesign --force --sign - "$FRAMEWORK" >/dev/null 2>&1 || true

UPDATES=""
if [ -n "${SPARKLE_FEED_URL:-}" ] && [ -n "${SPARKLE_PUBLIC_KEY:-}" ]; then
  UPDATES="  <key>SUFeedURL</key><string>$SPARKLE_FEED_URL</string>
  <key>SUPublicEDKey</key><string>$SPARKLE_PUBLIC_KEY</string>"
fi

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
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>Meow brings the right Chrome tab, terminal tab or Claude window to the front when you click a session.</string>
$UPDATES
</dict>
</plist>
PLIST
# Signed for this Mac only ("ad hoc"); release.sh signs it again with a Developer ID when there is one.
# (Sparkle comes signed by its makers; the app's own signature is made around it.)
# (With this Mac's own certificate when there is one: see local-signing.sh.)
bash scripts/local-signing.sh --sign "$APP" >/dev/null 2>&1 || codesign --force --sign - "$APP" >/dev/null 2>&1 || true
touch "$APP" # so Finder and System Settings pick up the icon
