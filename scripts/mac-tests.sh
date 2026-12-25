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

swift build --build-tests || exit 1
# One mouse, so runs take turns. shlock notices when the process that holds the lock is gone.
until shlock -p $$ -f /tmp/open-dive-screen.lock; do echo "waiting for the screen, in use by process $(cat /tmp/open-dive-screen.lock)"; sleep 5; done
trap 'rm -f /tmp/open-dive-screen.lock' EXIT
# Past the limit something hangs: say where, and give up.
limit="${HANG_AFTER:-$(wants full && echo 1500 || echo 420)}"
(sleep "$limit"; sample "$(pgrep -f 'OpenDivePackageTests|swiftpm-testing' | tail -1)" 1 -file stacks.txt; pkill -f 'OpenDivePackageTests|swiftpm-testing') &
guard=$!
script -q test.log swift test --skip-build --filter "$filter" # line by line; the log decides, below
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
