# P2-D handoff

**Built**
- `Sources/OpenDiveCore/Runner/`: `Gate` (a planned action becomes a cleared one, or a reason why not), `Witness` (did it work, settling, rest), `Work` (whatever may hang), `Deadline`, `Ledger` (the end against what was seen). `TaskRunner` is what is left: turns, history, limits, hand-over.
- `Sources/OpenDiveSession/`: `LiveSession` from one list, `SessionParts`. `InstantCommand` is the grammar, `InstantModel` plays the model for one turn, so its steps pass the same gate. `Memory`, `ActionLog` (`ActionHistory` for settings), `Redaction`, `PrivateFolder`, `SessionLock`.

**Proven** on Linux with fakes (`scripts/test.sh`: Core 222, Session 61, Models 73, Eval 55)

| Acceptance or requirement | Test | Result |
|---|---|---|
| Local grammar, no model call, p50 <= 50 ms | `InstantTests` | 2.2 to 4.2 ms from submit to the driver, 400 elements, debug build; 19 sentences taken, 26 left to the model |
| Context survives reconnect and relaunch (F-37) | `MemoryTests` | also a changed provider, and a task cut off by a crash; `forget` removes the file |
| Log has no pictures and is redacted (S-31, F-38) | `LogTests` | files compared before and after: `memory.json`, `session.lock`, one log file, all 0600 in 0700 |
| Stronger model after two failed checks (F-48) | `LimitTests` in both targets | once, with the history; its price counts; no consent, key, known price or money: it stays with the first and says so |
| Second session refused, limits end a run (S-16) | `SessionLimitTests` | also against another process that was killed; steps, minutes, dollars per task and session, unknown price |
| Nothing is looked at or sent without consent or key (S-29) | `LiveSessionTests` | 0 looks; `sendingTo` read from inside a request |
| Only the model's host is contacted (S-32) | `NetworkTests` | sources, and every socket of the process during a session with the real client |
| Steer, takeover, resume, queue (F-09, F-11, F-47, F-12) | `SteeringTests`, `RandomTests` | 40,000 random runs in 58 s (4,000 in each normal run): no step while paused or in review, none after a stop, queue in order, never stuck |
| Nothing posted after a stop | `STOP_RUNS=5000` | clean |
| The tests bite | 30 planted faults | 23 caught at first. For six there are new tests now; one was caught by a suite I had not run |

Breaking the code on purpose found a real fault: a stopped runner let go of the mouse a second time, which could have cut into the next task.

**Not proven**
- **The gate on the final runner.** It passed 120 of 120 on A1 and A2 only (0885421). Since then: summary check, focus through our own steps, time limit in a turn, hand-over, notes. Please repeat it.
- Whether the summary check helps a real model, and how often it costs a turn. No model was called here.
- On the Mac: redrawn focus after Return may arrive later than its first visible effect; then the next key of the batch is refused, which is safe but costs a turn. The instant commands' time there, since a look takes longer.
- `stopIsImmediateEvenWhenTheAppOrModelHangs` failed twice here (over its 100 ms) while other agents were building, and passed 16 of 16 in a row otherwise. Same test as board #22. I did not loosen it.
- #26 (ids that never repeat) is the lead's and was not touched.

**Decisions worth knowing**
- **Earlier tasks are a note, never the person's words.** The policy asks less about what it finds in `TaskContext.userText`. If old words counted there, one "write to ann@..." would clear the way to that address for good. So "the same for her" may ask once more. Reason in full: `Memory.note`.
- The summary check has no judge. It compares "did it say something was not done?" with the last step, once per task. It misses wrong details, half-true summaries, and languages not in its list.
- Redaction knows shapes: keys, cards, what follows "password", addresses, long numbers, quoted text, all but the host of a link. Typed text is never written, only its length. Other words of an instruction stay readable, names too.
- After a stop or a failure the queue waits; `.resume` starts it.
- A question nobody answers for 15 minutes is a no. Neither questions nor pauses use up the task's minutes.
- "Show me" refuses scrolling and hovering too. Only waiting is left.
- A changed exclusion reaches the driver before the next request, so one look taken just before may still show the app.
- Debug recordings hold everything the model saw, not redacted.

**Next agent**
- All of ours on one Mac (app, command line, MCP) must use the same `folder`: the lock is in it.
- Do not add a second way to act. A new local command is a case in `InstantCommand` and a turn in `InstantModel`.
- `align` in `LiveSession` is the only place that pauses or resumes the runner. State is changed only through `change`, all at once.
- Voice (P3) sends the same commands. "Stop", "pause" and "go on" are already understood; a spoken yes is `.answer(id, .approved(.voice))`.
