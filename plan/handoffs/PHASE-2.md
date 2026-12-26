# Phase 2 handoff, for the lead of Phase 3

**Built:** an app a person can use by typing. ⌃Space opens a bar over any app, the agent shows its own cursor and marks, asks before risky steps, stops on Escape twice, and is set up in one window. One `Session` (ADR-0011) stands behind every window.

**The gate of Phase 2 is not met yet.** Code and Linux measurements are complete; the Mac stopped before the last runs. Do these first.

## First, on a Mac (about an hour)
1. `scripts/mac.py <id> setup` if it is a new one, then `scripts/mac.py <id> build`: 6573439 (a crash when a task is stopped as it begins) has not even been compiled on a Mac. Then `scripts/mac.py <id> run .` for every Mac test. Look above all at `ApprovalTests`, `BarTests` and `WordsTests`: b2640cc changed the approval window and has not run there. `plan/handoffs/P2-A-review.md` says what was red last.
2. `scripts/mac.py <id> gate sort,form,pivot 10`. About 20 minutes and $0.35. It goes round by round, so a run that is cut short still says something. Not 10 of 10: read what the agent did in the log before changing anything.
3. `scripts/mac.py <id> firstrun 600`, with a person at the screen who has never seen the app and a Mac that never gave it permissions. With `press` it clicks by itself and leaves out what macOS asks.
4. A person with a real trackpad: the five steps in `P2-A.md` under "Not proven". No program can show that a real click on Allow is taken.
5. Record it in `plan/README.md`, then set P2-A and P2-C, which wait in `review`, to `done`.

## What the last day taught
- **The assembled app found what no test had.** It crashed in its first task: perception left out invisible texts, and the elements after them had an index beyond the end. The policy finds parents by that same index. `leavingOut` renumbers now, and every driver has to pass `isNumberedByPlace`.
- **One view of an app is not the app.** Sorting passed 3 of 3 in icon view and failed every time in list view, because Finder calls the triangle of a folder a group while something is dragged over it. `ListDragTests` holds it.
- A copy of the app that runs outside `with-screen.sh` blocks the next one ("already running") and stands in front of everybody's tests.
- On a first launch macOS may not bring the app to the front, so setup orders its window in front itself.

## Open
| | |
|---|---|
| A field's value is not part of the driver's last look | In a list the name of a file is the value of a field without a label. The runner compares it a moment before, the driver then only the rest of the row and the place |
| CPU while a mark follows something | 2.9%. At rest 0.5%, below the 1% that was asked for |
| "Show me" (F-23) with a real model | not shown |
| Unread by anybody else | The fixes the reviewers made themselves |
| Direct calls to OpenAI, Anthropic, Google, DeepSeek, Ollama | not tried (#29). Everything ran through OpenRouter, Vercel and Sandbase |
| macOS 15, 27.0, 27.3, Intel, Touch ID, a notch, two displays | not seen |
| A program with an active event tap can approve a question (S-18) | It can blank the sender of its own click. Such a program already needs Accessibility. Decide: accept it, or take only Touch ID or the password for payments while one is running. `P2-A-review.md` has four smaller decisions as well |
| Something hidden in the middle of a task | A private window or a site behind in an earlier picture can be sent again until the task ends (`P2-C-review.md`) |
| Signing | ad hoc, so macOS forgets the permissions with every new build. Phase 5 |
| Signing in with a ChatGPT plan | not built. ADR-0004 allows it only through OpenAI's official way; Claude logins never |

## For Phase 3
- The bar is ready for voice: ⌘D and the microphone send `.use(.voice)`, and as soon as `phase` is `.listening` it shows it (#43).
- The old consent does not cover sound. Add a step to `SetupStep`, extend the text and ask again.
- `Sources/OpenDiveVoice/` does not exist. Everything without an Apple framework goes in a target that builds on Linux, so agree on one contract first (audio in, partial and final text, speech out, interruption), with a scripted fake, and merge it before giving out P3-A to P3-D.
- Speed, echo and the 700 ms gate need a physical Mac with a microphone and speakers. The rented one has neither.
