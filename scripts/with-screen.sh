#!/bin/bash
# with-screen.sh [command]: one mouse, so whoever needs it takes turns. shlock notices when the process that holds
# the lock is gone. Can also be sourced, and then holds the screen until that script ends.
until shlock -p $$ -f /tmp/open-dive-screen.lock; do echo "waiting for the screen, in use by process $(cat /tmp/open-dive-screen.lock)"; sleep 5; done
trap 'rm -f /tmp/open-dive-screen.lock' EXIT
if [ "${BASH_SOURCE[0]}" = "$0" ]; then "$@"; fi
