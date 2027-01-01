#!/bin/bash
# Puts dist/Open-Dive-<version>.dmg on GitHub as a draft release. Nobody sees a draft until the owner publishes it.
# The download links in README.md and docs/index.html point at the latest published release.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(cat VERSION)"; DMG="dist/Open-Dive-$VERSION.dmg"
[ -f "$DMG" ] || { echo "draft-release.sh: no $DMG. Run scripts/make-dmg.sh first." >&2; exit 1; }
COMMIT="$(awk -v v="$VERSION" '$1 == v { print $3 }' RELEASES)"
[ -n "$COMMIT" ] || { echo "draft-release.sh: RELEASES has no line for $VERSION." >&2; exit 1; }
gh release create "v$VERSION" "$DMG" --draft --target "$(git rev-parse "$COMMIT")" --title "Open Dive $VERSION" --notes-file "docs/notes/$VERSION.md"
