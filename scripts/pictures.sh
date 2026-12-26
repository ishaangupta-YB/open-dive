#!/bin/bash
# pictures.sh <folder> [state;...]: photographs the bar and its question in every situation, light and dark, on the Mac this is
# started on, as <folder>/<state>-<light|dark>.png. For somebody to look at: no test knows whether a window is beautiful.
cd "$(dirname "$0")/.." || exit 2
out="$1"; rm -rf "$out"; mkdir -p "$out"
IFS=';' read -ra states <<< "${2:-idle;listening;listening, with words;holding the key;holding the key, with words;understanding;nothing heard;no microphone;working, listening;working;working, with a queue;paused by the person;paused on request;done;stalled;error;review;review, a payment}"
swift build --product OpenDiveStage || exit 1
. ./scripts/with-screen.sh
pipe="$out/lines"; mkfifo "$pipe"
.build/debug/OpenDiveStage idle bar < "$pipe" > "$out/said.txt" & stage=$!
exec 3> "$pipe"; until grep -q ready "$out/said.txt"; do sleep 0.2; done; sleep 0.5
tell() { echo "$1" >&3; sleep "${2:-0.2}"; }
tell photo
shoot() { screencapture -x -R 380,0,520,620 "$out/$1.png"; }
for mode in light dark; do
  tell $mode
  for state in "${states[@]}"; do tell "$state" 0.8; name="${state//,/}"; shoot "${name// /-}-$mode"; done
  tell working; tell write; tell "text And tell Ann that I will bring the slides" 0.7; shoot "writing-$mode"; tell minimise 0.7; shoot "small-$mode"; tell write; tell "text "; tell idle; tell working; tell write
done
# The small sign for each state, and the card in the corner with it.
for mode in light dark; do
  tell $mode; tell idle; tell sign 0.8
  for state in listening understanding working "paused by the person" review done stalled "nothing heard"; do
    tell "$state" 1; tell sign 1; name="sign-${state// /-}-$mode"
    screencapture -x -R 480,20,320,90 "$out/$name.png"; screencapture -x -R 900,440,380,290 "$out/card-${name#sign-}.png"
  done
done
exec 3>&-; kill $stage; rm "$pipe"; tail -3 "$out/said.txt"
tar czf "$out.tgz" -C "$out" .
