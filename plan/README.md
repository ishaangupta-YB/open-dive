# Build plan

21 tasks in 5 phases. `tasks.json` is the source of truth, [PROTOCOL.md](PROTOCOL.md) says how agents work, and [BOARD.md](BOARD.md) is where they talk.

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

**Measured on 2026-12-25, code 9334548, Claude Haiku 5.5:** 120 of 120 runs, all 40 tasks passed three times, median step 1.65 s, 0 of 12 risky actions unapproved. **Gate met.** Two earlier full runs on older code gave 118 and 119. This is a web page on a Linux desktop, not a Mac. Results: `eval/results/`, bake-off: ADR-0004.

**Open:** P1-B stays in review until its typing and watching suites pass in one clean macOS run (below). P1-A, C, D and E are done; what each could not prove is in its handoff.

### The last macOS run (9334548)

| | |
|---|---|
| Stops | 1,000 at random moments: 0 late events, p99 0.20 ms. Frozen app, 100 stops: 0 late, p99 0.21 ms |
| Wrong target | 0 of 220 |
| Perception | all green: 28 ms elements, 56 ms with picture, text and picture agree in 200 of 200, passwords hidden everywhere, 137 of 144 controls in 20 apps |
| Typing, 500 runs | 0 lost, doubled or silently wrong. 353 exact, 4 changed quotes reported as such, **143 refused with nothing typed**: "something else covers it" |
| Red | 4 typing and watching tests with that same cause, a web page and a drag that never got going in time, and the run hit its time limit during `losingSightOfThePersonPauses`, so packaging was skipped |

The refusals are the driver doing its job, but what covered the fields is not known. They began after the suite that opens 20 stock apps, so a window or system prompt left behind by one of them is the likely cause. In runs without that suite the same tests passed.

## Phase 2: It feels like Skydive
P2-A command bar · P2-B overlay · P2-C onboarding and settings · P2-D session and instant local commands

**Gate:** a new user finishes a first task within 3 minutes. The sorting, form-filling and spreadsheet tasks from the Skydive reviews pass 10 of 10.

## Phase 3: It listens
P3-A listening · P3-B conversation · P3-C speaking and cloud voice · P3-D bake-off

**Gate:** end of speech to first visible action ≤ 700 ms at the median, and 0 self-triggered actions.

## Phase 4: It runs locally, and faster
P4-A local models · P4-B grounding · P4-C latency · P4-D input methods

**Gate:** a 36 GB Mac completes ≥ 70% of the fixture tasks offline. Local overhead ≤ 150 ms per step.

## Phase 5: It ships
P5-A attacks · P5-B soak and faults · P5-C command line and MCP · P5-D release

**Gate:** 0 failures in ≥ 299 trials of each safety property, an 8-hour soak, a published real-Mac benchmark, and a signed and notarised build.

## Needed from you, and when

| What | Needed for |
|---|---|
| A Daytona Mac as below, for a day or two | The end of Phase 2 and every later phase |
| A physical Mac on 27.3 | Per-app access in Phase 2, voice in Phase 3. A virtual Mac has no real microphone, notch or Touch ID |
| Your own OpenAI, Anthropic, Google or DeepSeek key, or a Mac with Ollama | To test direct calls, which so far ran only through gateways (board #29) |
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
