# Listening, thinking and acting at the same time

Researched 2026-12-27. No model or API was called for these notes.

**Tags.** `[Vendor]` the seller says so. `[Author]` measured by the paper's own authors, usually on their own system. `[Indep]` measured by someone who does not sell the thing measured. `[Own]` measured earlier in this repository. `[calc]` arithmetic from cited numbers. `[code]` read in our source, not run. Papers were opened as PDFs unless a line says "search result only".

**The short answer**
1. Keep the cascade: local streaming STT, our own planner, our own gate. No model with a public API was found that sees the Mac sharply enough, acts, and hands over reliable cancellation.
2. Start four things while the person speaks: look at the screen, warm the cache and connection, **draft the first plan from the partial text and hold its actions back**, and do a small set of harmless visible steps.
3. The held-back draft is the largest gain. Our own runs show the model needs 0.75 to 0.98 s to its first action, against 0.1 s for looking. A draft can hide that time without posting anything.
4. "Three identical partials" is **not** what made early action safe in the paper we quoted. Active cancellation did. See the re-check below: section 8 of `06-voice-stack.md` needs a correction.
5. Every published number for early action comes from API tools or synthetic speech, not from a person steering a Mac. We must measure our own rate of regretted actions before widening what may start early.

## Re-check of the three papers in 06-voice-stack.md, section 8

### Takeaway
All three exist and the quoted numbers are printed in them, but each carries less than our notes say. The most important correction: three agreeing results **alone** left 49.92% stale executions. The fall to 3.15% came from cancelling running calls in time.

### Cited Findings

**arXiv 2610.07641, Qualcomm / KAIST, 6 Oct 2026** `[Author]` — [paper](https://arxiv.org/abs/2610.07641)
- Median time to first audio 5.79 → 4.60 s is correct. The **mean** improved less, 6.69 → 5.99 s. The 95th percentile hardly moved, 11.92 → 11.39 s.
- **Prefetching alone did not help the median** (6.03 s against 5.79 s). The gain came from putting finished results into the prompt *before* the model decides, so the round that chooses a tool often disappears.
- Only read-only web search is speculated. The authors say this is why errors do not change alarms or calendars.
- On 24 adversarial sentences (corrections, retractions, changes of topic) **21 of 21 speculative calls were wasted**. On 22 "hard negatives", 2 of 2. The final tool choice stayed mostly right on the adversarial set (F1 90.2%), because wrong results were thrown away.
- Setup: 100 plus 46 written English sentences, spoken by a TTS model, Llama-3.2-3B on a Galaxy S26 Ultra. The predictor is rule-based: after 6 words, then every 5 words, or at a 300 ms pause.
- A small model reading 50% of the words reached 40.0% F1 and 67% exact call count; at 75%, 51.9% and 68%; with the full sentence, 59.9% and 83%.

**arXiv 2610.14659 (RASSG), Beihang University, 10 Oct 2026** `[Author]` — [paper](https://arxiv.org/abs/2610.14659)
- 50.00% → 3.15% compares with *two* agreeing results, on a synthetic set in which **every** scored sentence contains a correction.
- Ablation, same set, stale execution / delay:

| Rule | Stale % | Delay s |
|---|---|---|
| Launch on one result (cancellation on) | 28.78 | 3.038 |
| Two agreeing results (cancellation on) | 16.86 | 3.274 |
| **Three agreeing (full system)** | **3.15** | **3.676** |
| Four agreeing | 0.88 | 4.450 |
| **Three agreeing, no active cancellation** | **49.92** | 4.434 |
| Wait for the end of the sentence | 0.58 | 8.676 |

- On **real recorded speech** (FDB-v3, 100 recordings) the full system still had **57.00%** stale executions; waiting for the end had 40.00%. The authors attribute most of it to wrong plans from the ASR and the small parser: 70.18% of the stale cases ended in a wrong final plan. Where the final plan was right, stale execution was 32.14%.
- Tools, run times and cancellation windows are **simulated**. Partials arrive every 960 ms (Whisper small.en), so "three" means about 2 to 3 s of evidence.

**arXiv 2605.13360 (Speculative Interaction Agents), UC Berkeley, v2 14 May 2026** `[Author]` — [paper](https://arxiv.org/abs/2605.13360)
- "1.3–1.7x on cloud models" is **one** cloud model, `openai-realtime-1.5`: HotpotQA 4.5 → 3.6 s with accuracy 71.6 → 71.0; TinyAgent 7.6 → 4.4 s with accuracy 54.9 → 53.2 (500 samples each).
- Tools that write are planned early but **held until the final words**, then released at a "commit point". Only reading tools run early.
- Running calls can be changed or removed by ID, and calls that depend on a removed one are removed too.
- On naturally worded instructions the small tuned models were "substantially" less accurate, and the authors ask for more work on natural speech.

### Inferences
- Correct section 8: "launch after three identical argument sets **and** cancel actively before the effect becomes final". In a Mac app, posted events cannot be recalled, so the cancellation window of a click is zero. The paper's gain therefore **does not transfer** to clicks and typing. It transfers to work held back or still loading.
- Our partials arrive faster than every 960 ms, so three of them are weaker evidence. Count stable time as well as agreement.

### Gaps
- None of the three measured a graphical desktop, a click, or people speaking to their own computer.

## Which architectures exist, and what can a third party use today?

### Takeaway
Five designs exist. For a Mac client that must work with Haiku 5.5, GPT-6 Luna and DeepSeek V4.1 Flash, the best fit is a cascade with a speculative planner and a commit gate. Realtime models are usable as an optional front end that calls our planner.

### Cited Findings

| Design | Measured | Tool accuracy | Sees the screen | Usable today |
|---|---|---|---|---|
| **A. Cascade, waits for the end** (ours) | Own step 1.41–1.84 s median `[Own]` | 96.7–99.2% on our 40 tasks `[Own]` | Yes, full resolution plus accessibility | Yes |
| **B. Cascade, speculative** (Heartbeat Thinking) | First correct call **4.37 s before** speech end; final reply 4.39 s against 8.08–8.52 s for normal cascades `[Author]` | Quality 77.0, against 77.6–84.0 for the cascades that wait | Not tested | Yes, it is client code |
| **C. Fast decider beside a planner** | OpenAI Decisions API "about 10x faster than the Responses API" `[Vendor]`; no milliseconds given | Returns probabilities, no accuracy figure found | Text and images in | Yes, OpenAI key |
| **D. Realtime or full-duplex model** | First tool call 2.21–6.01 s after speech on FDB-v3 `[Indep]` | Pass@1 0.41–0.60 `[Indep]` | About 1 frame/s, or sampled frames | Yes: GPT-Live, GPT-Realtime, Gemini Live |
| **E. Native speech + screen + action model** (Skydive-Neo) | 470 ms server time from end of turn to tool call, 888 ms on a Mac `[Author]` | 13 of 20 and 6 of 12 live scenarios `[Author]` | Yes, 720p | Weights announced, needs own GPUs |

**B, speculative cascade**
- Heartbeat Thinking starts a fresh "Thinker" call every 500 ms on the newest partial text, at most 2 at once, lets each finish, and stores results. At the end of speech a separate "Responder" gets the full sentence and the finished work, and unfinished jobs are cancelled. Thinker: Qwen3.6-35B-A3B. Responder: DeepSeek-V4-Flash `[Author]` — [arXiv 2610.26233](https://arxiv.org/abs/2610.26233)
- It covered 50.67% of needed calls early on FDB-v3, against 34.67% when each thought is cut at a chunk boundary `[Author]` — [same](https://arxiv.org/abs/2610.26233)
- It did not improve answers everywhere: 66.85% against 67.95% (SpeechFCEval) and 55.49% against 57.24% (AudioCRAG) `[Author]` — [same](https://arxiv.org/abs/2610.26233)
- LiveKit ships "preemptive generation" **on by default**, only for the language model, not for sentences over 10 s, at most 3 tries per turn — [LiveKit reference](https://docs.livekit.io/reference/agents/turn-handling-options.md)
- Pipecat holds the speculative reply back until the turn is confirmed, compares the final text with the early one, and ignores small differences by default — [Pipecat turn strategies](https://docs.pipecat.ai/api-reference/server/utilities/turn-management/user-turn-strategies.md)
- Voice-Light keeps a speculative reply when only case, punctuation, spaces or apostrophes change; any change of a word throws it away. Median 758 ms to first audio over 36 turns run by the author `[Author]` — [arXiv 2609.20995](https://arxiv.org/abs/2609.20995)

**C, fast decider**
- GPT-Live can call Decisions natively on `session.input_transcript.delta`, "while your user is still speaking". OpenAI's examples are cabin controls and an avatar's expression — [Decisions with voice](https://developers.openai.com/api/docs/guides/decisions-voice.md)
- Decisions returns a probability or a choice from a fixed set for text, images and JSON — [Decisions API](https://developers.openai.com/api/docs/guides/decisions.md). Our earlier notes list $0.10 per 1M input tokens and `gpt-6-luna` as the only model — `research/notes/04-cloud-models.md`
- The Qualcomm paper found its rule-based predictor the better trade on a phone, because a local model would seldom finish before the sentence ends `[Author]` — [arXiv 2610.07641](https://arxiv.org/abs/2610.07641)

**D, realtime models: FDB-v3, 100 real recordings with hesitation and corrections, April 2026** `[Indep]` (National Taiwan University and NVIDIA) — [arXiv 2604.04847](https://arxiv.org/abs/2604.04847)

| System | All right (Pass@1) | On self-corrections | First tool call s | Calls before the user finished | Interrupts user |
|---|---|---|---|---|---|
| GPT-Realtime (1.5) | 0.600 | 0.588 | 3.89 | 10.8% | 13.5% |
| Gemini Live 3.1 | 0.540 | 0.353 | 2.21 | 16.9% | 19.2% |
| Gemini Live 2.5 | 0.490 | 0.471 | 4.61 | 17.9% | 14.1% |
| Grok | 0.430 | 0.294 | 0.63 | **41.6%** | 25.5% |
| Ultravox 0.7 | 0.410 | 0.353 | 6.01 | 23.2% | 47.9% |
| Whisper → GPT-4o → TTS | 0.450 | **0.176** | 3.15 | not given | 33.0% |

- These are spring 2026 models. No FDB-v3 result for GPT-Live-1.2 or Gemini 4 Live was found. Their newer scores and prices are in `06-voice-stack.md`, section 5.
- On a sentence with two corrections, Gemini Live 3.1 and Grok called the tool more than 2 s before the end and got the arguments wrong `[Indep]` — [FDB-v3](https://arxiv.org/abs/2604.04847)

**D, what the public APIs allow (vendor documentation)**

| | GPT-Live-1.2 | Gemini 4 Live / Live 1 | Gemini Live Duplex 1 |
|---|---|---|---|
| Listens while tools run | Yes; speech and delegated work continue independently | Yes, calls are non-blocking by default | Yes |
| Screen | Video over WebRTC; frames are sampled and resized and it "may miss brief movements or misread small text" | 1 frame/s | 1 frame/s, up to 1280 px |
| Our own planner behind it | Yes, "client delegation" | Yes, as a function | Yes, as a function |
| Cancelling | Interrupting speech **leaves backend work running**; the app cancels | No cancellation event for non-blocking calls | No server-side tool cancellation; tools "may occasionally be delayed or skipped" |
| Price | $0.05/min, $0.07 with video, $0.02 standby; at least 15 s billed at start | see `06-voice-stack.md` | see `06-voice-stack.md` |
| State | In the API | In the API; audio plus video limited to 2 min unless extended | `v1beta`, "not intended for always-on applications" |

Sources: [GPT-Live-1.2](https://developers.openai.com/api/docs/models/gpt-live-1.2.md), [delegation](https://developers.openai.com/api/docs/guides/live-delegation.md), [WebRTC and video](https://developers.openai.com/api/docs/guides/voice-webrtc.md), [voice cost](https://developers.openai.com/api/docs/guides/voice-latency-cost.md), [Gemini Live tools](https://ai.google.dev/gemini-api/docs/live-api/tools.md.txt), [Gemini Live capabilities](https://aistudio.google.com/docs/live-api/capabilities), [Duplex 1](https://aistudio.google.com/docs/live-api/duplex)

- With "Responses delegation" GPT-Live can also drive OpenAI's own computer-use tool through a backend model such as `gpt-6-luna`; the app still executes the actions and checks permissions — [delegation](https://developers.openai.com/api/docs/guides/live-delegation.md)
- With client delegation the event holds **metadata, not the task text**. The app must build the request from the transcript — [delegation](https://developers.openai.com/api/docs/guides/live-delegation.md)
- OpenAI itself advises a "speculative lookup when enough information is available" while the user still talks — [delegation](https://developers.openai.com/api/docs/guides/live-delegation.md)
- Opensky, a public clone, measured Gemini 4 Live at 1.31 s median (0.91–1.58) from the end of the clip to the first action, 4 runs, small synthetic images. **In all eight runs the first action came after the clip had ended**, although screen and sound were streamed `[Author]` — [Opensky latency](https://raw.githubusercontent.com/saadkamal/opensky/HEAD/docs/latency.md)

**E, native models**
- Skydive-Neo (XPeng, Peking University and others, 22 Dec 2026) encodes the screen and the sound **during** speech but produces the tool call **after the end of turn**. A gate checks irreversible actions `[Author]` — [arXiv 2612.36607](https://arxiv.org/abs/2612.36607)
- Its model is 27B plus a 15B audio encoder; the 470 ms figure needs 2 GPUs. Its ASR-cascade comparison (about 2,230 ms) is marked as an **estimate**, not a measurement — [same](https://arxiv.org/abs/2612.36607)
- DuplexSLA puts tool calls on their own channel in 160 ms steps: 0.64 s delay against 2.77 s for ASR plus LLM, 900 cases, car and smart-home tools. Average accuracy was 85.56% against 91.33%; the text calls this "matched" `[Author]` — [arXiv 2605.20755](https://arxiv.org/abs/2605.20755)
- Thinking Machines' Interaction API has a waiting list and selected design partners (search result only) — [Inkling Interaction](https://thinkingmachines.ai/news/inkling-interaction/)

### Inferences
- FDB-v3 shows two separate failures. Waiting is slow; acting eagerly breaks corrections. None of the systems tested solves both, so the client needs its own rule for *when an action becomes final*.
- Streaming the screen and voice does not by itself make a model act early. Skydive-Neo and the Opensky runs both act after the end. The gain there is *prepared input*, and we can copy that in the client.

### Gaps
- No benchmark of acting during speech on a real desktop, for any public API.
- No published milliseconds for the Decisions API.
- Whether WebSocket steering, cache warming and Decisions work through the user's Vercel gateway key: not found, must be tried.

## How is it decided that partial speech is enough to act?

### Takeaway
Three separate questions are often mixed up: is the *text* stable, is the *meaning* complete, and will the person *change their mind*? Stability answers only the first. The published systems that stay safe answer the third by not letting an early action become final.

### Cited Findings

**Stability of text and arguments**
- One, two, three and four agreeing results gave 28.78, 16.86, 3.15 and 0.88% stale executions, with cancellation on. From two to three costs 0.40 s, from three to four 0.77 s `[Author]` — [arXiv 2610.14659](https://arxiv.org/abs/2610.14659)
- Agreement is counted on the parsed **argument**, not on the whole transcript, and only when a new recognition arrives — [same](https://arxiv.org/abs/2610.14659)
- Launching when recogniser confidence passed 0.95 gave 21.08% stale on synthetic speech and 73.00% on real speech `[Author]` — [same](https://arxiv.org/abs/2610.14659)

**When the meaning is settled**
- In 1,371 written questions, the right document could be found after a median of 14% of the words, for the 21.3% of questions where it could be found at all. The *top result* settled much later, at a median of 73%. In 20.9% it changed again after first being right. One author `[Author]` — [arXiv 2606.20113](https://arxiv.org/abs/2606.20113)
- What decides it is where the key name stands in the sentence, not how hard the question is — [same](https://arxiv.org/abs/2606.20113)
- Heartbeat started the right call before the end of speech in 73.3% of recordings when the information came early, 49.2% when it came late, and 70.6% after an explicit correction `[Author]` — [arXiv 2610.26233](https://arxiv.org/abs/2610.26233)

**End of turn**
- Deepgram Flux: `EagerEndOfTurn` starts work, `TurnResumed` cancels it, `EndOfTurn` commits, and the final text is guaranteed to match the eager one. Gain "hundreds of milliseconds", or "that last 100-200ms", for 50–70% more model calls `[Vendor]`. Threshold 0.3–0.9, off unless set — [eager end of turn](https://developers.deepgram.com/docs/flux/voice-agent-eager-eot), [configuration](https://developers.deepgram.com/docs/flux/configuration)
- ElevenLabs offers `turn_prediction` and an `eager_end_of_turn_threshold` — [ElevenLabs reference](https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime)
- LiveKit's benchmark, false cut-offs against dead air: see `06-voice-stack.md`, section 6.

**Corrections**
- About 10% of spontaneous utterances contain a self-repair (Nakatani and Hirschberg, citing older corpora; search result only) — [paper](https://www.cs.columbia.edu/%7Ejulia/files/jasa93.pdf)
- The best model on FDB-v3 handled 58.8% of self-corrections, the plain cascade 17.6% `[Indep]` — [arXiv 2604.04847](https://arxiv.org/abs/2604.04847)
- Even with the corrected request in hand, 4.0% of Heartbeat's answers used an outdated or wrong early result `[Author]` — [arXiv 2610.26233](https://arxiv.org/abs/2610.26233)

**Time saved and price of being wrong, side by side**

| Source | Saved | Wrong or wasted |
|---|---|---|
| Qualcomm, search only | 1.19 s median, 0.70 s mean | 5 wasted calls in the main test; 21 of 21 on adversarial sentences |
| RASSG, synthetic corrections | 5.00 s against waiting | 3.15% stale against 0.58% |
| RASSG, real speech | 12.8 s against waiting (long tools assumed) | 57% stale against 40% |
| Berkeley, cloud | 0.9 and 3.2 s | 0.6 and 1.7 points of accuracy |
| Heartbeat | 3.69 s against the fastest cascade `[calc]` | 4.0% of answers used stale or wrong work |
| Deepgram | "hundreds of ms" | 50–70% more calls |

**What we have today**
- `EarlyStart` opens an app only when three *different* partials agree on it **and** the sentence has gone on with "and" or "then". It takes one action per sentence — `Sources/OpenDiveSession/Speech.swift` `[code]`
- On "Open Notes and write a shopping list", Notes opened 312 ms before the end (median of 12) `[Own]` — `plan/PHASE-3.md`
- Of our own 40 test commands, **3** have the form that can trigger it (Notes, GitHub, System Settings) and **5** contain or are corrections `[calc]` — `eval/voice/commands.json`
- "Stop" and "wait" are recognised only at the **beginning** of a sentence. "Open Notes and, no wait, Mail" is not seen as a change of mind while it is being said — `Sources/OpenDiveVoice/Turn/SpokenControl.swift` `[code]`

### Inferences
- Use four tests before a visible early step: (1) same intent *and* same resolved target in 3 partials, (2) unchanged for at least 300 ms, (3) exactly one target on this Mac matches, (4) a boundary followed: "and", "then", a comma with a new verb, or a pause of 300 ms. The numbers 3 and 300 are starting values to tune, not proven ones. Until our regret rate is measured, keep today's stricter boundary ("and" or "then" only): after a mere pause, "open Notes" may still become "open Notes from last week".
- If 10% of sentences hold a repair and RASSG's rates carried over, unprotected early starts would hit about 5% of sentences and protected ones about 0.3% `[calc]`. Our own rate may differ widely.
- Treat a repair word anywhere as a cancel for held work: "no", "wait", "actually", "I mean", "sorry", "instead", "not that", "scratch that". Do not cancel when it is inside dictation.
- Never act early on a sentence that may be negated or conditional: "don't", "if", "when", "before you", "after", or a question.
- Short commands leave little time. Our first partial arrives 642 ms after the sound begins (median, `[Own]`, computed from `eval/results/voice-2026-12-26.jsonl`). For "Scroll down", nothing can be gained during speech. Fast handling after the key counts there.

### Gaps
- Repair rate in *commands to a computer*: not found.
- Share of commands that carry their first safe step in the first half: not found. It decides how much visible early action is worth, so measure it on our own logs or recordings.

## Which steps may start early, and how do others roll back?

### Takeaway
Published systems agree on the split: reading may be speculative, writing waits for the final words. No system was found that rolls back a real, shared desktop; the one that acts on it corrects forward. So the rule for a Mac is: hold rather than undo.

### Cited Findings
- Berkeley classifies tools by hand as safe or unsafe by side effects, and holds the unsafe ones `[Author]` — [arXiv 2605.13360](https://arxiv.org/abs/2605.13360)
- HybridSpec-CUA sets the border at **irreversible** rather than at "changes something". A weak model acts, a strong model reviews. Task score fell 2.24 points, speed rose 1.27x, strong-model tokens fell 87.8% on OSWorld 2.0. It corrects forward and assumes **no rollback**, since a live desktop has none `[Author]` — [arXiv 2612.00870](https://arxiv.org/abs/2612.00870)
- The same paper: click coordinates alone do not say what a control does, so they cannot show whether a click is irreversible — [same](https://arxiv.org/abs/2612.00870)
- AOSpec runs risky guesses in isolated copies of the environment and reuses a result only if both the action **and the state it started from** match. 9.1–22.0% less total time on Terminal-Bench `[Author]` — [arXiv 2608.00881](https://arxiv.org/abs/2608.00881)
- "Speculative Actions" (ICLR 2026) commits only when the guess matches: up to 55% of next actions guessed, up to 20% less time `[Author]` — [arXiv 2510.04371](https://arxiv.org/abs/2510.04371)
- MobileExplorer returns a phone to its earlier state after a wrong guess and reports 23% less time (search result only) — [arXiv 2605.26546](https://arxiv.org/abs/2605.26546)
- Heartbeat's authors show a case where a corrected search could not undo an earlier change to a shopping cart — [arXiv 2610.26233](https://arxiv.org/abs/2610.26233)
- OpenAI: steering "does not rewrite output already sent, undo earlier actions, or cancel tools that have already started" — [mid-turn steering](https://developers.openai.com/api/docs/guides/steering.md)

### Inferences

**Recommended classes for Open Dive.** This replaces the table in `06-voice-stack.md`, section 8.

| Class | Steps | May begin | If the person changes their mind |
|---|---|---|---|
| **0 Silent, local** | Screenshot, accessibility tree, list of apps and windows, resolving names, opening the connection | Key down | Throw away |
| **1 Silent, remote** | Cache warming, drafting a plan from partial text | Key down (warming); after the first stable clause (draft) | Cancel the request, drop its actions |
| **2 Visible, harmless** | Highlight the likely target; open or bring forward **one** app | After the four tests above | Leave it open and go on with the right one; do not close it |
| **3 Changes something** | Click, type, scroll, shortcut, open an address, switch tab | Only after the final words, through the normal gate | Was never sent |
| **4 Outward or final** | Send, delete, buy, submit, close with unsaved work, allow, sign in | Final words **plus** the existing approval | Was never sent |

- **Opening an address stays in class 3.** It sends data to a site, may sign out or trigger something, and a half-heard name may lead to a wrong domain.
- **Scrolling stays in class 3 for now.** It looks harmless, but it moves what the person is reading and what "the second one" means. It could move to class 2 once measured.
- Bringing an app forward takes the keyboard focus. Do it only if the person has not typed in the last 2 s and no text field with unsent text loses focus (proposed value).
- A draft made on one screen may be used only if the screen is still the same. `Proof` already is our rule for "same target", so drafts should pass it like any action.
- Speculation must never raise authority: a held draft goes through `TaskRunner`, `Gate` and policy as if it had just arrived, with the **final** words as the user text.

### Gaps
- No study of how annoying a wrongly opened app is. Count it as a regret in our own tests.

## How do agents keep acting while the person speaks again?

### Takeaway
There are three mechanisms: cancel and replan, add at the next safe point, and run tools independently of the talk. All leave the cancelling of real effects to the app. Open Dive already does the first. Missing are holding instead of cancelling, and telling a correction apart from an addition.

### Cited Findings
- **OpenAI steering**: over a WebSocket, `response.steer` queues words into a running response. The server finishes the current output item, then continues with the update. GPT-6 family only — [steering](https://developers.openai.com/api/docs/guides/steering.md)
- **OpenAI async tools**: `async: true` lets the model go on without waiting; the result is delivered later with the call's ID — [async tool calling](https://developers.openai.com/api/docs/guides/async-tool-calling.md)
- **Gemini Live**: a late result can be delivered as interrupt, when idle, or silent. This scheduling is **not** available on `gemini-4-live` with thinking set to low, medium or high — [Live tools](https://ai.google.dev/gemini-api/docs/live-api/tools.md.txt)
- **GPT-Live**: when a request changes, the app must update its task, ignore results of the old one, and confirm that a cancellation worked before saying so — [delegation](https://developers.openai.com/api/docs/guides/live-delegation.md)
- **Pipecat**: a running function is cancelled on interruption unless `cancel_on_interruption=False`, which makes it asynchronous — [function calling](https://docs.pipecat.ai/pipecat/learn/function-calling.md)
- **Berkeley**: calls carry IDs, so a new call with the same ID replaces the old one, and dependent calls fall with it — [arXiv 2605.13360](https://arxiv.org/abs/2605.13360)
- **Voice-Light**: on speech it first turns itself *down*, reversibly, and cancels only on stronger evidence such as "stop", a repair, or 900 ms of continued speech. Short "mm-hmm" sounds do not cancel — [arXiv 2609.20995](https://arxiv.org/abs/2609.20995)
- EchoChain: no realtime model tested passed more than 50% when interrupted mid-answer. The same tasks without interruption had 40.2% fewer failures `[Author]` — [arXiv 2604.16456](https://arxiv.org/abs/2604.16456)
- Updating a pending click from the newest screen instead of the old one raised success on a moving target from 0% to 100% without a faster model `[Author]` — [arXiv 2611.31522](https://arxiv.org/abs/2611.31522)
- **Ours**: `steer` adds the words, clears the counters, and cancels the running turn at once; the next turn looks again. This runs after the sentence is final — `Sources/OpenDiveCore/TaskRunner.swift` `[code]`. "Stop" and "wait" act on partials — `Sources/OpenDiveVoice/Turn/SpokenControl.swift` `[code]`

### Inferences
- **While the person speaks during a task:** let the current single step finish, then *hold* the next class 3 or 4 step. Go on reading and planning. Release when the words turn out to be small talk, replan when they are a correction. If nothing is understood within 1.5 s after the last sound, go on (proposed value).
- **Sort the finished words into five kinds:** stop or pause; replace ("no, the second one"); add ("and also..."); next task ("then open Mail"); not for us ("mm-hmm", talk to someone else). Only *replace* needs the current turn cancelled. The others can wait for the end of the turn, which keeps a good plan and its tokens.
- Do the sorting by rules first. Ask the planner in its next turn when the rules are unsure. A separate small-model call is an option for OpenAI keys (Decisions), not a requirement.
- Tell the model what already happened. After a correction it needs "done: opened Notes; not sent: typing", so that it corrects forward.

### Gaps
- No measurement found of how often a mid-task remark is a correction, an addition or small talk.

## What makes the first action quick?

### Takeaway
Model time dominates. For our app the order of gain is: draft during speech, execute the first action as soon as its block is complete (already done), keep the prompt prefix warm and unchanged, skip the model for commands with one meaning (already done). Streaming half-finished arguments brings almost nothing for clicks.

### Cited Findings

**Where our time goes** `[Own]`, 40 tasks × 3 runs, 2026-12-24, through OpenRouter — `eval/results/bakeoff-7dfc695-gate-*.md`

| Seconds, median / 95th | Haiku 5.5 | GPT-6 Luna | DeepSeek V4.1 Flash 1214 |
|---|---|---|---|
| Observe | 0.12 / 0.32 | 0.11 / 0.37 | 0.10 / 0.18 |
| **Model to first action** | **0.98 / 1.36** | **0.75 / 1.23** | **0.76 / 1.63** |
| Whole step | 1.84 / 3.39 | 1.42 / 3.13 | 1.41 / 2.47 |
| Input tokens from cache `[calc]` | 78% | 86% | 77% |
| Cost per model call `[calc]` | $0.00035 | $0.00015 | $0.00015 |

- Key up to final text: 111–119 ms in three runs, 354 ms in one `[Own]` — `plan/PHASE-3.md`. This is Apple's recogniser on a virtual M4 with a computer voice.
- "End of speech to first action 126 ms" in `plan/PHASE-3.md` was measured with a **pretend desktop and no model**, on a command that needs none — `Tests/OpenDiveAppTests/Voice/VoiceGateTests.swift` `[code]`. It is not the time of a normal request.

**Cache and connection**
- **Anthropic**: a request with `max_tokens: 0` writes the cache and returns without output. The mark must sit on the last *shared* block, with the same thinking and effort settings; automatic caching does not work for this. Minimum 512 tokens on Haiku 5.5. An entry exists only once the first response has started — [prompt caching](https://platform.claude.com/docs/en/build-with-claude/prompt-caching.md)
- **OpenAI**: in WebSocket mode `generate: false` prepares the state without output and returns an ID to continue from. Long tool chains of 20 or more calls ran "up to roughly 40%" faster over a WebSocket `[Vendor]` — [WebSocket mode](https://developers.openai.com/api/docs/guides/websocket-mode.md). Minimum 1,024 tokens for caching, writes cost 1.25x — [prompt caching](https://developers.openai.com/api/docs/guides/prompt-caching.md)
- **DeepSeek**: caching is automatic and "best effort". Two requests that share a beginning but differ at the end do not hit; the shared part is stored after that, so the **third** hits. Entries are also written where the user input ends — [context caching](https://api-docs.deepseek.com/guides/kv_cache)
- OpenAI's Ultrafast tier covers GPT-6.2 Astra and Sol, GPT-6 Astra and GPT-6.1 Sol, not Luna — [Ultrafast mode](https://developers.openai.com/api/docs/guides/ultrafast-mode.md)

**Streaming tool calls**
- Anthropic's `eager_input_streaming` sends arguments unbuffered and unchecked, so they may be incomplete JSON. The stated gain is for **large** arguments — [fine-grained tool streaming](https://platform.claude.com/docs/en/agents-and-tools/tool-use/fine-grained-tool-streaming.md)
- Our runner already carries out each action as it arrives, before the reply is over, and stops the rest when one fails — `Sources/OpenDiveCore/TaskRunner.swift` `[code]`

**Several steps per call, small models, prepared plans**
- UFO2 plans several steps per call and checks each control before acting: 51.5% fewer calls on OSWorld-W, up to 10% on WAA, similar success `[Author]` — [arXiv 2504.14603](https://arxiv.org/abs/2504.14603)
- With a prepared tree of "if this appears, do that", success in a 600 ms window rose from 0.50 to 0.79 with no wrong actions. It works when the possible actions can be listed beforehand `[Author]` — [arXiv 2607.28399](https://arxiv.org/abs/2607.28399)
- Speculating tool *results* saves little when thinking dominates: SWAN's authors put the share at a few percent of a whole episode on their benchmarks `[Author]` — [arXiv 2612.00940](https://arxiv.org/abs/2612.00940)

### Inferences

**Expected time from key up to first model-chosen action** `[calc]`, medians added, not measured as a chain

| | Haiku 5.5 | Luna | DeepSeek Flash |
|---|---|---|---|
| Today: text 0.12 + observe 0.10–0.12 + model + act 0.09 | about 1.3 s | about 1.1 s | about 1.1 s |
| Screen already read at key down | about 1.2 s | about 1.0 s | about 1.0 s |
| Draft begun 0.5 s before key up, text unchanged | about 0.7 s | about 0.5 s | about 0.5 s |
| Draft finished before key up, text unchanged | **about 0.2–0.3 s** | same | same |

(The act time is Haiku's 0.09 s, used for all three. The last row leaves final text, one fresh check of the screen, and the act.)

- The gain is capped by the time between the last meaningful word and the release of the key. Nobody has measured that for us. Log it first.
- **Drafts are cheap.** Three drafts per sentence cost about $0.0005–0.001 at the rates above. Rate limits matter more: the free gateway tier allowed five *transcription* requests a minute per model in our test (`eval/results/voice-2026-12-26.md`).
- **Prompt order.** Drafts repeat the same prefix with different last words. Put system, tools and screen first, and the words last. Today the request comes *before* the first screen in the history (`TaskRunner.run`, then `takeTurn` `[code]`), so each new partial breaks the cache before the picture. Test that the new order does not lower task success.
- For Anthropic, put an explicit mark after the screen block. Our current code marks the system text and uses the automatic mark at the end (`Sources/OpenDiveModels/AnthropicFormat.swift` `[code]`), which would be written anew for each draft.
- For DeepSeek, two warm-up requests may be needed before the third hits. Check `prompt_cache_hit_tokens`.
- Do not add `eager_input_streaming` for clicks. Consider it for long typed text only.

### Gaps
- Time saved by `max_tokens: 0`, `generate: false` or DeepSeek's cache at our prompt size of a few thousand tokens: no measurement found. It may be small.

## Which evaluation methods measure this honestly?

### Takeaway
Report speed and regret together, over **all** sentences, from the last sound. Many papers count only successful cases, start the clock elsewhere, or use speech from a computer.

### Cited Findings
- RASSG counts stale execution over all runs but delay only over each method's successful ones, and starts the clock at different points for different sets. The authors say delays compare only within one set — [arXiv 2610.14659](https://arxiv.org/abs/2610.14659)
- FDB-v3 splits delay into first word, first tool call and task done, counts calls before the end of speech separately, and conditions results on the kind of hesitation. Its tools answer instantly — [arXiv 2604.04847](https://arxiv.org/abs/2604.04847)
- Heartbeat's "4.37 s before the end" counts only recordings in which a correct call happened at all — [arXiv 2610.26233](https://arxiv.org/abs/2610.26233)
- DuplexSLA calls a tool call legal only from 1.0 s before the true moment to 3.0 s after the end — [arXiv 2605.20755](https://arxiv.org/abs/2605.20755)
- Talk2Agent has 1,755 human recordings of 351 OSWorld tasks and checks whether the *intentions* survive transcription. It correlates better with task success than word error rate, by 0.246 in Pearson's r on its command-line set `[Author]` — [arXiv 2609.38867](https://arxiv.org/abs/2609.38867)
- OpenAI advises timing each stage in the app, keeping recording, prompt and pacing fixed, and comparing median and 95th percentile — [voice agents](https://developers.openai.com/api/docs/guides/voice-agents.md)

### Inferences

**Metrics for Open Dive**

| Metric | Definition |
|---|---|
| **T-first** | Last voiced sound to the first *relevant, correct* effect seen. May be negative. Missing counts as infinite, so report the share too |
| **T-key** | The same from key up |
| **T-done** | Last voiced sound to task done, checked by code |
| **Regret rate** | Sentences with at least one early **visible** effect that the final sentence did not ask for, divided by **all** sentences |
| **Harm rate** | The same for class 3 and 4 effects. Must be zero |
| **Leak rate** | Actions posted after "stop" or after a repair word was recognised |
| **Draft hit rate** | Drafts used unchanged, divided by sentences with a draft |
| **Waste** | Extra tokens and dollars per sentence |
| **Correction success** | Sentences with a repair whose end state is right |

**Method**
1. Record once, replay in real time (20 ms frames) into the whole app, once with early work off and once on, same recording, model and screen. Compare in pairs.
2. At least a quarter of the sentences should be hard: corrections, negations, conditions, long pauses, "open Notes... no, Mail", talk to someone else. Report ordinary and hard sentences separately.
3. Score end states by code, as our gate does today.
4. Use people, not only macOS voices. A computer voice does not hesitate.
5. Sample size: to claim a regret rate under 1% with 95% confidence, 0 regrets in about 300 independent sentences are needed (rule of three) `[calc]`. 40 sentences cannot show it.

**Proposed gates** (engineering judgement)

| | Pass |
|---|---|
| Class 3 or 4 effect before the final words | 0, always |
| Regret rate, ordinary / hard sentences | ≤ 1% / ≤ 3% |
| Task success with early work on | Not lower than off, paired |
| T-key median, model-driven first step | ≤ 0.8 s, from about 1.1–1.3 s today `[calc]` |
| "Stop" to nothing more posted, 95th percentile | ≤ 300 ms |
| Extra cost per sentence | ≤ $0.002 |

### Gaps
- No public benchmark measures regretted *GUI* actions during speech. Skydive-Real-20 is the closest, with 20 scenarios run by its authors.

## Recommended state machine and data flow for the Mac client

### Takeaway
Separate three things that one loop does today: an **utterance record** that grows by numbered revisions, a **draft** that may think but not act, and the existing **runner** as the only place where anything happens. Commit when the final text agrees with the draft's text.

### Cited Findings
- The pattern "private until promoted, with a generation number, changes of punctuation allowed" is in use in Voice-Light and Pipecat — [arXiv 2609.20995](https://arxiv.org/abs/2609.20995), [Pipecat](https://docs.pipecat.ai/api-reference/server/utilities/turn-management/user-turn-strategies.md)
- Letting a draft finish instead of cutting it at every partial raised early coverage from 34.67% to 50.67% `[Author]` — [arXiv 2610.26233](https://arxiv.org/abs/2610.26233)
- Holding writes until final words and a commit point: [arXiv 2605.13360](https://arxiv.org/abs/2605.13360)
- Reusing a result only when action **and** starting state match: [arXiv 2608.00881](https://arxiv.org/abs/2608.00881)

### Inferences (the design)

**Data flow**

```
key down / speech start
   |-- microphone -> local streaming STT -> partials --+
   |-- screenshot + accessibility tree (class 0)       |
   |-- connection open, cache warmed (class 1)         v
   |                                         UtteranceLedger
   |                                   revision n: text, stable part, time
   |                                         |
   |        +--------------------------------+------------------+
   |        v                                v                  v
   |   SpokenControl                    IntentReader        Drafter
   |   stop / wait / repair             rules + app index   planner call on revision n,
   |   (now anywhere in sentence)       class 2 step        actions go into a HELD list
   |        |                                |                  |
   |        v                                v                  |
   |   cancel held work            four tests -> open app       |
   |                                         |                  |
key up -> final text --------------> CommitGate <---------------+
                                             |
        same meaning + same screen? yes: hand the held actions over / no: new call
                                             v
                     TaskRunner -> Gate -> policy -> Proof -> InputPoster
```

**States of one utterance**

| State | Enters when | Does | Leaves when |
|---|---|---|---|
| `idle` | - | Keeps the connection open | Key down |
| `priming` | Key down | Screen, app index, cache warming | First partial |
| `hearing` | Partial arrives | Adds a revision, reads intent, watches for repair words | Clause stable → `drafting`; key up → `closing` |
| `drafting` | A clause with verb and object is stable for 300 ms | One planner call on that revision. At most one more may start when the meaning changes, and at most 3 per sentence | New meaning: mark old draft stale. Repair word: drop all → `hearing` |
| `closing` | Key up or end of turn | Waits for the final text (at most 5 s, as today) | Final text → `committing`; none → `idle`, nothing done |
| `committing` | Final text | Compare; check the screen; promote or drop | Promoted or fresh call → `acting` |
| `acting` | Runner has a task | Normal loop. The microphone may open again | New speech → `overlapping`; done → `idle` |
| `overlapping` | Speech during a task | Current step ends, next class 3/4 step is held, reading goes on | Sorted into stop, replace, add, next, not for us |

**When a draft may be promoted**
1. The final text equals the draft's text after removing case, punctuation and politeness. **If words were added, do not promote the whole draft.** "Open Notes" and "Open Notes and delete the first one" need different plans. An added clause means a new call.
2. No repair word came after the draft's revision.
3. A fresh look shows the same screen, and `Proof` accepts each target.
4. The policy judges with the **final** words as user text.
5. The draft's number is still the newest. Results with an older number are dropped, whenever they arrive.

**Choices that differ from the papers**
- *One draft at a time, not every 500 ms.* Our sentences are short, and rate limits are the scarce thing.
- *The draft is the normal planner with the normal prompt*, not a second small model. Then a hit costs no accuracy, because it is the same call sent earlier. A fast/slow pair is worth trying only if the hit rate is poor.
- *No new "fast model" for class 2.* `InstantCommand` and the app index decide locally in no noticeable time.

**What differs per model**

| | Haiku 5.5 | GPT-6 Luna | DeepSeek V4.1 Flash |
|---|---|---|---|
| Warm up | `max_tokens: 0`, mark after the screen | WebSocket, `generate: false` | Ordinary short request; a hit may need the third call |
| Cancel a draft | Close the stream | Close or drop the response | Close the stream |
| Correct during a task | Cancel and call again (today's `steer`) | The same, or `response.steer` over WebSocket | Cancel and call again |
| Quick yes/no reader | - | Decisions API as an option | - |
| Through a gateway | Assume none of these extras until tried | same | same |

**What a realtime model would add, as an option**
- *Adds:* understanding of tone and pauses without a transcript, spoken replies while work runs, natural interruption, and remarks sorted by the model.
- *Does not add:* sharp sight (sampled frames or 1 frame/s), safe early action, or cancellation of our tools.
- *Shape:* GPT-Live-1.2 with **client delegation**, or Gemini Live with one function `run_task`. It listens and talks. The local STT, ledger, gate and planner stay as they are, and the delegation event is treated as one more hint that a clause is ready. ADR-0005 already requires that its instruction agree with what this Mac heard.
- *Costs:* $0.05/min on top of the planner for GPT-Live, or $3.00 per hour of open conversation `[calc]`.
- Leave it out of the first version of phase 3B. Nothing found shows that it reduces wrong actions.

**Order of work, by gain for risk**
1. Log per sentence: first partial, last change of text, last sound, key up, final text, first model action, first effect. Without this no gain can be shown.
2. Look at the screen and warm the connection at key down.
3. Repair words anywhere in the sentence; hold the next step while the person speaks during a task.
4. Held drafts, first in **shadow mode**: make the draft, never use it, and count how often it would have been right.
5. Promote drafts when shadow mode shows a hit rate worth the cost and no harm.
6. Widen class 2 beyond opening one app only if the measured regret rate allows it.
7. Realtime front end as a separate switch.

**Privacy.** A draft sends words the person may not finish or may take back. Today nothing leaves the Mac before the sentence is over (`NoModel` in `Sources/OpenDiveSession/Speech.swift` `[code]`), and a sentence that ends unfinished is dropped. Drafting changes that promise, and warming the cache with the screen sends a picture before any request exists. It needs a line in the consent text and a switch. Warming with only system text and tools does not have this problem.

### Gaps
- Whether a held draft lowers perceived waiting as much as an early visible step: no user study found.
- The hit rate of drafts on short Mac commands is unknown. If people release the key right after the last word, most drafts will not have finished. Shadow mode will show it.
- The state machine is a design, not something tested here.

## Not found, in one place

### Takeaway
The evidence for speculative *reading* is fair. For acting on a graphical desktop during speech there is almost none.

### Cited Findings
- The closest open work, Skydive-Neo, acts after the end of the turn and reports 12 and 20 scripted scenarios by its own authors — [arXiv 2612.36607](https://arxiv.org/abs/2612.36607)

### Gaps
- Independent replication of RASSG, Heartbeat, the Qualcomm or the Berkeley results.
- A desktop benchmark with a regret rate.
- Repair rate in spoken computer commands.
- GPT-Live-1.2 or Gemini 4 Live on self-corrections (FDB-v3).
- Latency gain of cache warming at our prompt size, and which of these features pass through the gateways we use.
