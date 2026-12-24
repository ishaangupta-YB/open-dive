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
| A provider key (OpenAI, Anthropic or DeepSeek) | The Phase 1 gate. Everything before it can use recordings |
| A physical Mac, ideally on 27.3 | Phase 2 onboarding, Phase 3 voice |
| A new product name | Before the first public build |
| Apple Developer ID, $99 a year | Phase 5 |
| Approval for a Daytona Mac, about $32 a day | Phase 5 soak, if no physical Mac is free |

The gate numbers are targets we chose, not results.
