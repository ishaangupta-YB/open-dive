#!/bin/bash
# Builds dist/Open Dive.app. Signs with SIGN_IDENTITY, else with the certificate of scripts/make-identity.sh, else ad hoc.
# macOS ties permissions to the signature: ad hoc builds lose them on every rebuild.
set -euo pipefail
cd "$(dirname "$0")/.."
brand() { sed -n "s/.*static let $1 = \"\(.*\)\"/\1/p" Sources/OpenDiveCore/Brand.swift; }
NAME="$(brand name)"; ID="$(brand bundleID)"
VERSION="$(cat VERSION)"
# The build number is the number of commits up to this one, so it only grows. A Mac that got its files from mac.py finds both in BUILT_FROM.
if COMMIT="$(git rev-parse --short HEAD 2>/dev/null)"; then
  BUILD="$(git rev-list --count HEAD)"; [ -z "$(git status --porcelain)" ] || COMMIT="$COMMIT, changed"
elif [ -f BUILT_FROM ]; then read -r BUILD COMMIT < BUILT_FROM
else echo "make-app.sh: no commit, so this build could not be told from others" >&2; exit 1; fi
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
<key>CFBundleVersion</key><string>$BUILD</string>
<key>OpenDiveCommit</key><string>$COMMIT</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSMicrophoneUsageDescription</key><string>To hear what you ask for, only while listening is on. The sound stays on this Mac unless you choose a service in Settings, and is not kept.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>To turn what you say into text on this Mac. The sound is not sent to Apple.</string>
</dict></plist>
PLIST
# The hardened runtime keeps the microphone from an app that does not say it uses one, whatever the person allowed.
ENTITLEMENTS="$(mktemp)"; trap 'rm -f "$ENTITLEMENTS"' EXIT
cat > "$ENTITLEMENTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.device.audio-input</key><true/></dict></plist>
PLIST
# With the certificate of scripts/make-identity.sh macOS keeps the permissions from one build to the next.
OURS="$HOME/Library/Keychains/open-dive-signing.keychain-db"
if [ -z "${SIGN_IDENTITY:-}" ] && [ -f "$OURS" ]; then
  security unlock-keychain -p "$(cat "$HOME/Library/Application Support/open-dive-signing")" "$OURS"
  SIGN_IDENTITY="$(security find-identity "$OURS" | awk '/Open Dive Local Signing/ { print $2; exit }')"
fi
codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
echo "$APP"
