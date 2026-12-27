# Own architecture review, for the phase 3B plan

Read on 2026-12-27 at b24482f (branch `claude/beautiful-cray-9l26jd`, version 0.2.2). Nothing was built, run or changed. "Confirmed in code" means that the path can be read off the source. "Suspected" means that it needs a Mac or a measurement.

Paths are relative to `Sources/`. `UI.md` and `FINDER.md` are in `plan/handoffs/`.

# PART 1. Causes

## a. The answer is rewritten, cannot be read, and is not Markdown

**The path.** `ChatFormat.swift:104-107` (also `AnthropicFormat:105`, `OpenAIFormat:123`, `GeminiFormat:131`) makes `ModelEvent.text` of every piece that streams in → `TaskRunner.swift:280-282` stores and emits it → `LiveSession.swift:866-868` appends it to `SessionState.reply` → `OverlayPart.swift:46-53` picks what the card shows → `ReplyCard.swift:106-107`. The bar takes another route: `BarView.swift:79` for the running text, `BarView.swift:249` for the ending.

| # | What happens | Where | Status |
|---|---|---|---|
| 1 | **An answer in plain text is not an ending.** A turn with text and no tool call counts as "no progress". The model is told "Continue with an action, or finish." and gets the same screen again, so it says the answer a second time, in other words. Four such turns end as "no progress after 4 attempts" | `TaskRunner.swift:361-363`, `:381-383` | Confirmed in code. How often: depends on the model, not measured |
| 2 | **Two channels carry the same answer**: running text (`.text`) and the summary (`.finished`). They are joined unless the summary is, letter for letter, inside the text. A test asserts the joined form (`LiveSessionTests.swift:16`: `"Writing.\nI wrote the list."`) | `LiveSession.swift:283` | Confirmed |
| 3 | **Every turn adds its commentary.** All turns of a task go into one string without turns in it. The prompt allows a sentence before every call (`Prompt.swift:17`) | `LiveSession.swift:864`, `:867` | Confirmed |
| 4 | **While a task runs only the last line is shown.** The card and the bar both take the last line of the string. A list that streams in is seen one line at a time, each replacing the one before. At the end the text is swapped for the summary | `OverlayPart.swift:51`, `BarView.swift:79`, swap at `OverlayPart.swift:47-48` | Confirmed |
| 5 | **Every piece makes a new view.** `.id(model.text).transition(.opacity)` with an animation on the same value: each piece of text fades the old view out over the new one and resizes the window. The same fault was mended for the small sign only (233bd11, "the old word is gone before the new one comes") | `ReplyCard.swift:107`, `:111`, `:113` | Structure confirmed, the look on screen suspected |
| 6 | The card is cut at 12 lines, cannot scroll, lets clicks through while a task runs, and goes away after a reading time | `ReplyCard.swift:106`, `:48`; `OverlayContent.swift:24-43` | Confirmed |
| 7 | **No Markdown anywhere.** All text is `Text(verbatim:)`; no `AttributedString(markdown:)` in the repository. Before that `Face.lines` drops empty lines and indentation and `ScreenText.clean` turns `"` into `'`, so lists, code and paragraphs are broken before any renderer sees them | `ReplyCard.swift:105-106`, `BarView.swift:249`, `Face.swift:59-61`, `Snapshot.swift:353-369` | Confirmed |
| 8 | A dropped connection after the first piece of text ends the turn silently, because text counts as a decision. The next turn begins anew and says it again | `ProviderClient.swift:91`, `:153` | Confirmed |
| 9 | A summary that is doubted (`Ledger.doubt`, `Ledger.question`) or that follows an unproven step makes the model write a second one. The first is not shown, but text beside it is | `TaskRunner.swift:347-360` | Confirmed |

**What else writes to `reply`:** the voice service's answer (`LiveSession.swift:422`), "You said no three times" (`:596`), the note about the stronger model (`:845`), line breaks at each look (`:864`), the summary (`:283`). Seven writes in one file, two that clear it (`:163`, `:208`), and three readers with rules of their own: the card, the bar, and the voice, which keeps a copy (`Job.unspoken`, `:868`).

The comment "plain text … never a button or a link" (`ReplyCard.swift:105`) is a real safety rule. Markdown must keep it: styles yes, live links, images and buttons no.

## b. The menu bar icon is not there

`Bar/MenuBar.swift`. The item is always made (`AppMain.swift:28`), and always gets a picture (`:31-37`). Nothing in the code hides it.

- **Its place is a guess.** `:13-14` writes 0 to `NSStatusItem Preferred Position status`, a key that Apple does not document, to ask for the far right. That we do it is confirmed. That macOS 26 or 27 ignores it is suspected.
- **Nobody looks at the outcome at once.** `isShown` (`:23-29`) finds our window by a class name with "StatusBar" in it, also undocumented. It is asked only while the Home page is on the screen (`HomePage.swift:36-41`, `:52`). Somebody who does not open that page is never told. Confirmed.
- **There is no other way in** that sits at the top of the screen. The Dock and the shortcut remain.
- `isVisible` is never set or read, so an icon that was dragged out stays out. Confirmed that we do not look, suspected that it matters. macOS 26 can also switch an app's icon off in System Settings.
- `plan/USABLE.md` line 2 says itself: "Not seen on a Mac with a notch". **Most likely cause: a full menu bar on a notch Mac (suspected).** Settle it with one screenshot, the count of icons and the frame of the item's window on the user's Mac before anything is built.
- There is no test that names `MenuBar`.

## c. The logo

Confirmed. There are **two different shapes on purpose** (`AgentCursor.swift:171`: "The logo has a pointer of its own, which dives"), and up to five drawings.

| Shape | Drawn by | Seen |
|---|---|---|
| **Diving pointer** on a tile, points down left, 124° (`Logo.swift`), two colours cut by a wave | `AppMark` (`Look.swift:86`) | card 18 pt, setup 64, 26 and 36, About 72 |
| The same as a file, up to 32 px with the pointer grown by 1.1 | `scripts/make-logo.py:105` → `AppIcon.icns` | Dock, Finder, ⌘Tab. `AppMark` at 18 to 26 pt has no such version |
| The same as a **hole in a filled tile**, one colour, no water | `MenuBar.logo` (`MenuBar.swift:39-55`) | Menu bar at rest |
| The same **without a tile, split by water** | `Resources/Brand/menu-bar.svg` and `.png` | **Nowhere.** `make-app.sh:18` copies only the `.icns`. An orphan that contradicts the row above |
| **Another arrow**, points up left (`Pointer.path`, `AgentCursor.swift:174`), flat pink | `PointerShape` in `Badge`, `SoftSign`, overlay, marks (`Overlay/Words.swift:78`) | small sign, bar, Home page 72 pt, on screen |
| SF Symbols | `cursorarrow.motionlines` in the menu bar at work (`MenuBar.swift:33`), `sparkles`, `cursorarrow.click.2`, `brain` in setup and settings | menu bar, setup |

- `Logo.swift:4` says "These numbers are the only place its shape is written down", which is true for the diving pointer only.
- `SoftSign.swift:5` calls itself "The logo on a soft button" and draws the other arrow.
- Home and About show two different signs at 72 pt, one page apart.
- `Face.symbol` is a string. `Badge` and `SoftSign` test `hasPrefix("cursorarrow")` to mean "our arrow" (`Face.swift:96`, `SoftSign.swift:41`), the menu bar tests the same prefix to mean "the logo" (`MenuBar.swift:35`). One name, two meanings: that is how the difference came in.

## d. The agent waits until the person has finished

**The path, confirmed.** `AppleTranscriber.analyze` reports partials → `Listener.heard` → `Turn.hear` keeps the text → `.hearing` → `LiveSession.heard` (`:392-401`) → `EarlyStart.hear`. The rest waits for: key up → `Turn.release` → final transcript → `.said` → `obey` → `submit` → `say` → `start` → `prepare` → first look → first request.

**What starts early today:** opening one app, and only for a sentence of the form "open X **and/then** …", after three different partials that agree (`Speech.swift:9-33`), only when no task runs (`LiveSession.swift:401`), with a model that does nothing (`NoModel`) and no questions (`:583`). Besides that only "stop" and "wait" act (`Turn.swift:221`).

**What could start early, without a new rule.** ADR-0005 already allows partials to "prepare". Nothing prepares today:
- the first look, the model client, the connection to the provider, the prefix cache. All of it begins in `prepare` (`:691-749`) and `takeTurn` after the last word;
- a plan by the model on a stable part of the sentence, held back;
- other reversible steps: a page, a tab, a search field, scrolling.

**What in the design prevents more:**
1. **A task needs its whole instruction.** `Job(said:)` → `TaskRunner.run(request)` appends one `.user` (`TaskRunner.swift:135-140`). There is no "so far".
2. **To add words is to cancel.** `steer` replaces the plan and cancels the turn (`:177-186`). Growing a sentence word by word would cancel a request with every word.
3. **To speak while it works stops it.** The talk key is input of the person (`.flagsChanged`, `TakeoverMonitor.swift:119`), so it pauses the runner, which cancels the turn and throws the request away (`LiveSession.swift:556-566`, `TaskRunner.swift:158-164`). The agent is idle for as long as the key is down, which is the opposite of the wish.
4. **Early work is thrown away and made anew.** It is a job of its own. `finishEarly` (`:429`) waits up to 5 s and ends it, and the real task starts with a note "was already done". Nothing that was seen goes along.
5. **"Early" is no module but a flag**: `isEarly`, `begunEarly`, `doneEarly` in some 20 lines of `LiveSession`. Each new early step adds more branches.
6. **Authority comes from the final words** (`TaskContext.userText`, `TaskRunner.swift:389`). That is right and has to stay: half a sentence may say the opposite. Early steps need a tier of their own, "reversible and shown".

After a tap 0.8 s of silence come on top (`Turn.swift:14`).

## e. The agent misreads the screen

**What the model gets each turn** (`TaskRunner.swift:248-260`, `Prompt.swift:49-57`):
- app, window title, address, our notes;
- one line per element, `e12 Button "Send" = "value" focused`, from `Snapshot.outline` (`Snapshot.swift:230-289`): the **focused window and the menu bar only** (`Perception.swift:218`);
- a JPEG of the **whole display** at quality 0.8 (`Picture.swift:71`), at most 1568 px on the long side and 1.15 megapixels (`Contracts.swift:50`), without our overlay and without the cursor.

**What is lost, by likely weight:**

| # | Loss | Where | Status |
|---|---|---|---|
| 1 | **The busiest screens arrive without a picture.** If the tree has more than 1500 nodes or takes longer than 400 ms, it is "incomplete", and then the picture is withheld, since a password field may have been missed. The model gets part of the text and nothing to look at, exactly where it needs the picture most | `AXTree.swift:109`, `:119-125`; `Perception.swift:304`, `:98` | Confirmed. How often in the user's apps: unmeasured |
| 2 | What is cut is the deepest part, as the tree is read level by level. In web and Electron apps that is the content | `AXTree.swift:117-119` | Confirmed |
| 3 | **Text is cut at 120 characters**, labels and values alike. A mail, a document or a chat message in a text area is known by its first 120 characters, and there is no tool to read the rest | `Snapshot.swift:230`, `:270-272`, `Tools.swift:39-54` | Confirmed |
| 4 | **Small writing in the picture.** The whole display is made small, whatever the window. Computed: 0.88 px per point on a 14-inch MacBook, 0.77 on a 16-inch, 0.56 on a 27-inch, 0.46 on an ultrawide. On a 27-inch display 13 pt type is about 7 px high. There is no zoom and no cut-out of the window | `ScreenStream.swift:62-68`, `Geometry.swift:102` | Confirmed, the effect on accuracy suspected |
| 5 | **All models get the same limits.** ADR-0004 says that each adapter owns its image size. `ModelProfile.imageLimits` exists, and the factory never fills it in | `ModelFactory.swift:23` | Confirmed |
| 6 | **Text and picture cannot be matched.** The outline has no positions and no nesting, the picture no numbers. Ten "Delete" buttons are ten equal lines | `Snapshot.swift:270` | Confirmed |
| 7 | **Buttons without a name stay without one.** Help texts and identifiers are read (`UIElement.hints`), used by the policy and the approval sheet, and never told to the model. It sees `Button ""` | `AXTree.swift:497`; readers only in `Safety/` | Confirmed |
| 8 | Beyond 400 listed elements the end is dropped, and the menu bar is at the end | `Snapshot.swift:267`, `Perception.swift:218` | Confirmed |
| 9 | **"Done" often means "something changed".** For clicks and keys any difference on the screen counts. A clock, a spinner or a wrong click can prove success | `Witness.swift:57-58` | Confirmed |
| 10 | The next look comes when accessibility rests, or after 400 ms at the latest. A page that still loads is described half done | `Witness.swift:24-33`, `TaskRunner.swift:29` | Confirmed, frequency suspected |
| 11 | Old screens go in blocks: 30,000 tokens with DeepSeek, 70,000 with Haiku. What was read on them is gone, and the model has no place for notes | `Exchange.swift:148-171`, `Catalogue.swift:48`, `:64` | Confirmed |
| 12 | Every model runs with the least thinking it allows, and the prompt says "Be fast … call all their tools in one reply" | `Catalogue.swift:31-32`, `Prompt.swift:15` | Confirmed. A trade, not a fault |

## f. Words are misheard

**Capture.** `Microphone.swift`: `AVAudioEngine`, a tap of 1,024 frames at the device's own rate, all channels averaged into one (`:99-110`), no voice processing with the key (`:18`). `SoundConverter` resamples for the engine.

- **No pre-roll, confirmed.** The microphone opens at key down, about 165 ms later (PHASE-3 log), and only after the preferences and `prepare()` have been awaited (`Listener.swift:98-102`, `LiveSession.swift:309-318`). What is said before that is lost. Mostly the first word, and the first word is the verb. (Only sound that waits for the *model* is kept.)
- **Little post-roll, confirmed.** The sound ends where the key came up (`Listener.swift:244`). A last syllable spoken while letting go is cut.
- Averaging channels can weaken the voice if a device has silent or shifted channels. Suspected.
- The converter is never told that the sound is over (`Microphone.swift:132`), so its last few samples stay inside. Confirmed, effect probably negligible.

**Engine.** `AppleTranscriber.swift:62-66`: `SpeechTranscriber`, else `DictationTranscriber`, else `SFSpeechRecognizer`. On the user's Mac probably the first, on macOS 26 or later. **It has never run in any of our tests**: the rented Mac has only the second (`eval/results/voice-2026-12-26.md`). So the 90% there says nothing about the user's engine.
- `SpeechTranscriber` gets `.fastResults` (`:80`), which trades accuracy for speed. That we ask for it is confirmed, its price is unmeasured.
- The measured engine falls from 90% to 74% of commands with other voices around, where the best model stays at 95%.
- The language is the first preferred one of macOS (`:18`). Nobody can choose another, and the page does not say which it is.

**Vocabulary: none, confirmed.** No `contextualStrings`, no `AnalysisContext`. `Transcriber.transcribe(sound)` (`OpenDiveVoice/Contracts.swift:39`) has no place for one, so neither Apple nor a cloud model can be told app names, contacts or what is on the screen. Research note 06 (lines 84 to 97) asked for a list of about 100 names and says that `contextualStrings` had **no effect on `SpeechTranscriber`** in one paired test. For that engine it takes another model or a correction afterwards.

**Afterwards.** `ScreenText.clean`, then straight on as an instruction. The second pass with vocabulary that ADR-0005 decided was never built. The model is told only "names may be misspelt" (`Speech.swift:68`). `InstantCommand` runs before that, without a model: "go to", "start" and "switch to" plus one to four words opens an app of that name, also when misheard (`InstantCommand.swift:42`, `:24-26`).

**Speaking aloud.** `MacVoice.swift:139` makes an utterance with no voice chosen, so macOS takes its default, which is mostly a compact one. No setting for it. The text is cut to 240 characters (`Session/Words.swift:92`) and Markdown signs are read as they are. Confirmed.

## g. Settings

**Confirmed.** 1,456 lines in `Settings/` and 207 in `Look.swift`, over a quarter of the 6,038 lines of `OpenDiveApp`.

| Ours | Instead of | Lost, or rebuilt by hand |
|---|---|---|
| `Sidebar`, `SidebarRow` (`SettingsView.swift:53-84`) | `NavigationSplitView`, `List` | arrow keys, collapsing, the material of the system |
| `ThemedForm`, `ThemedRow` (`Rows.swift:5-42`) | `.formStyle(.grouped)` | widths, focus and spacing of the system |
| `ThemedToggle`, `Switch` (`:58-86`) | `.toggleStyle(.switch)` | drag, increased contrast, accent colour; accessibility added again by hand |
| `Segments` (`:135`), `Count` (`:155`), `ApprovalRow` (`SettingsView.swift:338`) | segmented picker, `Stepper`, radio group | arrow keys, holding the button, typing a number |
| `Choice` (`:89`) | `Picker(.menu)` | long names, cut by our own rule |
| `WordStyle`, `SignStyle` (`Look.swift:116-161`) | system button styles | default button, focus ring |
| the window (`SettingsPart.swift:28-40`) | `Settings` scene, toolbar | title bar, tabs; `safeAreaRegions = []`; dragging by the background |

Native inside: `Form`, `Section`, `Toggle`, `Picker`, `TextEditor`, but each with a style of ours on top. So every new look of macOS passes us by. The test folder holds only `DeskTests`; the drawn controls have pictures and no tests of behaviour.

**This was asked for.** `plan/THEME.md` records the user's words of 2026-12-26: "use this theme and exact colours perfectly". The choice is not wrong by itself; what is ours is to redraw *behaviour* in order to change *colour*. It needs the user's word before the look changes.

# PART 2. Deepening opportunities

All 466 commits are from three days (2026-12-25 to 27). By commits that touch them: `Bar` 54, `Settings` 39, `LiveSession.swift` 34, `Perception` 29, `Overlay` 17, both voice folders 15 each, `TaskRunner.swift` 14, `Tools.swift` 11, `Snapshot.swift` 9. The formats of the providers: 1 or 2 each.

## 1. One module for what the agent says — Strong
- **Files:** `TaskRunner.swift`, `LiveSession.swift`, `Session.swift`, `Marks/OverlayContent.swift`, `Marks/OverlayLayout.swift`, `Bar/Face.swift`, `Overlay/OverlayPart.swift`, `Overlay/ReplyCard.swift`, `Bar/BarView.swift`, `Session/Words.swift`.
- **Problem:** the answer is a bare string with seven writers and three readers. Whether a line is progress, the answer, or a note of ours is known in the runner and lost one step later. Each reader guesses again ("the last line").
- **Solution:** one module in Core takes the events of a task and holds what was said as parts: progress of this turn, the answer, notes of ours. It alone decides what replaces what, that the same answer is not there twice, and how it reads as text, as styled blocks and aloud. An answer in plain text, with nothing left to do, becomes an ending. Windows only draw it, and an open block grows instead of being replaced.
- **Deletion test:** without it the rules go back into the runner, the session, two views and the voice. It concentrates.
- **Locality:** all rules of the answer in one place. **Leverage:** card, bar, history, voice, and later any other agent loop.
- **Tests:** a list of events in, blocks out, on Linux, for recorded replies of real models. Today the only assertion on this path cements the double answer.
- **ADR:** 0011 (state is a value) stays. 0003 stays: "no unproven success" needs a rule for answers that claim no action, which is an addition to it.

## 2. One module for what the model sees — Strong
- **Files:** `Snapshot.swift`, `Models/Prompt.swift`, `Models/Exchange.swift`, `Models/ModelFactory.swift`, `Models/Tools.swift`, `Perception/Perception.swift`, `Perception/AXTree.swift`, `Perception/ScreenStream.swift`.
- **Problem:** six cuts in five files (1500 nodes, 400 ms, 400 lines, 120 characters, 1.15 megapixels, tokens of old screens), each sensible alone. Nobody knows what fell out in the end, and nothing says so but "n more not listed". `Snapshot.outline` is a type's method that has grown to hold Finder's rules, spreadsheets and the budget.
- **Solution:** one module takes the whole reading, the model's limits and the task's need, and makes text and picture together out of one budget. It cuts what is far from the window and the focus first, uses hints for nameless buttons, gives places for things that look alike, and can be asked for more: the whole text of one element, a sharp picture of one area. What it left out it says. Unread password areas are covered in the picture instead of withholding all of it, as is done already for windows behind (`Perception.swift:434`).
- **Locality:** "why did it not see that?" has one answer. **Leverage:** all four formats, Mac and remote drivers.
- **Tests:** saved readings of real apps in, asserted "the model can find X" out, on Linux and without a model. That would be the first test of this path from end to end.
- **ADR:** carries out 0002 ("screenshot always available") and 0004 (own image size), both of which the code breaks today. The password rule is safety: covering instead of withholding needs a careful review, since a field that was never read has no known place. Cover the whole unread part, not a guess.

## 3. One module for a sentence that is still being spoken — Strong
- **Files:** `Session/Speech.swift`, `LiveSession.swift`, `Session/TaskParts.swift`, `Voice/Listen/Listener.swift`, `Voice/Turn/Turn.swift`, `TaskRunner.swift`, `OpenDiveMac/TakeoverMonitor.swift`.
- **Problem:** "early" is a flag in some 20 lines of the session, and early work is a job that is thrown away. The life of a sentence is spread over `Turn`, `Listener.Pending`, `trailing`, `isClosing`, `takenBack`, `spoken` and `EarlyStart`.
- **Solution:** one module owns a sentence from its first partial to its end: what is stable, what may be prepared for it, what may be done already, and what is taken back when the words change. The final words turn the prepared work into the task instead of starting over. The runner has to learn "more words, same direction" beside "correction", and to go on with harmless steps while the person speaks.
- **Three stages, each of use alone:** prepare (look, connection, cache); plan on a stable part and hold it; do reversible steps from more than one verb.
- **Locality:** what may happen before the end is one table. **Leverage:** key, tap, open microphone, conversation, and typed text.
- **Tests:** a script of partials with times in, "prepared, done, taken back" out, on Linux. `ScriptedVoice` exists.
- **ADR:** fits 0005 ("may only prepare or do reversible things"). **0003 has to be reopened for one sentence:** "Stop, takeover and spoken corrections all cancel it". The friction is real: with that rule the agent cannot work while somebody speaks. Stop and takeover by mouse stay as they are; only the talk key and added words change. Authority still comes from the final words alone (0006).

## 4. Tell the speech engine what the session knows — Strong
- **Files:** `Voice/Contracts.swift`, `Mac/Voice/AppleTranscriber.swift`, `Mac/Voice/MacVoice.swift`, `Mac/Voice/Microphone.swift`, `Voice/Cloud/*`, `Session/Speech.swift`.
- **Problem:** the seam is real (Apple's three engines, the cloud, scripted ones), but its interface lets nobody say which words are likely. Engines are chosen inside one adapter, and the correction of names has no home.
- **Solution:** a sentence comes with its context: names of apps, of what is on the screen, the person's own words, the language. Each adapter does with it what it can. Behind the seam a last step mends names against the same list, whatever the engine. A local model becomes one more adapter, chosen by a measurement on the user's own Mac. The microphone keeps a short pre-roll only while it is allowed to be open: a microphone that is always warm shows the orange dot and is a promise broken, so begin with opening faster.
- **Locality:** names are mended in one place. **Leverage:** every engine at once.
- **Tests:** `eval/voice` runs with and without the list; the correction is pure and runs on Linux.
- **ADR:** 0005 decided the vocabulary pass and Parakeet, and the amendment left them out until measured on real Macs. The user's complaint is that measurement. S-24 and S-29 stay.

## 5. One module for our sign — Strong, small
- **Files:** `Core/Theme/Logo.swift`, `Look.swift`, `Overlay/AgentCursor.swift`, `Bar/Face.swift`, `Bar/SoftSign.swift`, `Bar/MenuBar.swift`, `Resources/Brand`, `scripts/make-logo.py`.
- **Problem:** two shapes, five drawings, and a string prefix that decides which.
- **Solution:** one module owns the sign and its forms: tile, one colour, pointer on the screen, small. State is a ring or badge around the same sign and never another picture. Files are made from it, and unused ones go. The pointer on the screen may have to keep pointing up left, because a pointer that dives points at the wrong place. Then the logo should take the pointer's shape, or the difference be limited to that one place. The user decides from pictures.
- **Locality:** a change of the logo is one file. **Leverage:** every window, the menu bar and the Dock.
- **Tests:** shape and use can be checked on Linux by numbers; pictures of every size side by side.
- **ADR:** none.

## 6. A seam for agents that bring their own loop — Worth exploring
- **Files:** `Core/Contracts.swift`, `TaskRunner.swift`, `Runner/Gate.swift`, `Models/ModelFactory.swift`, `Models/Providers.swift`, `Models/ProviderClient.swift`, `Session/SessionParts.swift`, `Models/Facts/ProviderFacts.swift`, `Settings/ModelDesk.swift`.
- **Would Codex or Claude Code fit behind `ModelClient`?** As a type, yes: `next(history)` gives a stream, and `InstantModel` and `WatchedModel` show that anything may stand there. As a contract, no. The interface says more than its types:
  - an adapter is "a pure function" of the history and keeps nothing (`Contracts.swift:141`, ADR-0009). An agent process keeps the conversation itself;
  - we send one request a turn, with the newest screen. Such an agent asks tools as often as it likes and expects each answer in place;
  - the runner may cancel a turn at any time and call again with a changed history. The process would have to be told, and may go on by itself;
  - its other tools (shell, files) are outside our gate altogether. ADR-0006 forbids terminals.
- **Two ways.** *Narrow:* a stateful adapter behind `ModelClient` that turns "waits for the answer of a tool" into the end of a turn. Small, keeps gate and history, but fights the pure contract. *Wide:* a second seam one level up, "who drives the task", with our runner as one adapter and a foreign agent as the other. Then `Gate`, `Witness` and `Perception` are offered to it as tools, so every effect still passes the gate. That is the deeper one, and MCP (phase 4) needs the same.
- **Recommendation:** try the narrow one in an experiment with everything but our tools switched off. Build the wide one only when there are two real adapters.
- **Traps found in the code:** `Provider.isLocal` is `keys.isEmpty` (`Providers.swift:19`). A provider signed in by a subscription has no key, would count as "on this Mac", and the bar would say "Nothing is being sent" while the screen goes to OpenAI or Anthropic. Fix that first. It would also count as free (`Catalogue.swift:77`). Mended without a rule for its price, it falls into the next trap: a turn of unknown price ends any task with a limit (`TaskRunner.swift:291`), and $0.50 is the default. `Format` is a closed list and `ProviderClient` speaks HTTP only.
- **Locality:** what "signed in", "price" and "who receives it" mean is one place. **Leverage:** models the person already pays for.
- **Tests:** a scripted process at the seam, the existing conformance suite for models, and one test that no foreign tool is ever allowed.
- **ADR:** **0004 has to be decided anew:** "never use Claude logins, which Anthropic forbids. ChatGPT sign-in only through OpenAI's official kit". The user asks for both. That is a question of terms, to be answered from today's sources and by the user, not by this review. Also touches 0009 and 0006.

## 7. Split the inside of LiveSession — Worth exploring
- **Files:** `LiveSession.swift` (989 lines, 25 stored properties, about 75 functions), `TaskParts.swift`.
- **Problem:** from outside the module is deep: state out, commands in. Inside, four lives share one actor: the microphone, the task, the pause, the marks, tied by the mutable fields of the session and of `Job`. Every new rule has to be checked against all of them after every `await`.
- **Solution:** keep the interface and the one actor. Take out what is a value without a clock, as `Turn` was: the pause and takeover rules, and what goes out with candidates 1 and 3. Do not split into several actors.
- **Deletion test:** splitting by size alone fails it: the complexity would only move. So do 1 and 3 first and look again.
- **Locality:** pause rules in one place. **Leverage:** little by itself. **Tests:** pauses without a runner.
- **ADR:** 0011 stays.

## 8. Settings on native controls — Worth exploring
- **Files:** `Settings/*`, `Look.swift`, `Onboarding/SetupView.swift`.
- **Problem:** `Rows.swift` and `Look.swift` are shallow: their interface is about that of the system's controls, their implementation is less.
- **Solution:** native sidebar, form and controls with our accent colour. Our own drawing stays where macOS has nothing: bar, card, pointer.
- **Deletion test:** without them the complexity goes to macOS and does not come back. They should go.
- **Locality:** pages say what can be chosen and nothing about drawing. **Leverage:** keyboard, contrast and each new look of macOS for nothing.
- **Tests:** fewer pictures; `SettingsModel` and `ModelDesk` are already the test surface.
- **ADR:** none, but it contradicts `plan/THEME.md`, the user's own order. Ask with two pictures.

## Left alone, on purpose
`Gate`, `Proof`, `Witness` and the policy are deep. `WireFormat` is a real seam with four adapters and has hardly changed. `Turn` is the pattern to copy. The menu bar is no question of architecture: look first.

## Top recommendation
**Candidate 1, what the agent says.** It is the first complaint, small, testable on Linux, and four of the others speak through it. In the same week candidate 2, beginning with the pictures that are withheld, since it decides whether tasks succeed. Then 3 and 4 for the voice. Candidate 6 begins with the fault in `isLocal`, whatever is decided about logins.

## Order of proof on the user's Mac, before building
1. Which speech engine runs there, and in which language.
2. How often "There is no screenshot" stands in a recording of their tasks (`recordsForDebugging`).
3. Where the menu bar item's window is.
4. One recording of a question answered in text: how many turns, how many endings.

The same candidates with drawings: `architecture-review.html`.
