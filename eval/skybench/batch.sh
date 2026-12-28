#!/bin/bash
# batch.sh <name> <challenge>:<first>-<last> ...: runs one after the other with MODEL, into dist/skybench/<name>/, one line each in runs.jsonl.
# The same command goes on where it stopped. It stops by itself when the service says that the day's allowance is used up.
set -u
here="$(cd "$(dirname "$0")" && pwd)"; name=$1; shift
export OUT="${OUT:-$here/../../dist/skybench}/$name" PER_MINUTE=${PER_MINUTE:-10}; mkdir -p "$OUT"; lines="$OUT/runs.jsonl"; touch "$lines"
broken=0
for part in "$@"; do
  challenge=${part%%:*}; range=${part#*:}
  for seed in $(seq "${range%-*}" "${range#*-}"); do
    grep -q "\"run\": \"$challenge-$seed-.*\"broken\": false" "$lines" && continue
    began=$SECONDS
    line=$("$here/run.sh" "$seed" "$challenge" | tail -1); echo "$line" | tee -a "$lines"
    if grep -q '"broken": true' <<< "$line"; then broken=$((broken + 1)); else broken=0; fi
    [ $broken -ge 2 ] && { echo "two runs in a row broke because of the service. The same command goes on later."; exit 3; }
    # A free service counts requests by the minute: begin with an empty minute, and the clock measures us instead of the queue.
    left=$((${GAP:-61} - SECONDS + began)); [ $left -gt 0 ] && sleep $left
  done
done
