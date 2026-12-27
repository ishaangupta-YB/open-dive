#!/bin/bash
# mac-tests.sh <filter> [full] [mutate] [package]: the macOS tests, on the Mac this is started on.
# They take over its screen, mouse and keyboard, and need Accessibility and Screen Recording for whatever
# starts them. CI uses this, and scripts/mac.py runs it on a Daytona Mac.
#   filter   test names, for example 'TypingTests|StopTests', or . for all
#   full     the acceptance run counts, minutes instead of seconds
#   mutate   then plant every fault in Tests/OpenDiveMacTests/Mutations and see whether a test notices
#   package  then build the app, launch it and take a picture
cd "$(dirname "$0")/.." || exit 2
filter="$1"; shift
wants() { [[ " $wanted " == *" $1 "* ]]; }
wanted="$*"; failed=0
export OPENDIVE_LIVE_DESKTOP=1 STOP_RUNS="${STOP_RUNS:-1000}" CONTROL_FULL=""
if wants full; then CONTROL_FULL=1; fi

# A whole run decides about a build that somebody gets. Swift 6.4 may leave a file as it was although a type in it has grown, and
# then programs crash or, worse, pass: 30 tests failed for that on 2026-12-27.
[ "$filter" = . ] && rm -rf .build/debug .build/*/debug
swift build --build-tests || exit 1
. ./scripts/with-screen.sh
xcrun swiftc -o .build/tidy scripts/tidy.swift && .build/tidy
# Past the limit something hangs: say where, and give up.
limit="${HANG_AFTER:-$(wants full && echo 2400 || echo 1200)}"
(sleep "$limit"; sample "$(pgrep -f 'OpenDivePackageTests|swiftpm-testing' | tail -1)" 1 -file stacks.txt; pkill -f 'OpenDivePackageTests|swiftpm-testing'; pkill -f "$PWD.*OpenDiveFixture") &
guard=$!
# The app's tests after the others: both use the one mouse, and each target only takes turns with itself.
# In between the screen is cleared again: folders the driver's tests opened come up over our windows as soon as another app quits.
# Before both what needs no screen, and the speech model, which takes the whole processor while it loads: beside them typing
# stops halfway and a stop takes longer than it may.
# What measures a stop or a limit runs alone, as in scripts/test.sh: beside the attack tests, which keep every core busy, it says nothing.
alone='TaskRunnerTests|LimitTests|NumberTests|stopWorksWhateverHangs|instantMeansInstant|stopInTheLastWord|closingWaitsForNo|aLostSentence|aStopDoesNotWait'
rm -f test.log
if [ "$filter" = . ]; then
  script -aq test.log swift test --skip-build --no-parallel --filter "$alone" --skip OpenDiveAppTests --skip OpenDiveMacTests
  script -aq test.log swift test --skip-build --skip "$alone" --skip OpenDiveAppTests --skip OpenDiveMacTests
else script -aq test.log swift test --skip-build --filter "$filter" --skip OpenDiveAppTests --skip OpenDiveMacTests; fi # line by line; the log decides, below
script -aq test.log swift test --skip-build --filter "OpenDiveMacTests.VoiceTests.*($filter)"
script -aq test.log swift test --skip-build --filter "OpenDiveMacTests.*($filter)" --skip OpenDiveMacTests.VoiceTests
.build/tidy
script -aq test.log swift test --skip-build --filter "OpenDiveAppTests.*($filter)"
pkill -P "$guard"; kill "$guard" 2>/dev/null
./scripts/check-test-log.sh test.log || failed=1

# Also after a failed test: the two answer different questions.
if wants mutate; then CONTROL_FULL="" ./scripts/mutate.sh Tests/OpenDiveMacTests/Mutations || failed=1; fi

if wants package; then
  if ./scripts/make-app.sh && open "dist/$(sed -n 's/.*static let name = "\(.*\)"/\1/p' Sources/OpenDiveCore/Brand.swift).app" && sleep 4 && pgrep -x OpenDive; then
    screencapture -x app.png
    pkill -x OpenDive
    echo "package ok"
  else echo "package FAILED"; failed=1; fi
fi
exit $failed
