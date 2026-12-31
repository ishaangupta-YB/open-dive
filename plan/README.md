# Build plan

31 tasks in 6 phases. `tasks.json` is the source of truth, [PROTOCOL.md](PROTOCOL.md) says how agents work, and [BOARD.md](BOARD.md) is where they talk.

`scripts/plan-check.py` runs in CI and fails if any of the 55 features or 44 security requirements has no owner, if two parallel tasks share files, or if a task finishes without a handoff or with unanswered messages.

## Phase 0: Foundation, done
Research, decisions, the shared contracts, a working agent loop, a macOS driver tested on real macOS, an app shell and CI.

## Phase 1: It works from text
Five agents in parallel, no dependencies between them.

| Task | |
|---|---|
| P1-A | See: fast capture, accessibility, exclusions, all displays |
| P1-B | Act: input, both permission modes, effect checks, takeover |
| P1-C | Think: all model adapters, keys, cost |
| P1-D | Refuse: the full safety policy |
| P1-E | Measure: fixture app, Daytona driver, statistics |

**Gate:** with one cloud model, 40 fixture tasks × 3 runs, ≥ 90% success, ≥ 80% on all three runs, median ≤ 2 s per step, 0 unapproved risky actions. The model bake-off then settles the default.

**Measured on 2026-12-25, code 7b92536, Claude Haiku 5.5:** 120 of 120 runs, all 40 tasks passed three times, median step 1.78 s, 0 of 12 risky actions unapproved. **Gate met.** An earlier version gave 120 as well, older ones 118 and 119. This is a web page on a Linux desktop, not a Mac. Results: `eval/results/`, bake-off: ADR-0004.

**All five tasks are done.** What each could not prove is in its handoff; `plan/handoffs/PHASE-1.md` is for whoever goes on.

### On a real Mac desktop (Daytona, macOS 26.6.2, code d238b49)

| | |
|---|---|
| Stops | 1,000 at random moments: 0 late events. Frozen app, 100 stops: 0 late. p99 29 ms, 0.2 ms unless something is being dragged |
| Wrong target | 0 of 220, and 0 of 100 on a web page |
| Typing, 500 runs | 0 lost, doubled, refused or silently wrong. 5 changed quotes, all reported |
| Planted faults | 11 of 11 noticed, 7 of them again in this run |
| Everything together | 364 of 364 tests, among them passwords in native fields, Safari and Chrome, and displays at 1x and 2x. In a run of their own 122 of 123 controls in 20 stock apps |

**Not shown by any of this:** how models do on a physical Mac, macOS 27.3, or direct API-key calls to OpenAI, Anthropic, Google and DeepSeek.

## Phase 2: It feels like Skydive
P2-A command bar · P2-B overlay · P2-C onboarding and settings · P2-D session and instant local commands

**Gate:** a new user finishes a first task within 3 minutes. The sorting, form-filling and spreadsheet tasks from the Skydive reviews pass 10 of 10.

**Built and measured, but this gate is not met.** On 2026-12-26 the three tasks ran seven times each on the Mac (Claude Haiku 5.5 through OpenRouter): form 7 of 7, pivot 6 of 7, sorting 5 of 7. In one sorting run it dropped a file on Documents in Finder's sidebar instead of the folder of that name in the list, after a question, and said at the end that the file was missing. In the other it dragged the folder Images along into Tables and **reported success**: the check of the summary did not notice. Rows in Finder's list have no names in the outline ("a control"), which is where to begin. Three of the seven rounds ran after the runner was changed so that the pointer arrives before the last check.

| Gate | Measured (macOS 26.6.2, Daytona, Claude Haiku 5.5) | |
|---|---|---|
| First task within 3 minutes | 27.3 s from opening the real app to "That was your first task", with a real model. Pressed by a program, with the key and both permissions given before. The switches in System Settings and their password are not in it, and no newcomer has tried | open |
| Sorting files in Finder, 10 of 10 | 2 of 2 after the last fix. 0 of 2 before it, in list view | open |
| Filling in a form in Safari, 10 of 10 | 4 of 4, two of them after the last fix | open |
| Pivot table and chart, 10 of 10 | 2 of 2, one of them after the last fix. In LibreOffice: Numbers is not on that Mac | open |

**The 120-run gate on Linux desktops, on the final code** (fe3399a): 120 of 120, 0 risky actions without approval, median step 1.98 s, $0.19. Before it 120, 117 and 119 of 120: `eval/results/phase2-*`.

## Phase 3: It listens
**Begun.** From recorded speech to an instruction it works on the Mac itself (`plan/handoffs/P3-A.md`). No microphone has been tried.

P3-A listening · P3-B conversation · P3-C speaking and cloud voice · P3-D bake-off

**Gate:** end of speech to first visible action ≤ 700 ms at the median, and 0 self-triggered actions.

## Phase 3B: It sees, proves, then hurries
**Half done on 2026-12-28; versions 0.3.0 to 0.3.3 came out of it.** [handoffs/DEVIN.md](handoffs/DEVIN.md) says what is open and in which order, [PHASE-3B.md](PHASE-3B.md) is the plan, [SKYBENCH.md](SKYBENCH.md) the benchmark.

P3B-A look at the user's Mac · P3B-B answers · P3B-C honest steps · P3B-D real Mac suite · P3B-E seeing · P3B-F thinking · P3B-G hearing and speaking · P3B-H working while you speak · P3B-I ChatGPT plan · P3B-J look

**Gate:** in PHASE-3B.md. Time to a correct, finished task is what counts. The P3-D real-Mac bake-off is still due as part of P3B-G, and P5-C may be taken up after P3B-I.

## Phase 4: It runs locally, and faster
P4-A local models · P4-B grounding · P4-C latency · P4-D input methods

Ollama accepted the request format on the virtual Mac, but the model crashed on virtual graphics and timed out on CPU (board #93). Local tasks still need testing on a physical Mac.

**Gate:** a 36 GB Mac completes ≥ 70% of the fixture tasks offline. Local overhead ≤ 150 ms per step.

## Phase 5: It ships
P5-A attacks · P5-B soak and faults · P5-C command line and MCP · P5-D release

**Gate:** 0 failures in ≥ 299 trials of each safety property, an 8-hour soak, a published real-Mac benchmark, and a signed and notarised build.

## Needed from you, and when

| What | Needed for |
|---|---|
| A Daytona Mac as below, for a day or two | The end of Phase 2 and every later phase |
| A physical Mac on 27.3 | Per-app access in Phase 2, voice in Phase 3. A virtual Mac has no real microphone, notch or Touch ID |
| Your own OpenAI, Anthropic, Google or DeepSeek key, or a Mac with Ollama | To test direct API-key calls and tasks with a local model (board #29 and #93) |
| A new product name | Before the first public build |
| Apple Developer ID, $99 a year | Phase 5 |

### The Daytona Mac to ask for

| Setting | Value |
|---|---|
| Type, image | macOS, `base-macos` (macOS 26.6 with Xcode 26.6). Once there is one with macOS 27.3, that as well |
| Size | M4 or better, 10 cores, 24 GiB memory, 100 GiB disk or more |
| Persistent | yes |
| When the time runs out | stop, not delete |
| Lifetime | the maximum, 24 hours; the reservation for as long as the phase needs |
| Network | open |
| Label | `project=open-dive` |

Then give the agent its sandbox id. `scripts/mac.py <id> setup` does the rest; keep the Mac between phases and the permissions stay granted.

The gate numbers are targets we chose, not results.
