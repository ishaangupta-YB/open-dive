#!/bin/bash
# test.sh [filter]: builds, then runs the Linux tests, the independent suites side by side.
# The tests that measure how fast a stop is, or give a task 300 ms, go first and alone: beside the attack tests, which keep every core busy
# for ten seconds, they fail for no reason. The lock keeps
# agents that work at the same time from disturbing each other's measurements.
# The runners are started directly, because `swift test` lets only one run at a time.
cd "$(dirname "$0")/.." || exit 2
swift build --build-tests 2>&1 | sed $'s/\x1b\\[[0-9;]*m//g' | grep -E "^/.*error:|^macro.*error:|^error: [^S]|^Build complete" | sort -u
[ "${PIPESTATUS[0]}" -eq 0 ] || exit 1
bin="$(swift build --show-bin-path)"; logs="$(mktemp -d)"; failed=0
run() { # as on macOS threads, which have 512 KB of stack
  local suite="$1"; shift
  (ulimit -s 512; "$bin/$suite-test-runner" --testing-library swift-testing ${filter:+--filter "$filter"} "$@" >> "$logs/$suite.log" 2>&1)
}
filter="$1"
exec 9> /tmp/open-dive-tests.lock; flock 9
if [ -z "$filter" ]; then
  filter='TaskRunnerTests|LimitTests' run OpenDiveCoreTests
  run OpenDiveCoreTests --skip 'TaskRunnerTests|LimitTests'
else run OpenDiveCoreTests; fi
others=(); alone='stopWorksWhateverHangs|instantMeansInstant'; skip=()
if [ -z "$filter" ]; then filter="$alone" run OpenDiveSessionTests; skip=(--skip "$alone"); fi
for r in "$bin"/*-test-runner; do
  n="$(basename "$r" -test-runner)"; [ "$n" = OpenDiveCoreTests ] && continue
  others+=("$n")
  if [ "$n" = OpenDiveSessionTests ]; then run "$n" "${skip[@]}" & else run "$n" & fi
done
wait
flock -u 9
for n in OpenDiveCoreTests "${others[@]}"; do
  # With a filter, a suite may have nothing to run. Something has to, or the name was wrong.
  [ -n "$filter" ] && ! grep -q 'Test run started' "$logs/$n.log" && continue
  ran=1
  echo "$n: $(./scripts/check-test-log.sh "$logs/$n.log")"
  ./scripts/check-test-log.sh "$logs/$n.log" > /dev/null || { failed=1; grep -E '✘|error:|Fatal' "$logs/$n.log" | head -20; tail -3 "$logs/$n.log"; }
done
rm -rf "$logs"
[ -n "$ran" ] || { echo "no test matches '$filter'"; failed=1; }
exit $failed
