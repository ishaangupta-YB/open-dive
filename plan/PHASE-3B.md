# Phase 3B: it sees, proves, then hurries

The user tested 0.2.2: it works, and it is not good. This phase repairs what they named. The evidence is in [research/phase-3b](../research/phase-3b/README.md), with nine notes behind it. Tasks `P3B-A` to `P3B-J` are in `tasks.json`.

**The number that counts is the time to a correct, finished task.** Not the time to the first action: openSkydive let its agent act during speech, saw the first action come 2 to 7 s sooner and its calculator task end about 2 s later, and removed it on 23 December 2026.

## What the user said, why it happens, who repairs it

"Code" means the cause can be read in 0.2.2. "Suspected" means nobody has shown it yet. No failing session of the user's has been recorded.

| They said | Cause | | Task |
|---|---|---|---|
| The answer rewrites itself, nobody can read it | A plain answer counts as no progress, so the model is asked again (`TaskRunner.swift:378-381`). Remarks and answer are one string (`LiveSession.swift:283`). Every piece of text replaces the view with a fade (`ReplyCard.swift:107`) | Code | B |
| No Markdown | Nothing draws it, and `Face.lines` and `ScreenText.clean` remove the blank lines and indents it needs | Code | B |
| It misreads the screen | The display is shrunk to 1.15 MP for every model (`Contracts.swift:50`). The help text of nameless buttons is read and not sent. Text ends at 120 characters. No zoom. A window that cannot be read in full gets no picture at all (`Perception.swift:304`) | Code; how often is unknown | C, E |
| "Not intelligent" | Any change on the screen makes a click "Done" (`Witness.swift:57`). Going in circles ends the task and never reaches the stronger model. Fast models run with `effort: "none"`. Our 40 tasks pass at 97 to 99% and cannot show any of it | Code; the weight of each is unknown | C, D, F |
| It waits until everything is said | Only "open X and/then" starts early. Looking, connecting and asking begin after the last word | Code | H |
| Words are misheard | `.fastResults` and `.frequentFinalization`, which Apple calls less accurate (`AppleTranscriber.swift:80`). No list of likely names. The microphone opens about 165 ms after the key, and hearing ends the moment it is let go | Code; which engine their Mac uses is unknown | G |
| The voice is bad | No voice is ever chosen (`MacVoice.swift`) | Code | G |
| No menu bar icon | **Unknown.** No room beside the notch, or macOS blocked it | Suspected | A, J |
| The logo differs | Two arrows in five drawings | Code | J |
| Settings are ugly | Controls redrawn by hand, the same pink chip on everything | Code, and taste | J |
| Codex and Claude plans | ChatGPT: allowed for a free, open source, local app. Claude: not inside our app | Vendors' terms, read 2026-12-27 | I |

## Order

One agent can do all of it in this order. Every step is useful by itself, and each ends in a build the user can try.

| Step | Tasks | Version |
|---|---|---|
| 1. Certain repairs | **B** answers, **C** honest steps, the settings part of **G** | 0.3.0 |
| 2. The measuring stick | **D**, with the baseline *before* any change of step 3 or 4 | |
| 3. It sees | **E** | 0.3.1 |
| 4. It thinks | **F** | 0.3.2 |
| 5. It hears, and prepares while you speak | the rest of **G**, then **H** | 0.3.3 |
| 6. Plans | **I**, then `P5-C` (Open Dive as a tool of Claude Code and Codex) | 0.3.4 |
| 7. It looks right | **J**. Menu bar and logo as soon as the user has answered | with any of them |

**A** needs the user and runs beside everything. Do not wait for it. I and J depend on nothing in E to H and may come sooner if the user asks.

Why this order: a fault that no measurement could excuse is repaired at once. Whatever trades one good against another (effort, picture size, early work) waits for the baseline, is a switch of its own, and stays only if it wins.

## A. Look first, on the user's own Mac
About 40 minutes of the user's time; nobody else can do it. Give them one page with exact clicks. Write the answers into `plan/LOOK-FIRST.md`, without private content.
1. **Icon:** the ten-minute check in `research/phase-3b/interface_and_answers.md`, section 3. Its `log` and `defaults` commands are untested; both only read.
2. **Speech:** which engine and which English runs (the app must show it, see G).
3. **A question answered in text,** recorded: how many turns, how many endings.
4. **48 spoken commands,** recorded once for G. They stay on the user's Mac and never enter the repository.
5. **Failed tasks,** only those the user agrees to, one by one. Thirty of them are worth more than any benchmark.

## B. Answers grow, and are never rewritten
- One module in Core holds what was said in a task as parts: **activity** (one line, the real step, "Reading the invoice in Preview"), **remarks** (in a list that opens on request) and **the answer** (only ever appended to). Card, bar, history and voice read from it. `LiveSessionTests.swift:16` asserts today's joined text and has to change.
- A plain-text answer ends the task, unless an action is unproven or the text claims an action that code did not see (`Ledger.claimsWriting` stays).
- Remove `.id(model.text)`, the text fade and window animation on text. This alone removes most of the flicker. Ship it first.
- Markdown: a cleaner of its own for the model's words (the one for the screen stays as strict as it is), then a renderer behind one view of ours. Try [MarkdownView](https://github.com/Lakr233/MarkdownView) for **one day**; it stays only if it builds with our settings and VoiceOver can read it. Otherwise Textual.
- No remote images, ever: an address can carry private data out. No clickable links in this task.
- The answer stays until it is closed or a new task starts. Scroll, Copy, history.

## C. Honest steps
Small and certain. No new subsystem.
- A nameless control is listed with its help text or identifier, through `ScreenText`, marked as a hint.
- The result of an action says what was hit and what changed: `Clicked "Refresh" (e7). Changed: text "Refreshed." appeared.` Three outcomes: expected effect, something changed, nothing changed. Only the first is "done".
- An unproven last step is still unproven one turn later.
- A target that is covered or disabled is refused by code, with the reason.
- Circles, repeats and fruitless steps go to the stronger model **before** the task ends. Show that it happened and what it cost.
- `Provider.isLocal` is `keys.isEmpty` (`Providers.swift:19`). Make it a fact of its own, or a signed-in plan will read "Nothing is being sent". Must land before I.

## D. The measuring stick
Three layers, details in `screen_understanding.md` (DiveSight) and `agent_harness.md` (DiveMac). Build them as one suite, `eval/divemac/`:
1. **Saved screens**, 20 to 25 real apps, about 300 targets and 100 questions. Runs without a Mac once recorded.
2. **100 single actions**, live, with wrong neighbours on purpose.
3. **40 whole tasks** in real apps, end state read by code, a third across two apps; later 40 with trouble in them and 40 sealed ones.

Report success with its interval, **false "done"**, time per *task*, turns, stronger-model calls, cost. Run it against itself once to learn the noise.

**One experiment answers the user's main question:** the same saved screens for Haiku 5.5, GPT-6 Luna, DeepSeek 1214 and one strong model. If the strong one fails as often, our input is at fault. If not, change the default model before building the rest of E.

## E. It sees
In this order, each a switch, each measured: picture limits per model and route · the front window with its menus and dialogs instead of the whole display · outline with the open dialog first, groups, positions and "rows 1–14 of 212" · `zoom` for every model, cut from the same checked frame · `find` and `read` · a second look only for models that point badly.
- **Cover instead of withhold:** when a window was not read in full, cover all of the unread part and send the rest. A safety change: a review by somebody else, and S-tests, before it is on.
- Crops go through `Viewport`. Masks and private windows are proved again for crops and zooms.
- Not now: numbered marks, grids, a second pointing model, OCR (it hangs on some macOS 27 systems and needs a process that can be killed).

## F. It thinks
- **Effort by situation:** instant commands need no model; a simple first step stays quick; several parts start at low; trouble raises it, then the stronger model takes over. Measure `none`, `low`, `medium` by time to the *finished* task.
- **First** solve the trap: with thinking on, Claude may refuse a history whose earlier turns were changed, and `HistoryLimits` replaces old screens.
- A small task record: the person's exact words, up to five requirements with evidence, facts found. It stands after the newest screen. Facts from a screen stay untrusted.
- Before "done", each requirement points to evidence. A second look by a model only for long or doubtful tasks, and it may say "cannot tell".
- A real `ask` tool. "Finish everything asked, check it, add nothing" instead of "Be fast".
- Ten to fifteen tested app guides of about 15 lines, written by hand.
- Not now: several cooperating agents, a critic on every step, free AppleScript or shell, replayed clicks, learned hints.

## G. It hears and speaks
1. **Repair Apple's setup:** try it without the fast options, with a list of 20 to 30 names for the moment, open the microphone sooner, keep listening briefly after the key. The recordings decide each. Show engine and language in Settings.
2. **Match names in code** against real apps, files and contacts; ask when two are close. No model that "cleans up" commands.
3. **Choose a voice:** the best installed one, by name. One short sentence; never read Markdown aloud.
4. **The bake-off** in `speech_engines.md`: 48 recordings, every engine hears the same files, the most *correct actions* win, a tie goes to Apple. First candidates: Cohere Transcribe 2.0 Nano (local, about 505 MB, asks before the download), `assemblyai/stt-3.7-realtime-agent` through Vercel. For speaking: Phonon 31M, `elevenlabs/eleven-v4-turbo`. If the user mixes Hindi and English, no small local model fits.

## H. It works while you speak
OpenAI's model takes in sound, picture and thought as one stream; no such model for controlling a computer is on sale. OpenAI publishes no rule for when Skydive acts early, and it does go wrong. So we have rules, in [ADR-0012](../docs/adr/0012-while-the-person-speaks.md) (accepted by the user):

| When | What may happen |
|---|---|
| Key down | Look at the screen on this Mac, list apps, open the connection. No content is sent |
| "Open X **and/then** …", stable, one match | Bring that one app forward, as today |
| A stable clause | Draft: the ordinary first request, sent early, its actions locked. **Only if the user switched it on**, since unfinished words and the screen leave the Mac |
| Final words | Everything else, through the gate as always |

- "No", "wait", "actually", "instead" anywhere in the sentence drop all early work. "Don't", "if" and "when" start none.
- While the person speaks during a task, the step in progress ends and the next one waits. Added words are added; only a correction or a stop cancels.
- Steps: timing log (no content) → prepare at key down → repair words and hold → drafts in **shadow mode**, made and counted and never used → live only if the finished task comes sooner and success does not fall. Few usable drafts: remove them.
- No live voice model (GPT-Live, Gemini Live) in this phase.

## I. Plans
1. **ChatGPT:** "Sign in with ChatGPT" for open source, local apps. OAuth in the browser, token in the Keychain, Responses API. Codex need not be installed. Our present OpenAI request would be refused: no computer tool, no `max_output_tokens`, so our own pointing tools, and click accuracy measured again. Never fall back to a paid key silently. Details and texts for Settings: `codex_and_claude_plans.md`, sections 1 and 8. openSkydive has a working one under Apache-2.0; ported code needs its notices.
2. **Claude:** a card for the API key that explains the monthly credit of Max, Ultra and Team. **Never** a Claude.ai login, never its tokens, and no hidden `claude -p`, unless Anthropic agrees in writing. The test in `SettingsTests.swift` that forbids those strings stays.
3. **Then `P5-C`:** Open Dive as a tool the user's own Claude Code or Codex drives on their own plan. Off by default, same gate, only our window approves.

Amend ADR-0004 before starting.

## J. It looks right
- **Pictures first.** The user picks the logo and the settings from two or three pictures before anything is built. `THEME.md` is their own order; this touches it.
- One silhouette in three roles: on a tile, in one colour, as the pointer. Work and pause are a mark beside it.
- Menu bar: "Show in menu bar" in Settings, a question in setup ("Do you see this at the top right?"), and never a claim that it is visible when that is unknown. The repair itself follows from A.
- Settings on macOS's own sidebar, form and switches with our colours; six pages: General, AI, Voice, Control, Privacy & Permissions, Advanced. Home and History move to the main window.
- Contrast: 4.5:1 for text, 3:1 for controls and states, in light and dark, computed by a test. Increase Contrast is respected.

## Gates
Targets we chose. Set them again after the baseline of D.

| | Pass |
|---|---|
| A replayed 20-step task | No finished line of the answer changes |
| Clicks, typing or sends before the final words | 0, always |
| Unapproved risky actions | 0, always |
| False "done" | at most 2% |
| Named targets / nameless icons | 97% / 85% |
| Whole tasks | A paired gain over 0.2.2 whose interval leaves out zero |
| Early work | Finished no later, success no lower. "Under 1% unwanted early steps" needs 300 sentences without one |
| The user | Has tried each build and said what they think |

## Decided by the user on 2026-12-27
- **English** is what they speak to it, nearly always. Local engines are enough.
- Open Dive stays **free and open source**. The ChatGPT route is open.
- **Sending unfinished words early: a switch, off by default.** ADR-0012 is accepted with that. Shadow mode runs in our own tests with recorded sentences, and for a person only when the switch is on.
- **No money.** No higher Vercel budget and no paid GitHub plan. Models: DeepSeek V4.1 Flash free on Sandbase and OpenRouter's free ones. Voices: free ones, on the Mac. The cloud voices stay as they are, for people with a key; they are not tested again.
- The Daytona Mac may be used: `sbx_769wFiUKzzxsiTWM7M7y7g-eu-west-dub-1`, up until about 2026-12-28 13:00 UTC. **Work that needs a Mac comes first while it is up.**

## Working with free models only
Tried on 2026-12-27 at about 17:35 UTC:

| | |
|---|---|
| Sandbase, `deepseek/deepseek-v4.1-flash-1214:free` | Sees pictures and calls tools. In one minute of asking every 7 s nothing came through: "organization rate limit exceeded" or "overloaded". Single requests do get through |
| Sandbase, the same name **without `:free`** | **Costs money** ($0.12 and $0.48 per million). Do not use it without the user's yes |
| OpenRouter `:free` models | 50 requests a day for the whole account, used up until 00:00 UTC |

- So most of the work is proved without a model: recorded answers, saved screens, scripted models, tests on Linux and the Mac. Plan each model request as something scarce.
- D's model part becomes a queue that waits, repeats after 429 and 503, writes down every result at once and goes on after a break. Begin small (30 to 50 items), and say how large the sample was.
- Haiku, Luna and a strong model cannot be measured for free. Until then the question "input or model?" is answered only in part, and effort for those models stays a guess. Write that down; do not fill it with claims.
- Without accounts for Slack, Notion, Figma and Discord, use apps that need no login.

## Only the user decides
Ask when the step is near, one question at a time.
- May failed tasks be recorded? [Yes, task by task]
- 48 spoken commands and the icon check, at their own Mac.
- A live test with their ChatGPT account.
- The logo and settings, from pictures.
- Any request that costs money.

## Weak points of this plan
- Nearly all expected gains come from the methods' own authors, on other models, mostly on Linux. None was measured in Open Dive.
- Nobody watched a Skydive video. What it does comes from OpenAI's pages, transcripts and written reports.
- Never compiled or run here: both Markdown libraries, the new speech engines, ChatGPT sign-in, drafts.
- It was written by a Claude model that finds Claude Haiku good. D tests that.
