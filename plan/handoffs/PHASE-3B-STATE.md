# Phase 3B: what is done and what is open, 2026-12-28

> Newer: [DEVIN.md](DEVIN.md). This page stays as the log of the phase. The rented Mac is stopped.

**The rented Mac ends on 28 December at about 13:00 UTC. What needs one waits for the next one, or for the owner's.**

| Part | Where it stands | Open |
|---|---|---|
| A look first | `plan/LOOK-FIRST.md`, for the owner, 0.3.1 and later (Chrome check: 0.3.3) | Their answers: the icon in the menu bar, their engine and voice, their 48 sentences, "Looks with a picture" in Chrome and Safari |
| B answers, C cannot | done, reviewed | |
| D measuring stick | 45 screens and 355 items with a baseline; 100 live actions; 40 whole tasks whose end is read by code (`tasks.py`, checked on the Mac by solving them by code) | **No model has worked on the 40 tasks, and only a few of the 100 actions.** Needs a Mac and a model that answers |
| E seeing | sheet of signs, web hints, tidy Dock, scrolled-out entries, menus, sliders and dates in pages, patience for pictures | The 92 fresh signs (`eval/divemac/fresh`); if they do not confirm the sheet, it goes out. Signs at full size (`isSharp`) are built, off and not measured. Window crop, zoom, order of the list: not begun |
| F thinking | history without foreign thoughts, "it only lit up", "think harder" as a switch (off) | Whether more effort helps, measured alone; the default model (ADR-0004); a check at the end of a task |
| G voice | settings, engine, best voice | Bake-off with the owner's recordings; names of contacts and files |
| H while they speak | ready for review; drafts are not built, because they cannot pay | |
| I ChatGPT sign-in | built after the documentation | A live test, which is the owner's to do |
| J look | accepted by the watching session but for the cards in light mode | Cards of our own instead of the form's, about #EFEDF1; needs a Mac to look at |

**Switches that are off because nobody has measured them:** `isSharp`, `parts.harder`, `parts.guide`, `effort=`.

**Known faults:** a menu of a page in Chrome chosen by its place is refused now and then; Calculator's "=" can lie behind the Dock on a small display; Settings says of Ollama "we had no way to try", which is no longer true (one question was answered right).

**Left on the Mac:** `~/od` with the source folders, the images in `~/od/kept/` and 0.3.3 in `~/Applications`. Stopped and removed: our programs, the two models of ours in Ollama, the test profiles of Chrome. The app's settings are the ones from before the real-model tests. Not touched: `qwen3-1.7b-cpu`, Ollama itself, `~/Applications/Google Chrome.app`, everything that was there before us. Brew's Chrome, Firefox, VS Code, Obsidian and VLC are still installed.

## Before that: 28 December, 06:55 UTC

- 0.3.2 went out later that morning. Build 808 (be25cad), SHA-256 a68123a14438e005782699e1ce91aaa417e936eeb69d595734d8bbed857b0622, `~/od/kept/Open-Dive-0.3.2.dmg` on the Mac. Build 804 is not to be used.
  - First whole run: 991 tests, 7 failed. Alone afterwards: passed `theDriverConforms`, `safarisAddressField…`, `whatNotificationCentre…` (3 of 3; it needs the widgets that had been hidden), `passwordsInBrowsers…` (5 of 5; in the whole run Chrome did not answer in time, the picture was withheld as it must be). As bad on 0.3.0 on this slow Mac: `readingIsFast`, `textAndPictureShowTheSameMoment`. Open: Safari does not open the page of `aMenuOfAPage…(Safari, place)`, a matter of the test.
  - A second whole run is under way: `~/od/suite32.log`, last line `suite32: over`.
  - If it is good: into `download/`, a commit of its own marked "not for main", results file, message to the watching session.
- **Pictures in Chrome are often withheld on that Mac** (1 look of 13 to 53 gave one), on 0.3.0 as well. Nobody has measured that on a real Mac. Worth a look: it costs the model its eyes.
- **Then:** copy off, put the Mac back (settings from `~/od/kept/prefs-copy.plist`, stop Ollama's models), say "finished".
- **Cards in light mode:** see `P3B-J.md`.

## A few hours earlier

**The Mac ends about 13:00 UTC on 28 December (the owner said no to longer).** Everything below the next heading but one is older.

- **0.3.1** is in `download/`: build 781 (4c4148a), SHA-256 e58e3f8c2b3a78276b25edf9bcecd4a8cb046570194584b046ea5b5b8d30c19e, 989 of 989 tests; what is missing stands in `eval/results/build-0.3.1-2026-12-28.md`. Builds 758, 766 and 772 are not to be used.
- **Blind with a window of ours in front**, repaired in 772. Trial with the installed apps and `eval/mac/standin.py` on port 1234: 0.2.2 6 of 6 tasks began blind, 0.3.0 5 of 6, build 766 17 of 18, build 772 0 of 16 (Home, Settings, History). With a private app behind ours it stays private, 4 of 4, as it should. By voice and with setup's last page: not tried. Test: `aWindowOfOursIsNeverTheOnlyThingSeen`.
- **Models on this Mac** were cut off after 45 s; five minutes now.
- **To be done on the Mac still:** (voice recordings and the long form are done) tasks and actions with a free model if one answers. Then copy off what is worth keeping and stop our Ollama, Safari and helpers.
- **SkyBench:** adding its repository to the session was refused. Not used.
- **Without the Mac, from 20:45 UTC (Sybil):** the 92 fresh signs (`eval/divemac/fresh/README.md` has the commands) once with and once without the sheet, which is frozen; if they do not confirm it, it goes out. 8 repaired items. `effort=low`.

## Older: 2026-12-27, 19:25 UTC

Written before the container is restarted. Read this first, then `PHASE-3B.md` here and in `plan/`.

## Running on the Mac now, without the container
`mac-max` (`sbx_769wFiUKzzxsiTWM7M7y7g-eu-west-dub-1`), until about 2026-12-28 13:00 UTC. `~/od/chain.sh` waits for the build of **0.3.0 from 04c0e2d**, copies the image to `~/od/kept/`, then runs the whole suite on that commit (about 17 minutes).
- Look: `~/od/chain.log` (last line `chain: exit …`), the details in `~/od/claude-phase-3b/test.log`. `scripts/check-test-log.sh` on that log says whether a process died.
- **Do not copy sources to the Mac (`mac.py build`, `run`, …) before it is over.**

## Before the build is given out
1. All of it passes on 04c0e2d. Blocking, however rare: `nothingIsCapturedOrSentBeforeTheYes`, `theDriverConforms`, every stop test. Not explained so far, each failed once in a whole run and passed alone: `passwordsInBrowsersStayHidden`, `everyCharacterArrivesExactlyOnce`. `aSubmenuOpens` and `commandDAsksOnceAndThenListens` failed on the Dvorak layout and pass 3 of 3 on ABC. Report totals and names: passed, failed, skipped.
2. One real model answers a question and does a click task and a stuck task with it (Sybil, below).
3. Pictures of the installed app while an answer arrives. Not done: the first tries were too slow.
Then: `git add` the image under `download/`, a commit of its own marked "not for main" with version, build, commit and SHA-256. Builds 675, 677 and 680 are not to be used. `RELEASES` gets its line when it is given to the user, with `plan/LOOK-FIRST.md`.

### The five failures on a3a22df, from its log (which lay only in the container)
| Test | What was seen | Open |
|---|---|---|
| `passwordsInBrowsersStayHidden` | **No leak.** Safari's part passed (8 looks, 8 pictures, nothing uncovered). Then "never happened: the page in chrome" after 40 s: the test did not find its page. Alone it passed once, in 46 s | Why Chrome is so slow. We installed a second Chrome in `/Applications` that day beside the one in `~/Applications`, with the same bundle ID: look there first. **Repeat 20 times alone and 5 times in its suite before the build goes out** |
| `nothingIsCapturedOrSentBeforeTheYes` | Lines of ScreenCaptureKit (a list of windows, no picture), 0 looks, 0 requests. Alone 3 of 3: 0 before the yes, 82 after | **Who asked is not known.** A guess: the log store returns lines from before the date it is asked for, and the test never compared them. The test now does, prints the time of each line, and what is left over from earlier tests. 04c0e2d still has the version that only waits, so **a pass there proves less**. Run the new one in the whole app suite. If the app's own stream outlives its task, that is a fault of the app |
| `everyCharacterArrivesExactlyOnce` | No wrong character. In the web page the driver stopped: "the focus moved". Then the scene logged no value. The native fields had no fault before that | What took the focus. Not the layout |
| `aSubmenuOpens` | "no element labelled Find" | 3 of 3 on ABC. Try it on 3039a62 if it comes back |
| `commandDAsksOnceAndThenListens` | Dvorak | Explained. Tests with keys should set ABC and put the old layout back: not done |

## Decided by the owner on 2026-12-27 (through the watching session)
- **Logo A and Settings A** (`docs/design/phase-3b/`, drawn by `pictures.js`). For P3B-J.
- **Sybil**, a free model source: `https://api.hub.sybil.com/v1/chat/completions`, `SYBIL_KEY`, model `deepseek-ai/DeepSeek-V4.1-Flash-1214`. Free until 2027-01-01 09:00 Pacific; after that never without the owner's yes. While free it may store prompts and answers: **made-up content only**, never the owner's screens, no default in the app, and Settings has to say so if it is offered. Keep to `Retry-After`, one request at a time. It is not in the code as a provider yet. Others there that may see pictures: Nemotron 3.5 Super VL 120B, GLM-4.6V-Flash, Qwen3-VL-32B, Gemma 4 31B. Try pictures and tools with one request each first.
- Sandbase answers 402 (limit of the key), also for the `:free` name. OpenRouter `:free`: 50 a day from 00:00 UTC, first for 0.3.0.
- Open: whether answers in the history stay blanked. Until then they do.

## Done, on this branch
P3B-B and P3B-C: in review. P3B-G: voice choice, Apple's hasty option, engine in Settings, the last word after the key. P3B-H: repair words, 300 ms, log of times. Linux: 707 tests.

## Next
1. The three points above. 2. **P3B-D while the Mac is up:** `scripts/mac.py <id> record` (written, never run; 49 scenes, content made up by `eval/divemac/content.py`). Look at every picture before one is committed: it is somebody's Mac. Then targets, questions, a scorer, a baseline. 3. P3B-E, F, the rest of G and H, I, J.

## A new container needs
- `git fetch --unshallow`, or build numbers are too low (`mac.py` refuses a shallow clone). `scripts/identity.sh`.
- Swift 6.4.4: `https://download.swift.org/swift-6.4.4-release/ubuntu2404/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE-ubuntu24.04.tar.gz` to `/opt/swift`, link `/opt/swift/usr/bin/swift` to `/usr/local/bin/swift`. `pip install daytona --break-system-packages`.
- For Mac runs a second clone, because `mac.py` wants everything committed.

## On the Mac
- `~/od/kept/`: 0.2.2 as it was installed, its settings and its support folder. Settings are restored; **0.3.0 build 677 is still installed in `~/Applications`**. `/Applications` refuses the remote user; not worked around.
- Installed by us with brew: Chrome, Firefox, VS Code, Obsidian, VLC. Ollama has `qwen3-vl:4b-instruct`: 77 s for one picture.
- `~/od/wav`, `~/od/vb`: recordings of the voice test.
- Tests need the permissions of `OpenDiveTests.app`. Started from the remote shell they fail or, worse, prove nothing.
- `scripts/mac/`: a scripted model for the installed app, `ask.py`, install, keyboard layout. Press ⌃Space only through `ask.py`, and check the layout afterwards.

## 2026-12-27, 19:55 UTC
- **P3B-J is under way** (Logo A, Settings A) and stands as `todo` in the plan only because P2-C, on which it depends, is not entered as done. Its code is on the branch and not compiled on a Mac yet.
- **0.3.0 is built from a commit before it** (bd81696 or what the repeats on the Mac still change), not from the tip of the branch.
- Whole Mac run of 04c0e2d (build 684): 930 tests, 926 passed, 4 failed: `theSinglePictureIsAsExactAsTheStream` (board #97), `menusAndDialogsAreOpenedOnce` (a second window of our test app lay over the first), `aLongPageSaysWhereItGoesOn` in Safari (the page did not scroll: a scroll sent right after loading goes nowhere, 3 of 9 runs; the list was right all the time), `nothingIsCapturedOrSentBeforeTheYes` (in the old version, which took lines of the log from before its start; the new one compares their dates).
- **macOS asks again by itself.** At 11:59 (the Mac's time) the box "OpenDiveTests is requesting to bypass the system private window picker" came up in the middle of a run, hours after it had been answered. Two runs of the password test read the box instead of the page and failed. Whoever sees such a failure: `scripts/mac.py <id> screen shot.png` first.
