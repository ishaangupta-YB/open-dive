pkill -x OpenDive; sleep 1
mkdir -p ~/od/kept; [ -d ~/od/kept/OpenDive-0.2.2.app ] || { defaults export dev.opendive.app ~/od/kept/prefs-0.2.2.plist; cp -R ~/Library/Application\ Support/dev.opendive.app ~/od/kept/support-0.2.2; mv ~/Applications/Open\ Dive.app ~/od/kept/OpenDive-0.2.2.app; }
hdiutil attach -quiet -nobrowse -mountpoint /tmp/odmg ~/od/claude-phase-3b/dist/Open-Dive-0.3.0.dmg && rm -rf ~/Applications/Open\ Dive.app && cp -R "/tmp/odmg/Open Dive.app" ~/Applications/ ; hdiutil detach -quiet /tmp/odmg
A=~/Applications/Open\ Dive.app
/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" -c "Print :CFBundleVersion" -c "Print :OpenDiveCommit" "$A/Contents/Info.plist"
codesign -dv "$A" 2>&1 | grep -E "Authority|Signature|Identifier"; codesign --verify --strict "$A" && echo signature ok
open "$A"; sleep 6; pgrep -lx OpenDive
