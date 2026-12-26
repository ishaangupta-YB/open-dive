# P2-A review

Reviewed bc02e2d on macOS 26.6.2, 1280x800 at 1x. The Mac was stopped before the end. **Nothing ran there after the merge (b2640cc), nor the fix 6573439.** The hashes in "Seen" are my own runs, on commits that are not in the branch. No real model was used.

**Defects found and fixed**

| Severity | Defect | Commit | Seen on the Mac |
|---|---|---|---|
| High | A press on "Allow Once" that was let go after the question had changed approved the new question | b2640cc | red at 22e983c, green at 34bb76d |
| High | ⌃Space gives the keyboard to an open question. Whoever thought it was the bar, wrote a text and pressed ⌘↩ ("afterwards" there) had said yes | b2640cc | red at 22e983c, green at 34bb76d |
| High | A task stopped in the moment it begins could end the whole app: the monitor adds a source that was never made | 6573439 | signal 11 at cdcd79c in the run with `stoppingAtOnce…`. The log names no line; the cause is read in the code. **Fix neither compiled nor run on a Mac** |
| Medium | A program could slide the question under the pointer (`AXPosition`). Now a move starts the 0.6 s again | b2640cc | green at a6df047 |
| Medium | A label could close its own quotation and go on in our words; a line break in typed text, the button, held modifiers and the field were not shown | b2640cc | red at 22e983c, green at 3df3185 |
| Medium | "⌘↩ allows it" stood there while keys still went to the app in front, where ⌘↩ may send | b2640cc | **not shown.** The check in `noProgramCanAnswer` also passed without the fix, because a refused click had changed the line before it looked |
| Medium | Text being written was lost when the task's state changed | b2640cc | red at 22e983c, green at 3df3185 |
| Low | Touch ID for "Always Allow" said only "allow this step" | b2640cc | green at 3df3185 |

**The last red tests, at cdcd79c**

| Test | What it was | Now |
|---|---|---|
| `whatWasMeantForSomethingElse…` | the test: settings never came to the front, so no window had the keyboard | green at 34bb76d |
| `ourWindowsAreKnown…` | the test: another app covered the settings window | green at 34bb76d |
| `hardwareCanAnswer` | **not explained.** "Always Allow" was recorded as clicked before the test sent its second click | nothing was changed for it. 8 of 8 at a6df047, and no such answer in 56 more questions at 50c7c09. Watch for it |
| `stoppingAtOnce…` | the crash above. The summary did not list it, I found it in the log afterwards | not run since |

**Can a real person's click on Allow be refused?** Possibly. No real mouse has ever been tried: the rule (source process 0, hardware state) is from documentation.
- A program that swallows clicks and sends its own puts its number on them, and they are refused (seen with an event tap). Some mouse tools may do that. So do screen sharing and Daytona's mouse (process 1118, state 0, seen refused).
- A click within 0.6 s after the question appears or moves is ignored without a word. A program that keeps moving the window keeps it so.
- Then Touch ID or the password is the way. Its box does come up above the question (seen, password only; nobody typed one).

Five minutes at a real Mac (steps in `P2-A.md`) must come before anybody relies on it.

**S-18 is not fully met.** A program with an active event tap, which needs Accessibility, can blank the sender of its own click, and that click approved (22e983c, taps at all three places). Forged fields, events to our process, raw window server records and `IOHIDPostEvent` did not. No test in the repository shows the hole; the comment at `PersonInput` does.

**Acceptance and requirements**

| Item | Verdict | Seen here |
|---|---|---|
| Opens in 100 ms | met in one run | bc02e2d: filled screen p50 15.7, max 25.1 ms, n=30. P2-B's failure was the test of debe2e3: it went on although the covering app was not in front; 4267193 fixed that. Slow first openings under load are not settled |
| Never takes the focus | met at bc02e2d | the same run; not run after the changes |
| States without colour, VoiceOver | words test green; VoiceOver test not run again | pictures reviewed |
| Approval | see above | not in captures: green at cdcd79c |
| F-03 | three places at the top, not the lower corners | dragging not shown: `theBarIsDraggedToItsPlaces` is new and has never run |
| F-04, F-05, F-12, F-19, F-20 | read only | F-07: ⌘D works, voice does not exist |

**Faults:** twelve of mine are planted in `Bar/Mutations`, and four old ones that no longer applied are renewed. All apply. **None of the twelve has been compiled or run.** On Linux `scripts/test.sh` is green, but it does not build this code.

**Pictures** (`docs/screens/bar.png`, older than the changes): the bar says ⌘↩ is "afterwards" right above a question where it is yes; "Always" means a day at most, said only in a tooltip; it stands close to "Allow Once"; "Use Touch ID or Password…" does not look like a button; the error says Settings and its button "Set Up…".

**For the lead to decide**
1. The hole in S-18: accept it, or take only Touch ID or the password for payments while another program has an active tap on clicks (`CGGetEventTapList`). That asks owners of some mouse tools more often.
2. Where a drag ends is not in the question: `ApprovalRequest` has no label for it.
3. The policy's reason names a stranger's address without quotation marks.
4. A second copy of the app opens its bar at the same shortcut; only a task is refused (`SessionLock`).
5. A shortcut with a letter stays on the old key when the keyboard layout changes.

**First on the next Mac:** `build`, then `run 'ApprovalTests|ApprovalRuleTests|BarTests|WordsTests|WatchTests|MonitorTests'`, then `mutate.sh Tests/OpenDiveAppTests/Bar/Mutations`.
