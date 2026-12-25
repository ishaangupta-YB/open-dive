# Phase 1 handoff, for the lead of Phase 2

**Built:** a typed instruction is carried out on a desktop. `TaskRunner` looks, asks a model, checks the policy, checks the target again, acts and confirms. Two real drivers: `MacDesktop` and `DaytonaDesktop`. What each task did, proved and could not prove is in `P1-A.md` to `P1-E.md`; numbers are in `plan/README.md`.

**Not built:** anything a person could use. `Sources/OpenDiveApp` is one `main.swift` of 69 lines with a menu bar icon.

## Start like this
1. `scripts/identity.sh`, then `swift test` and `scripts/plan-check.py`.
2. Read `CLAUDE.md`, `plan/PROTOCOL.md`, this page, `docs/adr/`, then the open messages on `plan/BOARD.md`.
3. **Before giving out tasks, merge one contract**, as ADR-0009 did for Phase 1. All four tasks need the same thing and none owns it: one observable session (idle, listening, working, paused, review, error; the live label; the pending approval; start, stop, pause, steer) that the bar, the overlay and settings read, and P2-D fills. It belongs in a target that builds on Linux, with a scripted fake, so that three agents can build windows against it. `OpenDiveApp/main.swift` belongs to P2-A alone; give the others one place to register their windows.
4. Then `scripts/plan-check.py P2-A` and so on for each agent.

## What runs where
| | |
|---|---|
| Linux, free | Core, models, eval: `swift test`, also once with `ulimit -s 512`, since tasks have small stacks on the Mac |
| Daytona Linux desktops | `OPENDIVE_DAYTONA=1 swift test --filter DaytonaTests`; `opendive-eval solutions` for the loop without a model; the gate for about $0.16 |
| Daytona Mac | `scripts/mac.py`, everything with a window. Ask the user for one, with the table in `plan/README.md` |

Run the gate again after any change to the runner, the policy, the prompt or a driver.

## What will bite you
- **Do not believe the first explanation.** Twice today a fix looked right and the measurement said no: a shorter wait mixed two moments, and a password sliver came from somewhere else than it seemed. Show the fault on the old code first.
- Three questions from macOS, not two, before a new Mac works (board #31).
- `mac.py` copies the commit. A run that is killed during `mutate` leaves a planted fault behind until the next copy: do not believe anything measured in between. That cost me a false alarm.
- A test that acts at a random moment must wait until its change has happened, or a faster machine carries it into the next trial.
- A click on our own bar looks like the person taking over (board #23), and an agent must never be able to press the approval (S-18).
- Windows of ours must stay out of our own screenshots and hit tests, or the driver will refuse to click under them: `uncovered()` now says which window is in the way.

## Left from the architecture review
One shared target rule is done (ADR-0010). Three more, all in files P2-D owns, best done before it adds anything:
1. **Pull the gate out of the runner.** One module takes an action and the planned screen, and returns a cleared action or a refusal. Today the checks, the judge, the approval and the second look are one long function, where a reviewer once found that a payee could be swapped.
2. **One place that assembles a session**: driver, model, policy, approver, takeover and limits. The eval, the app, the command line and MCP would each wire it alone, and one could forget a piece. This is the contract of step 3.
3. **One module that says whether an action worked.** Four small pieces share that decision and have to agree on timing.
