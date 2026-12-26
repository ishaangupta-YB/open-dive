#!/bin/bash
# Builds dist/Open-Dive.dmg with the app and a link to Applications. Not notarised: macOS asks before it opens the first time.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="$(./scripts/make-app.sh | tail -1)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
NAME="$(basename "$APP" .app)"
hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -ov -format UDZO "dist/${NAME// /-}.dmg"
echo "dist/${NAME// /-}.dmg"
