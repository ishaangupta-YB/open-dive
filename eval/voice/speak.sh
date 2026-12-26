#!/bin/bash
# speak.sh <folder>: reads commands.json aloud with voices of macOS, one file for each voice and command: <voice>-<number>.wav, 16 kHz.
# On a Mac. The files are for testing and stay out of the repository: Apple does not license its voices for anything else.
cd "$(dirname "$0")" || exit 2
out="$1"; mkdir -p "$out"
n=0
/usr/bin/python3 -c 'import json; print("\n".join(c["text"] for c in json.load(open("commands.json"))))' | while read -r text; do
  for voice in ${VOICES:-Samantha Daniel Karen Rishi Moira}; do say -v "$voice" -o "$out/$voice-$(printf %02d $n).wav" --data-format=LEI16@16000 "$text" || exit 1; done
  n=$((n + 1))
done
ls "$out" | wc -l
