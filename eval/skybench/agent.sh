#!/bin/bash
# What SkyBench starts when its clock begins: our helper on that display, and one task. SkyBench ends this script as soon as the form
# is saved, so both run beside it and go with it. A helper that stays would answer for the next run.
# The Python that has the desktop's own libraries (python3-gi belongs to the system's).
for python in ${DESK_PYTHON:-} /usr/bin/python3 /usr/bin/python3.12 /usr/bin/python3.10; do "$python" -c "import gi._gi" 2>/dev/null && break; done
"$python" "$ROOT/Sources/OpenDiveRemote/desktop.py" "$BENCH_PORT" > "$BENCH_OUT/desktop.log" 2>&1 & helper=$!
"$ROOT/.build/debug/opendive-eval" desk --prompt "$1" --port "$BENCH_PORT" --log "$BENCH_OUT" ${STEPS:+--steps "$STEPS"} --model "$MODEL" ${EFFORT:+--effort "$EFFORT"} ${PER_MINUTE:+--per-minute "$PER_MINUTE"} > "$BENCH_OUT/agent.log" 2>&1 & agent=$!
# A moment for the agent to write its log, which it does when it is stopped too.
trap 'kill -TERM $agent 2>/dev/null; for _ in $(seq 30); do kill -0 $agent 2>/dev/null || break; sleep 0.1; done; kill -9 $agent $helper 2>/dev/null' EXIT
trap 'exit 0' TERM
wait $agent
sleep 1; exit 3 # over without a save. SkyBench waits two seconds for one and then stops its clock
