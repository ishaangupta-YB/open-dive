#!/bin/bash
# speak.sh <folder>: reads commands.json aloud with voices of macOS, one file for each voice and command: <voice>-<number>.wav, 16 kHz.
# SENTENCES=1: the 300 of sentences.json with their pauses instead, each by one voice in turn. Bench: PARTIALS=1 OpenDiveVoiceBench <folder> mac.
# On a Mac. The files are for testing and stay out of the repository: Apple does not license its voices for anything else.
cd "$(dirname "$0")" || exit 2
out="$1"; mkdir -p "$out"
if [ -n "$SENTENCES" ]; then
  /usr/bin/python3 - "$out" <<'PY'
import json, subprocess, sys
voices, all = ["Samantha", "Daniel", "Karen", "Rishi", "Moira"], json.load(open("sentences.json"))
json.dump([dict(text=s["text"], names=[]) for s in all], open(sys.argv[1] + "/commands.json", "w"))
for i, s in enumerate(all): subprocess.run(["say", "-v", voices[i % 5], "-o", f"{sys.argv[1]}/{voices[i % 5]}-{i:03d}.wav", "--data-format=LEI16@16000", s["say"]], check=True)
PY
  exit
fi
n=0
/usr/bin/python3 -c 'import json; print("\n".join(c["text"] for c in json.load(open("commands.json"))))' | while read -r text; do
  for voice in ${VOICES:-Samantha Daniel Karen Rishi Moira}; do say -v "$voice" -o "$out/$voice-$(printf %02d $n).wav" --data-format=LEI16@16000 "$text" || exit 1; done
  n=$((n + 1))
done
ls "$out" | wc -l
