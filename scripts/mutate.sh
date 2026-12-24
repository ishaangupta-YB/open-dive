#!/bin/bash
# mutate.sh <folder>: applies each patch in turn and checks that its tests notice.
# The first line of a patch names them:  # tests: StopTests|MouseTests
# Broken code never reaches the branch; CI runs this when a commit message says "[mutate]".
cd "$(dirname "$0")/.." || exit 2
missed=0
for patch in "$1"/*.patch; do
  tests=$(sed -n '1s/^# tests: //p' "$patch")
  git apply "$patch" || { echo "MUTATION $(basename "$patch"): does not apply"; missed=1; continue; }
  if ! swift build --build-tests > build.log 2>&1; then
    grep error: build.log | head -5; echo "MUTATION $(basename "$patch"): does not compile"; missed=1
  elif swift test --skip-build --filter "$tests" > mutation.log 2>&1 && ./scripts/check-test-log.sh mutation.log > /dev/null; then
    echo "MUTATION $(basename "$patch"): MISSED by $tests"; missed=1
  else
    echo "MUTATION $(basename "$patch"): caught by $(grep -oE '✘ Test [A-Za-z0-9]+' mutation.log | sort -u | cut -d' ' -f3 | grep -vx run | head -4 | xargs)"
  fi
  git apply -R "$patch"
done
exit $missed
