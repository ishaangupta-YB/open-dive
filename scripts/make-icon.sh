#!/bin/bash
# make-icon.sh: draws Resources/AppIcon.icns from `AppMark` in Sources/OpenDiveApp/Look.swift, on a Mac. Only needed when that changes.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build --product OpenDiveStage
folder="$(mktemp -d)/AppIcon.iconset"; mkdir -p "$folder" Resources
said="$(mktemp)"
.build/debug/OpenDiveStage idle < <(echo "icon $folder"; sleep 20) > "$said" & stage=$!
for _ in $(seq 100); do grep -q drawn "$said" && break; sleep 0.2; done
kill $stage
iconutil -c icns "$folder" -o Resources/AppIcon.icns
cp "$folder/icon_512x512.png" dist/icon.png
