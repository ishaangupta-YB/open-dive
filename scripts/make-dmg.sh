#!/bin/bash
# Builds dist/Open-Dive-<version>.dmg with the app and a link to Applications. Not notarised: macOS asks before it opens the first time.
# Whoever gives it to somebody adds its line to RELEASES.
set -euo pipefail
cd "$(dirname "$0")/.."
# From scratch. Swift 6.4 can leave a file as it was although a type in it has changed (see CLAUDE.md), and nobody would notice before the user does.
rm -rf .build/release .build/*/release
APP="$(./scripts/make-app.sh | tail -1)"
read_plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
VERSION="$(read_plist CFBundleShortVersionString)"; BUILD="$(read_plist CFBundleVersion)"; COMMIT="$(read_plist OpenDiveCommit)"
case "$COMMIT" in *changed*) echo "make-dmg.sh: commit first. Nobody could tell what is in this build." >&2; exit 1;; esac
USED="$(awk -v v="$VERSION" '$1 == v { print $3 }' RELEASES)"
if [ -n "$USED" ] && [ "$USED" != "$COMMIT" ]; then echo "make-dmg.sh: $VERSION is commit $USED already. Raise VERSION." >&2; exit 1; fi
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
NAME="$(basename "$APP" .app)"
hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "dist/${NAME// /-}-$VERSION.dmg"
echo "dist/${NAME// /-}-$VERSION.dmg"
