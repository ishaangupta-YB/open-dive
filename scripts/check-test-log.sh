#!/bin/bash
# check-test-log.sh <log>: fails unless every test run that started also finished and passed, and something ran.
# The exit code of `swift test` is not enough: a test that ends the process early exits with 0.
log="$(tr -d '\r' < "$1" | sed $'s/\x1b\\[[0-9;]*m//g')"
started=$(grep -c 'Test run started' <<<"$log")
passed=$(grep -cE '^✔ Test run with [0-9]+ tests? .*passed' <<<"$log")
ran=$(sed -nE 's/^✔ Test run with ([0-9]+) tests? .*/\1/p' <<<"$log" | awk '{ s += $1 } END { print s + 0 }')
[ "$started" -gt "$(grep -cE '^(✔|✘) Test run with' <<<"$log")" ] && echo "A TEST PROCESS DIED: some tests never ran. Look for \"Fatal error\" in the log"
echo "test runs started: $started, passed: $passed, tests: $ran"
[ "$started" -gt 0 ] && [ "$started" -eq "$passed" ] && [ "$ran" -gt 0 ] && ! grep -q '^✘ Test run' <<<"$log"
