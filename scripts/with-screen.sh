#!/bin/bash
# with-screen.sh [command]: one mouse, so whoever needs it takes turns, in the order they came. shlock and the queue
# both notice when a process is gone. Can also be sourced, and then holds the screen until that script ends.
queue=/tmp/open-dive-queue; mkdir -p "$queue"; ticket="$(date +%s).$$"; touch "$queue/$ticket"
trap 'rm -f "$queue/$ticket"' EXIT
first() { for t in $(ls "$queue" | sort -n); do if kill -0 "${t##*.}" 2>/dev/null; then echo "$t"; return; else rm -f "$queue/$t"; fi; done; }
said=""
until [ "$(first)" = "$ticket" ] && shlock -p $$ -f /tmp/open-dive-screen.lock; do
  now="waiting for the screen, $(ls "$queue" | wc -l | tr -d ' ') in the queue, in use by process $(cat /tmp/open-dive-screen.lock 2>/dev/null)"
  [ "$now" = "$said" ] || echo "$now"
  said="$now"; sleep 2
done
rm -f "$queue/$ticket"
trap 'rm -f /tmp/open-dive-screen.lock' EXIT
if [ "${BASH_SOURCE[0]}" = "$0" ]; then "$@"; fi
