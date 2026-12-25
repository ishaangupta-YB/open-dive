# P2-D review

Reviewed bb29be3 on Linux with fakes only. No Mac, no real model. **Repeat the 120-run gate: `TaskRunner.swift` and `Proof.swift` changed.**

**Defects found and fixed.** Each had a failing test first (`ReviewTests` in Core and Session)

| Severity | Defect | Commit |
|---|---|---|
| High | A pause that came right after "go on" was slept through: the runner took a turn while paused | 6b2a95f |
| High | Return in a sheet brought a second sheet. Sheets seldom have a name, so it counted as known, and the next keys of the batch went into it unseen | 9b8e13e |
| High | After going on by itself, and at the start of a queued task, the session ignored the person's hand for a second | 8f9e9d6 |
| Medium | Passwords stayed readable in log and memory: "my password is: x", "the password for the router is x", "Passwort lautet x", twelve more languages, tokens in three parts | 63e557d |
| High | Redacting a pasted document blocked the session, and with it a stop: 4.9 s for 20,000 Chinese characters, 88 s for 100,000 letters without a space. It ran again at every step | 63e557d |
| Medium | "Forget" during a stop: the ending task wrote the memory again | bd6aab4 |
| Medium | A correction said just as the task ended was lost, 64 times in 3,000. Now 0 in 1,000 | c12e35e |
| Medium | A refused second session closed its lock file twice, and the second time could hit another thread's file or connection (700 times in 20,000) | b92bfb3 |
| Medium | Three long corrections made the memory note empty, so the next task knew nothing | d254514 |
| Medium | The log said "after you agreed" for a step nobody was asked about, after an earlier question had been taken back | fad2d1c |
| Low | A pause with automatic resume went on looking after consent was taken back | 4c388f6 |
| Low | `forget` left a half-written `memory.json.new` | b50433f |

**Faults planted: 16.** The handoff does not list its 30, so some may be the same. 6 were caught at first, and 1 once a typo of mine was out of it. 9 were missed: 7 of these have tests now, proven to catch them. 2 are still not caught: an answer accepted while a pause is on its way, and "do it" allowed an instant before the old plan is cancelled. In both the turn is cancelled a moment later, so only timing could show them.

**Acceptance and requirements**

| Item | Verdict | Seen here |
|---|---|---|
| Instant commands, p50 <= 50 ms | met with fakes; not shown on a Mac | 2.0 to 4.0 ms |
| Context survives reconnect and relaunch (F-37) | met | `MemoryTests` |
| Log without pictures, redacted (S-31, F-38) | met after the fixes; shapes only | `LogTests`, `ReviewTests` |
| Stronger model after two failed checks (F-48) | met with fakes; not shown with a real model | `LimitTests`, `SessionLimitTests` |
| Second session refused, limits end a run (S-16) | met | `SessionLimitTests` |
| Correct, resume, queue (F-09, F-11, F-47) | met for text; voice is Phase 3 | 40,000 random runs clean in 56 s |
| No telemetry (S-32) | met | `NetworkTests` |
| Nothing posted after a stop | met with fakes | `STOP_RUNS=5000` clean |

`scripts/test.sh`: Core 229, Session 76, Models 73, Eval 55, all pass.

**Left for the lead to decide**
1. Medium, privacy: an app excluded in the middle of a task stays in the history. Its last screen goes out with the next request, and older ones are sent again. The handoff mentions one look only. To fix it the runner has to drop those screens.
2. Medium, safety: the memory note carries names from the screen and the model's own summary into later tasks as a note, and notes are trusted. `Ledger` avoids exactly this. The policy still asks, so it can mislead the model but not approve anything.
3. Low: a driver that hangs in `observe` while nothing runs freezes the marks. They neither expire nor follow until it answers. "Erase" still works.
4. Low: two corrections sent at once by two callers ("show me" and "do it") may end in the older rule. The app sends them one after the other; MCP and voice must too.
5. Low: "go to settings" or "go to messages" said about a web page opens the Mac app of that name, if there is one.
6. Low: a task that ends with a problem for the person (bad key, lost permission) has no "Finished" line in the log.
7. Limits of redaction: the words of a passphrase after the first, and a password without the word before it, stay readable.
