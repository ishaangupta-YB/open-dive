# Handoff to Devin, 2026-12-28

The work moves from Claude sessions to Devin, which has a macOS machine of its own. This page is the start. It says what is true today; where another page says something else, this one is newer.

## In one minute
Open Dive is a Mac app that sees the screen, takes instructions by voice or text and does the work, with one gate for everything risky. The owner wants it to be as good as OpenAI's Skydive, free and open source.
- **Newest version the owner has: 0.3.3**, build 819, commit 7b891aa, `download/Open-Dive-0.3.3.dmg`, SHA-256 `e5a1838af18c9b863477174b4e92e6c1c2fb86bd229a194836e6eaa44768008d`. The owner has not tested it yet. Their list is `plan/LOOK-FIRST.md`.
- **Newest code:** branch `claude/beautiful-cray-9l26jd`. It holds everything of `claude/phase-3b`. `main` is at 0.2.2 (3039a62) and an ancestor of it, until the owner says that it may be moved.
- **In the code and in no version yet:** a number field that was given "02" and shows "2" counts as done (`Witness.swift`). Tested on Linux only.
- Tests: 756 pass on Linux. On the rented Mac 0.3.1 had 989 of 989, 0.3.2 984 of 991. **0.3.3 had no clean whole run**: `eval/results/build-0.3.3-2026-12-28.md`.

## The first day, in this order
1. `scripts/identity.sh`, then `scripts/plan-check.py`. Read `CLAUDE.md` and `plan/PROTOCOL.md`.
2. **On macOS: a whole test run** of the newest commit (below). It is the first on a Mac since the last changes, and the first ever for Safari with 0.3.3's way of waiting for pictures. A failure alone and repeated is worth more than a red whole run.
3. **SkyBench baseline** with the free model (`plan/SKYBENCH.md`, step 1). Nothing is repaired before it. Everything for it stands and is proven without a model.
4. **The 92 signs** (`eval/divemac/fresh/run.sh <opendive-eval> <folder>`). They decide whether the sheet of signs stays in the app.
5. The owner's answers to `plan/LOOK-FIRST.md`, as they come. What they found goes before everything here.

Steps 3 and 4 need no Mac. Both use Sybil and share its limits, so one after the other.

## Tests on a Mac
- What was said to need a Daytona Mac (`scripts/mac.py`) runs directly on yours. `mac.py` only copies the code there and starts `scripts/mac-tests.sh`. The Daytona Mac is stopped; do not start it.
- macOS gives permissions to the program that starts the tests. Open **Terminal** in the desktop, give it Accessibility and Screen & System Audio Recording (System Settings → Privacy & Security; Devin's documentation names the password of the machine's account), open Terminal again and start from there. **From a background shell they fail or, worse, prove nothing.** macOS also asks about the "private window picker" and may ask again hours later: look at the screen before you look for a bug.
- `./scripts/mac-tests.sh 'TypingTests|StopTests'` for some, `./scripts/mac-tests.sh .` for all: about 17 minutes on the rented Mac, and it gives up at 35. Nobody may touch the mouse meanwhile. Hide the widgets on the desktop, and use the ABC keyboard layout.
- Whole tasks in real apps with a model, the end read by code: `swift build --product OpenDiveMacGate`, then `printf %s "$SYBIL_KEY" | ./scripts/with-screen.sh .build/debug/OpenDiveMacGate task 1 sybil:deepseek-ai/DeepSeek-V4.1-Flash-1214`. `task:files`, `act` (100 single actions) and `solve` in place of the model are other ways. **No model has done the 40 tasks yet.** Only on a machine without anybody's private things: the screen goes to the model.
- Not to be had on any virtual Mac: a notch, fn, a real microphone, honest speed. Voice was tested through a loopback device (`ears` in `scripts/mac.py` shows how).

## Signing: read before you give a build to the owner
The owner's Mac ties the permissions to the certificate. 0.2.0 to 0.3.3 were signed with one that `scripts/make-identity.sh` made **on the rented Mac**, and it is only there. A build of yours has another one, so after that update the owner has to remove Open Dive with the minus in both lists of System Settings and add it again. **Say so when you send it.** So that it happens once and not every time: make one certificate and keep its keychain and password as a secret of the owner's (`~/Library/Keychains/open-dive-signing.keychain-db` and `~/Library/Application Support/open-dive-signing`), never in the repository, and put both back before each build. Not built and not tried yet.

A build to give out: raise `VERSION`, commit everything, full history (`git rev-parse --is-shallow-repository` says false), `./scripts/make-dmg.sh`, install it from the image and use it, a line in `RELEASES`, a page in `docs/notes/`. The next version is 0.3.4.

## Models that cost nothing
| | |
|---|---|
| **Sybil**, `SYBIL_KEY`, `sybil:deepseek-ai/DeepSeek-V4.1-Flash-1214` | Free until **2027-01-01 09:00 Pacific, after that never without the owner's yes.** 10 requests a minute, one at a time, 5 million input tokens in 24 hours while the account is new. It may keep what it gets: **made-up content only**, never the owner's screens, and it is no choice in the app |
| **OpenRouter**, `OPENROUTER_API_KEY`, only names that end in `:free` | 50 requests a day for the account, from 00:00 UTC, often busy |
| Vercel, Sandbase | Refuse with 402: their limits are reached and the owner does not want them raised |

Claude and GPT cost money: ask first. The owner sets the keys as secrets, with exactly these names.

## What is open
In the order I would take it. The briefs come from `scripts/plan-check.py <task>`.

| | State | Next |
|---|---|---|
| **SkyBench** | Adapter done, no real model yet | Baseline, then the rounds in `plan/SKYBENCH.md`. New with your Mac: **the app itself** can be measured, with Safari or Chrome, which is what the other Mac entries did. It needs a small adapter; `eval/mac/main.swift` shows how a task is given to the app's parts |
| **P3B-D** measuring stick | 45 screens, 100 actions, 40 whole tasks built | A model on the 100 and the 40 |
| **P3B-F** thinking | "Think harder" is built and off | Is more effort better (`effort=low`)? A short record of the task and the facts found; a check of every wish before "done"; the default model (ADR-0004) |
| **P3B-E** seeing | Sheet of signs, web hints, patience for pictures | The 92 signs; the window in front instead of the whole screen; a zoom |
| **P3B-A** the owner's Mac | List is ready | Their answers. The icon in the menu bar is the oldest open fault |
| **P3B-G** voice | Settings and engine done | The bake-off with their 48 recordings |
| **P3B-I** ChatGPT plan | Built, tried only with a pretended OpenAI | Their live test |
| **P3B-H, P3B-J** | Ready for review, accepted by me. `tasks.json` still says todo, because what they depend on is not entered as done | Cards in light mode are pale: macOS draws them itself, see `P3B-J.md` |
| P2-A, P2-C, P3-A, P3-B, P3-C | Wait for a real Mac, microphone and loudspeaker | Come with P3B-A |
| P3-D, P4, P5 | Not begun | After Phase 3B. P5-D needs the owner: the final name, an Apple Developer ID |

Built, off and not measured: `isSharp` (signs at full size), `parts.harder`, `parts.guide`, `effort=`. Turn one on only after a paired measurement.

**Known faults:** choosing from a page's menu in Chrome by its place is refused now and then · Calculator's "=" can lie behind the Dock on a small display · Settings says of Ollama "we had no way to try", which is no longer true · an app may come to the front early while somebody still speaks (0 of 200 ordinary sentences, 21 of 100 hard ones; the owner has been told and has not objected) · of three stop tests on a Mac with every core busy the slowest took 2.3 s.

## Decided by the owner
- Every commit under their name only. Strict.
- Free and open source; they mostly speak English. Logo A, Settings A, the colours in `plan/THEME.md`, a calm pointer, fn as the key to speak.
- Nothing said is sent before the sentence is over, unless a switch, off by default, allows it (ADR-0012).
- The setting "never ask" exists because they asked for it. The default stays "for what is important".
- **Never** a Claude.ai login, its tokens or a hidden Claude Code in the app. A ChatGPT plan only through OpenAI's own sign-in.
- No paid GitHub plan. The check on `main` is red because of billing and not because of the code.
- SkyBench: no pull request there without their yes.

## Branches and leftovers
| | |
|---|---|
| `claude/beautiful-cray-9l26jd` | Everything. Go on from here |
| `claude/phase-3b`, `claude/finder-sorting`, `claude/practical-davinci-2w9vg1` | Fully contained in it |
| `claude/great-shannon-op3dlq` | One commit more: the very first test image. Not needed |
| `claude/sleepy-dirac-9gjum6`, `claude/tender-wozniak-40na26` | Phase 1 before its history was written anew. Not needed |

Nothing was deleted; that is the owner's to say. Also: `cache/*.json` is data of a web page that came in with 472149d, used by nothing. `download/` holds test images; take them out before the repository becomes public. No scheduled task and no session goes on.
