#!/bin/bash
# Builds dist/Open Dive.app. Signs ad hoc unless SIGN_IDENTITY is set.
# macOS ties permissions to the signature: ad hoc builds lose them on every rebuild.
set -euo pipefail
cd "$(dirname "$0")/.."
brand() { sed -n "s/.*static let $1 = \"\(.*\)\"/\1/p" Sources/OpenDiveCore/Brand.swift; }
NAME="$(brand name)"; ID="$(brand bundleID)"; VERSION="${VERSION:-0.0.1}"
swift build -c release --product OpenDiveLauncher
APP="dist/$NAME.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/OpenDiveLauncher" "$APP/Contents/MacOS/OpenDive"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>OpenDive</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleName</key><string>$NAME</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>${BUILD_NUMBER:-1}</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>To hear what you ask for. Audio is only used while listening is on.</string>
</dict></plist>
PLIST
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
echo "$APP"
