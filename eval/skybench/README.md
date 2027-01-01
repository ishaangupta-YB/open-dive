# SkyBench with our runner

[SkyBench](https://github.com/0xtigerclaw/skybench), unchanged and pinned to one commit, against `TaskRunner`, policy and prompt as the app has them, on a Linux desktop in a container. It says something about our core. It says nothing about the Mac app's own eyes and hands. The rules we hold ourselves to are in `plan/SKYBENCH.md`.

Clone SkyBench and check out the pin before running the examples:

```bash
export SKYBENCH="${SKYBENCH:-/tmp/skybench}"
git clone https://github.com/0xtigerclaw/skybench "$SKYBENCH"
git -C "$SKYBENCH" checkout --detach 2517af99e969f0f025d735310642f2d8e6c460af
```

`run.sh` rejects a different commit or a dirty checkout, except for changes under `results/local`.

```bash
swift build --product opendive-eval
SOLVE=1 eval/skybench/run.sh 1                    # no model: proves that our driver can fill the form
SOLVE=1 EMPTY=1 eval/skybench/run.sh 1            # an empty form has to fail
MODEL=sybil:deepseek-ai/DeepSeek-V4.1-Flash-1214 eval/skybench/run.sh 1001
```

`batch.sh` runs many, one after the other, and goes on where it stopped. `fake.py` is a pretended model that knows the answers, to prove the chain without a real one.

Each run has a display, a port and a folder of its own: SkyBench's result, `record.json` (turns, times, tokens) and `transcript.md` (all the model saw and did). `run.sh` writes a browser policy under `/etc`, as SkyBench's own container does, so use it only in a container. Needs `xvfb openbox dbus-x11 at-spi2-core x11-utils x11-xserver-utils gir1.2-gtk-3.0 python3-gi`.

Nobody sits there to answer, so what our policy would ask is allowed and counted (`would_ask`).

2026-12-28, without a model: 12 application forms, 2 bookings and 1 planted line solved, 7 s and 3 s each; the empty form failed.
