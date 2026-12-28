#!/bin/bash
# run.sh <opendive-eval> <folder for the results>: the 92 fresh signs once plain and once with the sheet, in turns, 12 at a time, so that a
# run that is cut off is still fair. Then the 8 repaired items. About 192 requests, one at a time, under ten a minute.
cd "$(dirname "$0")" || exit 2
tool="$1" out="$2" M="sybil:deepseek-ai/DeepSeek-V4.1-Flash-1214"
mkdir -p "$out"
python3 - "$out" <<'PY'
import json, random, sys
items = json.load(open("signs.json")); random.Random(28).shuffle(items) # no app all at the end
for n in range(0, len(items), 12): json.dump(items[n:n + 12], open(f"{sys.argv[1]}/part-{n // 12}.json", "w"))
PY
for part in "$out"/part-*.json; do
  n=$(basename "$part" .json); order="plain sheet"; [ $((${n#part-} % 2)) = 1 ] && order="sheet plain"
  for way in $order; do "$tool" screens --model "$M" --folder "$way" --items "$part" --pause 5 --out "$out/$way.jsonl" >> "$out/log" 2>&1; done
done
"$tool" screens --model "$M" --folder ../screens --items repaired.json --pause 5 --out "$out/repaired.jsonl" >> "$out/log" 2>&1
echo over >> "$out/log"
