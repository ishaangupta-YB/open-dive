# P3B-B handoff: answers grow and are never rewritten

**Built**
- `Sources/OpenDiveCore/Reply/`: `Reply` (remarks and answer; the answer can only grow), `AnswerText.clean` (for the model's words; `ScreenText` is as strict as before), `Pacer` (a line stands 1.2 s), `Markdown` (parser), `CardContent` and `CardTimer` (what the card shows and for how long).
- `TaskRunner`: words without a tool end the task. From 280 characters on without a tool they are shown while they arrive (`RunnerEvent.answer`). `Ledger.announces`: "I'll open Mail now." without a tool is no answer; the model is told so once.
- `LiveSession`: what was said before a step is a remark, `SessionState.reply` is a `Reply`. The whole answer goes into the log (`ActionRecord.answer`), redacted like the rest of it.
- App: `AnswerView` draws the blocks for card, bar and history. The card hangs from a fixed upper edge while an answer arrives. Card and bar no longer say the same thing at once. Steps and remarks are folded away. Copy gives Markdown.

**Two more causes found in the code.** The check of the last words asked again whenever a long answer contained "not" or "written", which nearly every long answer does. And a table made its columns wider with every row, so rows that were read already moved. Both are repaired and tested.

**Proven**

| Acceptance | Command | Result |
|---|---|---|
| 20 steps: the answer only grows, holds no remark | `scripts/test.sh AnswerTests` | every state compared with the one before; 20 remarks apart |
| The activity line changes at most once in 1.2 s | `ReplyTests.aLineStandsLongEnoughToBeRead` | yes, and the last one is not lost |
| No finished line changes, the window never animates because of text | Mac: `Live/AnswerTests` | the beginning compared dot for dot at every 7th character; 1,885 words in 232 pieces, upper edge fixed, slowest piece 12 to 25 ms |
| Headings, nested lists, table, code, quotes in light and dark; cut at every character no raw mark | `MarkdownTests`, pictures `dist/answer-*.png` | looked at both pictures |
| No remote picture, nothing to click | `MarkdownTests.noAddressIsHidden`, `Live/AnswerTests` | there is no code that could load or open anything; a link shows its host in words |
| A long answer stays, scrolls, copies as Markdown, is in the history after a restart | `CardTests` (an hour, with a scripted clock), `AnswerTests.theWholeAnswerIsInTheHistoryAfterARestart` | yes |
| A question answered in words costs one turn | `AnswerTests.anAnswerInWordsCostsOneTurn` | 1 call |

Faults planted and caught: the open end of a text not held back; words that do not end the task (12 checks fail).

**Not proven**
- The check of 1,500 words compares frames of the window and drawn pictures. It is no film of the screen.
- VoiceOver was not switched on. Every block is a plain text of macOS with a heading mark, a combined list entry, a named table row.
- Whether real models follow the prompt ("answer in words, call no tool") was tried only as far as the build report says.

**Decided differently from the plan**
- No MarkdownView. The parser is 330 lines of ours: tested on Linux at every cut, no dependency, no way to load a picture, and the text is readable for VoiceOver by itself. Missing: colours in code, nested tables, HTML, formulas.
- A finished answer of up to 120 characters on one line leaves by itself, as before. Longer ones stay.
- In the history, addresses and numbers of four digits and more are blanked out, because the log has always done so (S-31). So a copied answer from the history can lack them. **For the user to decide.**

**Next agent**
- `Reply` has no way to change or remove words, on purpose.
- An open table is held back until it is whole. An answer that ends in the middle of one shows it when the task ends.

**Reviewed** on 2026-12-27 by the watching session, with build 697 (0.3.0): done. Open, and not of this task: `itIsAboveAFullScreenApp` failed in that whole run because TextEdit, still opening, said yes to full screen and stayed as it was (the test asks again now; 5 of 5); `everyCharacterArrivesExactlyOnce` once refused a field under the test window's own completion list; `readingIsFast` fails now and then when the virtual display goes silent.
