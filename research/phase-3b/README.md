# Open Dive must see, prove, then hurry

**The faults you found in 0.2.2 appear to come mostly from what Open Dive feeds the model and how it shows the reply, so repair those before making it act while you speak.** The code shows why answers rewrite themselves: every streamed word redraws the whole card, and a plain-text answer is sent back to the model to be said again. It also shows why the screen is misread: the picture is shrunk until small icons nearly vanish, buttons without a name reach the model without their description, and any change on the screen counts as "Done". OpenAI's Skydive does start before you finish speaking, but OpenAI publishes no rule for when, and its early actions also go wrong. openSkydive built the same thing and removed it on 23 December 2026, because the first action came sooner while whole tasks did not. Open Dive should therefore prepare silently while you speak, let early work open at most one app, and test held-back plans invisibly before using them. Your ChatGPT plan can power Open Dive within OpenAI's terms. A Claude plan cannot, except by letting your own Claude Code drive Open Dive. Nothing here was run on a Mac, and no model was called: causes marked "confirmed in code" are certain as code, but how often they hit you is not yet known.

**How to read the labels.** *Confirmed in code*: the fault can be read in version 0.2.2. *Suspected*: needs your Mac to settle. *Independent*: measured by someone who does not sell the thing. *Vendor*: the seller says so. *Author*: measured by the people who built the method. *Inference*: a conclusion drawn here. Three words recur. The *model* is the AI service that decides the next step. The *element list* is the text list of buttons and fields that macOS gives us. *Effort* is how much the model thinks before it answers.

## Skydive starts early by judgement; Open Dive needs rules

### What Skydive does

OpenAI says Skydive "will often start working on the first step of a task while you're still describing the full request" ([OpenAI](https://openai.com/index/meet-skydive/), vendor). Voice and a live video of the desktop go straight into one model, GPT-6.1 Terra ([system card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive), vendor). OpenAI staff described sound, picture and thinking as interleaved in one stream; I have this only through a [third-party account of the livestream](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2). So no step waits for the sentence to end.

**"Only when it makes sense" appears to be learned judgement, not a published rule** (inference). It fails in practice. One user asked for a status check, and Skydive clicked an update button instead. OpenAI Support replied that early action is intended, and offered muting the microphone and typing as the way round it ([OpenAI forum](https://community.openai.com/t/skydive-feels-magical-but-it-still-has-problems/1442215)). The early actions that testers praised were mostly opening an app, a compose window or a search. The failures involved moving files or clicking something that changes state (inference from the reports).

Two layers guard Skydive: a fast check on every output, and a slower reviewer for what the check flags ([system card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive), vendor). It also pauses "for a few seconds" before steps such as sending a message ([OpenAI](https://openai.com/index/meet-skydive/), vendor). According to unofficial notes, it goes ahead if nobody answers ([Ripcord](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md), reverse-engineered). Open Dive should do the opposite: **no answer means no action.** The fast check reads the model's internals, which we cannot copy with rented models. Our equivalent is the permission gate in code that Open Dive already has.

### What openSkydive does

openSkydive is a different, open-source project. Its current version does not act while you speak: it wakes its parts, pauses running work, and starts when the sentence ends ([its documentation](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)).

It did act early for about a day. The first action came 2 to 7 seconds sooner. But the median calculator task took about 2 seconds longer on macOS, and model calls on three tasks rose from 3, 1 and 2 to 14, 4 and 5 ([change #419](https://github.com/ThinkFlowLab/openSkydive/pull/419), author). A half-heard sentence was typed as "Ada Pi", submitted and reported as done ([change #367](https://github.com/ThinkFlowLab/openSkydive/pull/367), author). These two pages were read through a summariser. The project's [own documentation](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/architecture.md#L134) confirms the removal.

Its "10x faster" claim comes from a test of repeated clicking on a target with a small local model, a separate 4.5 GB download that its recorded everyday runs never used. On everyday Mac tasks the new version was sometimes slower: 93.9 against 88.1 seconds for the inbox task ([its benchmarks](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/benchmarks.md), author). What probably makes it pleasant is preparation before the first model call, the element list before pictures, and one calm status line with one final answer (inference).

**Five ideas are worth taking**: read the window of the app you *name* before the first model call; start no new step while you speak; attach an expected result to a step; look again at about 1.5 and 3 seconds before saying "no effect"; and ignore clicks on a new "Allow" button for its first half second. Leave out its model-written Python, its fixed waits, and its habit of asking a cloud model about each fragment of speech. The licence, Apache-2.0, allows reuse with notices.

### The main disagreement: held drafts

One research note calls held-back drafts the largest speed gain. The openSkydive record seems to say the opposite. **Both can be right, because they describe different designs.** openSkydive let the model act on fragments and asked it again and again. A held draft is the ordinary first request sent a little earlier, with its actions locked away until your final words arrive. It cannot type "Ada Pi".

The gain is still only arithmetic. Today the first model-chosen action should come about 1.1 to 1.3 seconds after you release the key. A draft begun half a second before release would cut that to roughly 0.5 to 0.7 seconds, and a finished draft to 0.2 to 0.3 ([calculation in the notes](acting_while_speaking.md), from our measured parts). If people release the key right after the last word, most drafts will come too late. If they add "and delete the first one", the draft must be thrown away.

So drafts are an experiment, not a promised feature. They first run in *shadow mode*: made, counted, never used. They go live only if the time to a **finished task** improves and success does not fall. If shadow mode shows few usable drafts, drop them.

### What may happen before you finish

| Moment | Allowed | Why |
|---|---|---|
| Key goes down | Read the screen locally, list apps, open the connection | Changes nothing and sends no content |
| Part of the sentence is stable | Make a draft and lock it, only if you allow it | Sends unfinished words and the screen to the model's provider |
| "Open X **and** …" or "**then** …" | Bring one app forward | Harmless if wrong, and already in 0.2.2 |
| Final words are in | Click, type, scroll, open an address | Goes through the normal gate |
| Final words plus your approval | Send, delete, buy, sign in | As today |

Early opening needs four checks: the same app in three partial results, unchanged for 300 milliseconds, exactly one matching app on this Mac, and "and" or "then" after it. The numbers are starting values. Agreement alone is weak protection. In the paper our earlier notes quoted, three agreeing results without active cancelling still left **49.92% outdated actions**; with cancelling the figure was 3.15%. On real recorded speech it was 57% ([RASSG](https://arxiv.org/abs/2610.14659), author, simulated tools). A click cannot be cancelled once sent, so that paper's success does not carry over to clicking.

Early work must also stop at "no", "wait", "actually" or "instead" anywhere in a sentence. Today those words count only at the start (confirmed in code). Sentences with "don't", "if" or "when" start nothing early. While you speak during a task, the current step finishes, the next one waits, and reading and planning go on. This changes one line of our [decision 0003](../../docs/adr/0003-action-loop.md), under which spoken corrections cancel the turn.

A live voice model such as GPT-Live or Gemini Live should stay out of this phase. In an independent test with real hesitant speech, the best of the spring 2026 models got 60% of requests fully right, and the most eager one 43% ([FDB-v3](https://arxiv.org/abs/2604.04847), independent). Newer versions have no published result there.

## The agent misreads because we send it too little

**The input is the first suspect, not the cheap model.** Claude Haiku 5.5 hit 84.3% of targets on a hard clicking test ([ClickWise](https://arxiv.org/abs/2612.11116), independent), and GPT-6 Luna 82% on a 100-item sample ([GUI-Lens](https://arxiv.org/abs/2608.03270), independent). Those tests sent far sharper pictures than we do. DeepSeek V4.1 Flash is the exception: 26.6% directly, and 72.9% when it could look at enlarged cut-outs (same paper, with an older DeepSeek version than ours).

| What goes wrong today (all confirmed in code) | What fixes it |
|---|---|
| The whole display is squeezed to 1.15 megapixels. On a 27-inch screen a 16-point icon becomes 9 pixels wide | Send the front window with its menus and dialogs, at the size each model accepts |
| No model can zoom. Anthropic's own zoom is switched off | A `zoom` tool for every model |
| Buttons without a name arrive as `Button ""`, although we have already read their help text | Show the help text, cleaned and marked as untrusted |
| The list gives no positions or grouping, so ten "Delete" buttons are ten equal lines | Open dialog first, then groups, with positions and "rows 1–14 of 212" |
| Text is cut at 120 characters, and nothing can fetch the rest | Whole text for what is in focus, plus `find` and `read` tools |
| If the window cannot be read completely, the picture is withheld to protect passwords | Cover the whole unread area and send the rest, after a safety review |
| Any change on the screen counts as success for a click | Say what was clicked and what changed |

Sources: [picture size](../../Sources/OpenDiveCore/Contracts.swift), [element list](../../Sources/OpenDiveCore/Snapshot.swift), [withheld picture](../../Sources/OpenDiveMac/Perception/Perception.swift), [success check](../../Sources/OpenDiveCore/Runner/Witness.swift).

Size decides much of this. Across eight models, targets smaller than half of a model's smallest picture unit were hit in 7% of cases, and targets of at least one unit in about 60% ([GUI-Lens](https://arxiv.org/abs/2608.03270), author). Layout matters too: putting open dialogs first, removing repeats, grouping and adding positions raised success from 15.6% to 20.7% while using about 22% of the text ([A11y-Compressor](https://arxiv.org/abs/2605.00551), author, one mid-size model, low scores overall).

**The last row of the table explains "it says done, but it is not".** In our own test two models clicked the wrong button next to an unnamed printer icon. The page said "Refreshed.", and Open Dive logged the step as [verified](../../eval/results/bakeoff-7dfc695-gate-gpt-6-luna.md). Instead of "Done.", the model should read: `Clicked "Refresh". Changed: text "Refreshed." appeared.` Then it can see its own mistake. Code should also refuse to click something that is covered or disabled. Haiku refused targets blocked by a dialog in only 12.9% of cases ([ClickWise](https://arxiv.org/abs/2612.11116), independent).

The notes differ on what to repair first. One names picture size. The other names the withheld picture, which hurts most on crowded pages. A Microsoft study found that removing screenshots barely changed its score, 66.1 against 65.6 ([HCU](https://arxiv.org/pdf/2610.41432), author). That does not excuse our case: there the element list is incomplete at the same moment, so the model lacks both. Shrinking affects *every* picture, so fix it first. How often pictures are withheld on your Mac must be counted.

Do not add numbered marks on the picture or a second pointing model. For all six models in one comparison, marks did worse than the element list with a screenshot ([ComponentBench](https://arxiv.org/abs/2608.18307), independent). Reading text from pictures with Apple's tool comes later, in a helper process that can be killed, because developers report that it can hang on macOS 27 ([macshot](https://github.com/sw33tLie/macshot/issues/439), one developer).

**One experiment settles whether the model or the input is at fault.** Give the same saved screens to the cheap models and to one strong model. If the strong one fails as often, the input is the cause.

## Think harder when stuck, and prove "done"

Keep the single loop and the single permission gate. Nothing found justifies several cooperating agents for tasks of a few minutes. One agent with one loop, no planner and no helpers reached 93.5% on a standard desktop test, against 83.4% for Anthropic's own agent with the same model ([openJiuwen](https://arxiv.org/html/2611.36988), author, single runs). Four things need to change.

### Effort: the second real conflict

Open Dive runs its fast models with thinking switched off (`effort: "none"`, [confirmed in code](../../Sources/OpenDiveModels/Catalogue.swift)). For long tasks that is probably costly. GPT-5.6 Luna, an older relative of our Luna, shows the trade in a plain loop:

| Effort | Tasks solved | Time per task |
|---|---|---|
| Low | 61.8% | 74 s |
| Medium | 75.6% | 119 s |
| High | 81.6% | 161 s |

Source: [cua-speedrun](https://arxiv.org/pdf/2609.40284), author. In the same study more thinking made one Gemini model *faster*, 268 instead of 492 seconds, because it stopped repeating useless actions. Another gained nothing on standard tasks and took twice as long.

For voice, waiting is the danger. Haiku at low effort is listed at 5.05 seconds to its first answer, measured without screenshots ([our earlier model notes](../notes/04-cloud-models.md), citing Artificial Analysis). Our Haiku runs without thinking reached the first action in [0.98 seconds](../../eval/results/bakeoff-7dfc695-gate-haiku-5.5.md).

**So choose effort by situation.** Commands with one meaning need no model. A simple first step stays quick. Requests with several parts start at low. A failed check or a repeated screen raises effort to medium, and if that does not help, the stronger model takes over. This is an inference: nobody has published figures for Haiku or Luna with thinking fully off. Judge it by time to a *finished* task as well as time to the first action. There is one trap. With thinking on, Claude may reject a conversation whose earlier parts were changed, and Open Dive replaces old screens in long tasks. Fix that first.

### Getting unstuck

Today a task that goes in circles simply ends. The stronger model is called only after two failed checks or a provider failure, so a loop in which every click "works" never reaches it ([confirmed in code](../../Sources/OpenDiveCore/TaskRunner.swift)). Close that gap first; it is a small change. In one study, handing over at the right moments lifted a small model from 41.2% to 67.9% and cost 19% less than always using the strong one ([LEASH](https://arxiv.org/pdf/2610.22280), author). In its full setup it handed over 64% of tasks, so show the cost.

### Remembering and following instructions

Agents on long tasks "lose track of constraints", guess instead of asking, and skip checks ([OSWorld 2.0](https://arxiv.org/pdf/2606.29537), author). When Open Dive drops an old screen, the facts on it are lost, and the model has nowhere to write them down. Give it a small task record: your exact words, up to five requirements, and the facts found so far. Put this after the newest screen. In a business-software test without a screen, recent results plus a running summary reached 91.6%, against 71% with the full history ([Less Context](https://arxiv.org/html/2606.10209v1), author). Generic summaries can hurt, so keep named facts, not retellings.

Three smaller changes help it stay on the request. Replace the leading instruction "Be fast" with "finish everything asked, check it, add nothing". Add a real question tool for cases with two matching targets. Write short, tested guides for ten to fifteen common apps. Permission rules stay in code. Telling a model in words to "ask first" cut unauthorised actions by 52 to 71%, but cost 13 to 17 points of success and still let some through ([SABench](https://arxiv.org/pdf/2610.34167), author).

### Finishing honestly

Before "done", each requirement must point to evidence on the newest screen or to something code recorded. Only long or doubtful tasks get a second look by a model, and it may answer "cannot tell". A judge that could investigate and abstain had a false-success rate of 13.9%, against 27.9% for one that only looked at pictures ([VeriCUA](https://arxiv.org/html/2610.40578), author). The evidence on extra checkers is mixed: one much-quoted paper reported −8.4 points in its [first version](https://arxiv.org/pdf/2603.25723v1) and +8.4 in its [second](https://arxiv.org/pdf/2603.25723). That is why the check must not run on every step.

## Your words: repair Apple's setup, then compare

**Do not change the speech engine yet.** Open Dive runs Apple's engine with an option that Apple describes as "faster but also less accurate" ([Apple](https://developer.apple.com/documentation/speech/speechtranscriber/reportingoption/fastresults), vendor; [our setting](../../Sources/OpenDiveMac/Voice/AppleTranscriber.swift) confirmed in code). It passes no list of likely names. It keeps nothing you say after you release the key. The microphone opens about 165 milliseconds after the key goes down ([our measurement](../../plan/PHASE-3.md), on a virtual Mac), so a first word can be lost. None of this needs a new engine. Recording 150 to 250 milliseconds longer would save the last word but costs the same time, so the recordings below must decide the length.

Our [90% score](../../eval/results/voice-2026-12-26.md) for Apple's engine says little about you. It used computer voices, on a virtual Mac that lacks the engine your Mac probably uses. Which engine and which English (`en-US` or `en-IN`) your Mac runs is unknown.

| Job | Use now | Likely next, if it wins on your voice | By API |
|---|---|---|---|
| Final text | Apple, repaired | Cohere Transcribe 2.0 Nano, on the Mac, about 505 MB, Apache-2.0 | AssemblyAI STT-3.7 Realtime Agent through your Vercel key |
| Text while you speak | Apple | Apple, or Parakeet Unified | The same cloud session |
| Speaking | Best installed Apple voice, chosen by name | Phonon 31M English, on the Mac, Apache-2.0 | ElevenLabs v4 Turbo |

Cohere Nano is the first local candidate because it makes 2.85% word errors on Indian English, against 3.87% for Parakeet Ultra, the choice in our earlier notes ([Open ASR Leaderboard](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard), independent). In the table I read, Apple's engines are missing. A separate English test gave Apple's newer engine 8.80%, Parakeet Ultra 5.89% and Apple's dictation engine 13.83% ([Whisper Notes](https://whispernotes.app/blog/apple-speech-vs-whisper), tested by someone who sells a transcription app). Nano's delay should be about 110 to 135 milliseconds on an M5 Pro, calculated from its port's figures; slower Macs are unmeasured. No benchmark covers short Mac commands. If you mix Hindi and English, use the cloud engine: Nano does not support Hindi.

A list of names helps only when it is short. In the maker's own test of one local engine, an unrelated list caused 40 false insertions in 200 sentences ([FluidAudio](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/CustomVocabulary.md), author). Pass at most 20 to 30 names, not the 100 we planned before. Then compare what was heard with the real apps, files and contacts on the Mac, and ask when two are close. Apple documents such lists only for its dictation engine, which scored worse above, so only your recordings can show which mix wins. Do not add a separate AI clean-up of commands: it costs time and can change a number or a name unseen.

For speech output, independent listeners rated Phonon at 1105, ElevenLabs v4 Turbo at 1344, and today's cloud voice at 1075 ([Artificial Analysis](https://artificialanalysis.ai/text-to-speech/leaderboard/provider-voice), independent). The present local voice is whatever macOS picks, because our code names none. Speak one short sentence and never read Markdown aloud.

**The deciding test takes under 30 minutes.** You record 48 commands once, and every engine hears the same files. The engine that leads to the most correct *actions* wins, and a tie goes to Apple because it needs no download. The cloud part is blocked: your Vercel account refused our test call because its $3 budget is used up.

## ChatGPT plans fit; Claude plans do not

**ChatGPT: yes.** OpenAI lets free, open-source apps that run locally use a person's ChatGPT plan through "Sign in with ChatGPT" ([OpenAI cookbook](https://developers.openai.com/cookbook/articles/sign-in-with-chatgpt), vendor). Codex need not be installed. The [terms](https://openai.com/policies/sign-in-with-chatgpt-terms/) require that Open Dive uses its own name, keeps the login on your Mac, charges nothing for this use, and does not lend the plan to other tools.

Three limits matter. OpenAI's sources disagree about which plans qualify, so let the request decide. On Plus, the five-hour limit is shared across all apps ([OpenAI](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions), vendor). Voice and OpenAI's ready-made computer tool are [not included](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), so our own pointing tools are needed and accuracy must be measured again. Our present request format would be refused (confirmed in code). openSkydive reports success with [one account](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/chatgpt-plan.md). We tested none.

**Claude: no, not inside our app.** Anthropic "does not permit third-party developers to offer Claude.ai login into their own applications, or to route requests through Free, Pro, Max, or Ultra plan credentials on behalf of their users" ([Anthropic](https://code.claude.com/docs/en/legal-and-compliance), vendor). Quietly starting your installed Claude Code as our engine works technically, but its permission is unclear and other Anthropic text points against it. Do not ship it without written approval.

Two clean routes remain. The first is a Claude API key: Max includes $100 of monthly API credit, Ultra $200, and Team $20 or $100 per seat, while Pro has none ([Anthropic](https://support.claude.com/en/articles/17154008-monthly-api-credits-for-max-ultra-and-team-plans), vendor). The second is the reverse direction: you work in Claude Code or Codex on your own plan, and it uses Open Dive as its hands. That connection is off by default, and risky steps are still approved only in our window. The pictures may be stored by the other program, and Claude Code saves them in its own folder.

Before any of this, fix one privacy fault. The code treats every provider without a key as running "on this Mac" ([confirmed in code](../../Sources/OpenDiveModels/Providers.swift)). A signed-in ChatGPT plan has no key, so the bar would say that nothing is being sent while your screen goes to OpenAI.

These are an engineer's readings of the terms, not legal advice. Signing in with ChatGPT also needs a fresh look at our [decision 0004](../../docs/adr/0004-models.md), which allows it only through OpenAI's official kit.

## Answers should grow, never rewrite

**Three confirmed faults cause the rewriting.** A plain-text answer without a finishing command is treated as "no progress", so the model is told to continue and says it again in other words ([TaskRunner](../../Sources/OpenDiveCore/TaskRunner.swift)). Progress remarks and the answer share one string, of which only the last line shows while it works ([OverlayPart](../../Sources/OpenDiveApp/Overlay/OverlayPart.swift)). Each new piece of text replaces the whole view with a fade and resizes the window ([ReplyCard](../../Sources/OpenDiveApp/Overlay/ReplyCard.swift)). How bad this looks on screen is suspected until recorded, but the structure is certain.

The cure is two zones. One activity line may change, and it names the real step, such as "Reading the invoice in Preview". The answer area below it only grows, and finished lines never move. A plain-text answer ends the task, unless a step is still unproven or the text claims an action that code did not see. The answer stays until you close it or start a new task, with scrolling, Copy and a history.

**Markdown needs more than a display library.** Today's text cleaner removes blank lines and indentation and changes quotation marks, which breaks lists and code before anything could draw them (confirmed in code). Model answers need a cleaner of their own. To draw them, try [MarkdownView](https://github.com/Lakr233/MarkdownView) first. It is built for streaming and shows half-finished bold or code correctly (author). Give the trial one day, and accept it only if it builds with our settings and VoiceOver, the Mac's screen reader, can read it. [Textual](https://github.com/gonzalezreal/textual) is the fallback. Neither has been compiled here. Load no remote pictures, because a picture address can carry private data out.

**The missing menu bar icon: the cause is not known.** The app always creates the icon, and nothing in our code hides it. Two causes are likely. Either there is no room beside the notch, or macOS has blocked it. A block can come from a switch in System Settings, or from a record belonging to *another* app; in one reported case that was OpenAI's Codex ([Apple Developer Forums](https://developer.apple.com/forums/thread/827337), developers' reports). On macOS 27 no reliable way was found for an app to notice this itself. A ten-minute check on your Mac comes first. Then add a "Show in menu bar" setting, and one question in setup: "Do you see this at the top right?"

**The logo problem is real: the app has two different arrows and up to five drawings** ([Logo](../../Sources/OpenDiveCore/Theme/Logo.swift), [AgentCursor](../../Sources/OpenDiveApp/Overlay/AgentCursor.swift), confirmed in code). Use one shape in three roles: on a tile as the app icon, alone in one colour for the menu bar and the bar, and turned to point up-left as the cursor on screen. Show work or pauses with a small mark beside it, never with another picture.

**Settings look odd because we redraw Apple's controls by hand** and put the same pink chip on every button and menu. In dark mode a switched-on control has a contrast of only 1.9 to 1 against its card; the accessibility guideline asks for [3 to 1](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html). Use the Mac's own sidebar, forms and switches with your theme as colour, and cut nine pages to six: General, AI, Voice, Control, Privacy & Permissions, Advanced. Home and History move to the main window. This touches your earlier wish to use the theme "[perfectly](../../plan/THEME.md)", so you decide from two pictures.

## Fix certain faults first, then measure, then speed

The notes disagree on where to begin: one says measure first, others say repair at once. The rule used here is simple. **Faults that no measurement could excuse are fixed now. Anything that trades one good against another waits for a baseline.** Each later change is a switch, tested alone on the same tasks. Speech settings are the exception that can move fast, because your own recordings from stage 0 are their baseline.

| Stage | Work | Proof that it is finished |
|---|---|---|
| **0. Look at your Mac** | Icon check; speech engine and language in use; how often pictures are withheld; one recorded question; 48 voice commands | The causes are written down, not guessed |
| **1. Certain repairs** | Growing answers and the plain-text ending; Markdown; help text for nameless buttons; "what changed" instead of "Done"; stronger model when stuck; the speech settings that win on your 48 recordings; the "on this Mac" fault | A replayed 20-step task never changes a finished line. The wrong-button test is never reported as success |
| **2. Measuring stick** | About 300 saved targets from 20 to 25 real apps, 100 single actions, 40 whole tasks, later more; a sealed set for releases | Results for three cheap models and one strong one; false "done" rate known |
| **3. Better sight** | Sharper pictures, window cut-out, zoom, ordered list, `find` and `read`; cover instead of withhold | 97% of named targets, 85% of nameless icons, false "done" at most 2%, steps at most 20% slower |
| **4. Better judgement** | Effort by situation, task record, finish check, question tool, app guides | A clear gain on real tasks, or the same success with 15% less time or cost. No loss on safety |
| **5. Voice** | Winning engine; prepare at key-down; hold steps while you speak; drafts in shadow mode, then live only if earned | No click or typing before the final words, ever. Time to finished task no worse |
| **6. Plans** | ChatGPT sign-in, Claude key guidance, then the connection for Claude Code and Codex | A live task on your account. An outside agent cannot approve its own step |
| **7. Look** | One logo shape, native settings, contrast, calmer motion | You approve pictures before building. No settings page longer than two screens |

Stages 6 and 7 do not depend on 4 and 5 and can move earlier if you wish. The number targets are the notes' proposals and should be reset after stage 2.

Two cautions about proof. Our present 40 tasks pass at 97 to 99% while you find the app poor, so they cannot show improvement. And 40 spoken sentences cannot prove early action safe: a claim of under 1% unwanted early actions needs about **300 sentences without a single one** (calculation). The rented Mac can test clicking and answers, but not your speech engine, your voice or your missing icon.

### Smaller disagreements, and the choice made

| Question | The notes say | Choice and reason |
|---|---|---|
| Sight or effort first? | One puts effort first, one the picture | Sight. Thinking cannot recover a button the model never saw. Effort is one setting, so stage 2 measures it as well |
| May it open websites or scroll early? | One yes, one no | No. An address sends data and may be misheard; scrolling moves what you are reading |
| May harmless steps go on while you talk? | One yes, two hold | Hold. Your next word may change the target |
| Show the model's remarks while it works? | One never, one as the activity line | Show the real step. Keep remarks in a list that opens on request |
| May answers contain links? | One never, one after the task ends | None at first. Later only on a click, with the real address shown and after a safety review |
| How large should pictures be? | Anthropic advises about 1280×720 for desktops, yet accepts far more | Cut to the window, then use the larger limit. Shrinking a Retina display makes controls tiny |

### What only you can decide

**Now**
- **Privacy while speaking:** may unfinished words and a picture of your screen go to the model's provider before you finish? I recommend no by default, with a switch. Shadow mode sends them too, so it needs your yes.
- **Recordings:** may failed tasks be recorded on your Mac to find real causes? I recommend yes, task by task.
- **Your time:** the icon check and the voice recording need you at your own Mac.
- **Cloud voice test:** raise the $3 Vercel limit, or leave the cloud engines out of the comparison.

**Before stages 2 to 5**
- **Test accounts** for apps such as Slack, Notion, Figma and Discord.
- **Speed against care:** how many extra seconds a harder task may take, once stage 4 has numbers.
- **A speech download** of about 505 MB, if Cohere Nano wins.

**Before stages 6 and 7**
- **Free and open source:** the ChatGPT route depends on it. A paid version needs OpenAI's approval first.
- **Your ChatGPT account** for one live test, and whether to ask Anthropic in writing about Claude plans. I recommend launching without waiting for that answer.
- **Logo and settings,** chosen from pictures.

## Conclusion

The research changes the goal of this phase. Skydive feels fast because waiting disappears, yet the open project that copied its most striking trick found that an early first move is not an early finish. **Time to a correct, finished task should be the number Open Dive is built around.** It rewards sharper sight, honest checking and fewer repeated steps before it rewards acting early.

The largest uncertainty is transfer. Most gains quoted here were measured by the authors of a method, on other models, and often on Linux; none was measured in Open Dive. Also untested: the cause of your missing icon, both Markdown libraries, the screen reader, every new speech engine, sign-in with a real ChatGPT account, and held drafts. No Skydive video was watched; its behaviour comes from OpenAI's pages and written reports. This report and its notes were also written by a Claude model, so treat the good word for Claude Haiku as a claim for stage 2 to test. If the strong model fails on the same saved screens as the cheap one, this plan is right about the cause. If it does not, change the default model before building the rest of stage 3.
