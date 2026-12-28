#!/bin/bash
# run.sh <seed> [challenge]: one run of SkyBench on a private Linux display, with our runner in its browser.
# MODEL=sybil:deepseek-ai/DeepSeek-V4.1-Flash-1214 [EFFORT=low] [OUT=dir], or SOLVE=1 for the scripted proof without a model (and EMPTY=1 for a form left empty).
# The benchmark itself is not changed: pinned commit, its page, prompt, clock and checker (plan/SKYBENCH.md).
set -eu
here="$(cd "$(dirname "$0")" && pwd)"; root="$(cd "$here/../.." && pwd)"
seed=$1; challenge=${2:-job-application}
bench=${SKYBENCH:-/tmp/skybench}; pin=2517af99e969f0f025d735310642f2d8e6c460af
[ -d "$bench/.git" ] || git clone -q https://github.com/0xtigerclaw/skybench "$bench"
[ "$(git -C "$bench" rev-parse HEAD)" = $pin ] && [ -z "$(git -C "$bench" status --porcelain -- . ':!results/local')" ] || { echo "$bench is not the pinned, untouched benchmark"; exit 2; }
out=${OUT:-$root/dist/skybench}/$challenge-$seed-$(date +%m%d-%H%M%S); mkdir -p "$out"
export BENCH_OUT="$out" ROOT="$root" CHROME=${CHROME:-/opt/pw-browsers/chromium} MODEL=${MODEL:-} EFFORT=${EFFORT:-} STEPS=
if [ "${SOLVE:-}" ]; then STEPS="$out/steps.json"; python3 "$here/solve.py" "$bench" "$challenge" "$seed" ${EMPTY:+empty} > "$STEPS"; MODEL=scripted; fi
[ "$MODEL" ] || { echo "MODEL is missing"; exit 2; }
# As in their cloud/desktop.sh: no developer tools and no scripts in the address bar.
for d in /etc/chromium /etc/opt/chrome_for_testing /etc/opt/chrome; do mkdir -p $d/policies/managed; echo '{"DeveloperToolsAvailability": 2, "URLBlocklist": ["javascript://*", "view-source:*"]}' > $d/policies/managed/skybench.json; done
# Its own display and port, so that runs can stand side by side.
n=$((1000 + $$ % 8000)); display=:$n; export BENCH_PORT=$((20000 + n))
Xvfb $display -screen 0 1440x900x24 -nolisten tcp > "$out/xvfb.log" 2>&1 & x=$!
trap 'kill $x 2>/dev/null; sleep 0.5; rm -rf "$out/home" "$out/profile" 2>/dev/null; true' EXIT
export DISPLAY=$display HOME="$out/home" LANG=C.UTF-8 GTK_A11Y=none; mkdir -p "$HOME"
for _ in $(seq 50); do xdpyinfo > /dev/null 2>&1 && break; sleep 0.1; done
xsetroot -solid grey50
openbox --config-file "$bench/cloud/openbox.xml" > "$out/openbox.log" 2>&1 &
export BROWSER="$here/browser.sh %s &"
version=$(git -C "$root" rev-parse --short HEAD)
cd "$bench"
dbus-run-session -- python3 skybench.py run --agent open-dive-core --agent-version "$version" --model "$MODEL" --where cloud --billing api \
  --challenge "$challenge" --seed "$seed" --helped 0 --out "$out" --cmd "$here/agent.sh {prompt}" > "$out/terminal.log" 2>&1 || true
python3 "$here/told.py" "$out"
