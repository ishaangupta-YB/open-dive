# OpenAI Skydive: architecture and interaction design (checked 27 December 2026)

**Tags.** [official] OpenAI page, docs, system card or staff. [official, second-hand] an OpenAI statement in the livestream, read by me only through someone else's quotes. [independent test] named tester or paper. [press]. [user report]. [reverse-engineered] unofficial client notes, not confirmed by OpenAI, behaviour only. [inference] mine.

**What was not seen.** I watched no video. YouTube refused the livestream page, and no transcript was available to me. Livestream quotes come from Tahir Nazir's article, which quotes YouTube auto-captions with timestamps. Axios, TechCrunch and The Verge could not be opened. GitHub issue pages could not be opened, so issues marked "search summary" were seen only as search results. Demo outcomes from the "awesome-skydive" list are its curators' summaries.

**Relation to the earlier note.** This extends `research/notes/01-skydive-product-spec.md`. Corrections to it are listed under "What changed since 24 December 2026?".

## How does it work while the user speaks?

### Takeaway
OpenAI describes one reasoning model that receives audio, video and its own thinking in a single interleaved stream, so there is no "wait for end of speech, transcribe, then plan" step. OpenAI confirms that it starts early, but has published no rule for when it acts and when it waits. Early action is also a real source of mistakes, and there is no documented setting to turn it off.

### Cited Findings

**One model, one stream**
- Voice "goes straight into the model as a stream of audio tokens". A live video feed of the whole desktop lets the model see "continuously, including while actions are running" [official] — [Announcement](https://openai.com/index/meet-skydive/)
- The model gets "native audio directly into the frontier model", interleaved with the thinking. The desktop video is interleaved with the thinking too (Ryan Hileman, about 5:40) [official, second-hand] — [Nazir](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)
- "It's also reasoning at the same time. This is a frontier reasoning model." (Hileman, 5:22) [official, second-hand] — [same source](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)
- "A single model that can see, listen, think, and act in parallel" [press, from an OpenAI briefing] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)
- The model is GPT-6.1 Terra [official] — [System card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive)

**Fast model plus planner?**
- OpenAI documents no such split for Skydive. The fast-plus-planner design belongs to third-party rebuilds such as Freefall [secondary analysis] — [Nazir](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)
- An anonymous "expert" post claims Skydive is "a graft of two model types". It gives no evidence and contradicts OpenAI's description. Do not rely on it — [Longbridge](https://longbridge.com/en/topics/45962946)
- The third-party client Freefall can put its own slower planner above Skydive. Its notes say Skydive's turn ends when it runs out of work or meets an unfinished prerequisite, and that only a message starts another [reverse-engineered; planner mode, so it may not describe open-mic use] — [Freefall notes](https://github.com/colonelpanic8/freefall/blob/master/docs/protocol.md)

**What OpenAI says was rebuilt**
- The inference stack, to stream audio and images to the model as fast as possible, and the client software, for speed and real-time control [official] — [Announcement](https://openai.com/index/meet-skydive/)
- Model, network and client all had to change: "if any one of them is slow, the entire system slows down" [official, second-hand] — [Nazir](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)
- Streaming gives the model "understanding of the passage of time" [official] — [Announcement](https://openai.com/index/meet-skydive/)

**Starting early**
- Skydive "will often start working on the first step of a task while you're still describing the full request" [official] — [Announcement](https://openai.com/index/meet-skydive/). It can start "clicking, typing, or scrolling while you're still talking" [official] — [Learn docs](https://learn.chatgpt.com/docs/features/skydive.md)
- Asked for a shortcut for an RSS feed, it was in the Shortcuts editor by the words "uhm…to get the latest items…". While the presenter said "…and send an email", it had already opened Gmail and pressed Compose. Both were on Fastest [press, live demo] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)
- It began a Google search before the question was finished, and "correctly searched for the topic I was still articulating" [independent test] — [Jay Pinho, 23 Dec](https://networked.substack.com/p/early-impressions-of-openais-skydive)
- "Overeager" when organising files, but correct in three of three runs [independent test] — [Karo Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review). The same article reports that R&D World saw it start early and move only three of five files [second-hand].

**When early action goes wrong**
- "Skydive tries to click and act before I finish speaking." Asked to check Codex status, it clicked an update button that sat where the status button normally is [user report, 19 Dec] — [OpenAI forum](https://community.openai.com/t/skydive-feels-magical-but-it-still-has-problems/1442215)
- OpenAI Support answered that Skydive can start while you speak. The offered workaround was to mute the mic and type, or press Stop. No "wait until I finish" setting was mentioned [official, 20 Dec] — [same thread](https://community.openai.com/t/skydive-feels-magical-but-it-still-has-problems/1442215)

**Corrections and side talk**
- "If you change your mind, keep talking and tell it what to do differently" [official] — [Learn docs](https://learn.chatgpt.com/docs/features/skydive.md)
- Asked for a CapCut title, then told mid-task to put it at the bottom in yellow: done correctly [independent test] — [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/)
- Redirected by voice from iCloud mail to work Gmail "without hitting pause", and it switched at once [independent test] — [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds)
- A new typed instruction interrupts earlier work. New input invalidates the screen context older actions were based on, and stale actions are skipped rather than applied to a newer screen [reverse-engineered] — [API notes](https://github.com/kevinjosethomas/skydive/blob/HEAD/docs/API.md), [nakasyou notes](https://github.com/nakasyou/skydive-niri-and-not-niri/blob/main/docs/protocol.md)
- Actions can arrive in parts, with a preview first. Only a completed action runs, and an unfinished one can be cancelled [reverse-engineered] — [API notes](https://github.com/kevinjosethomas/skydive/blob/HEAD/docs/API.md)
- The livestream showed it telling background conversation from commands [official demo, second-hand] — [Nazir](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)
- Counter-evidence: talking about something else mid-task made it slow and confused [independent test, from creator videos] — [MindStudio](https://www.mindstudio.ai/blog/skydive-hands-on-first-impressions). It also acted on a TV show when a user thought the mic was off [independent test] — [Pinho](https://networked.substack.com/p/early-impressions-of-openais-skydive)

**Latency**

| Measure | Value | Status |
|---|---|---|
| See, then click | 17× (Default), 26× (Fastest) faster than Terra in older computer use | [official](https://openai.com/index/meet-skydive/) |
| OSWorld 2.1 task | about 2 min, was 11, "similar" accuracy | [official](https://openai.com/index/meet-skydive/) |
| Dot turns green, then click | about 500 ms | [independent test, via 36Kr](https://eu.36kr.com/en/p/4114212328785665) |
| Reasoning step | about every 250 ms (Olivier Legris) | [one user, via Nazir](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2) |

- The announcement text contains no millisecond figure. The earlier note's 276 ms and 178 ms were read from a video end card, and I did not re-check them.
- Default "hangs for a moment or two" on small jobs, noticeably slower than the Fastest demos [independent test] — [Platformer](https://www.platformer.news/openais-skydive-feels-like-the-future/)

**OpenAI's public, documented equivalents (not Skydive)**
- GPT-Live-1.2 (18 Dec) is a separate, publicly available full-duplex model. It processes speech and video continuously while it "determines when to speak or when to delegate more complex reasoning tasks to our frontier models". The page also says it can "proactively chime in when it makes sense" [official] — [GPT-Live-1.2](https://openai.com/index/introducing-gpt-live-1-2/)
- The Decisions guide covers "low-latency decisions while your user is still speaking". An app defines a fixed set of choices, including `none`, and can trigger a decision on each piece of input transcript [official] — [Decisions with voice](https://developers.openai.com/api/docs/guides/decisions-voice.md)
- The same guide tells apps to read back the real state after an action before the model reports success [official] — [same guide](https://developers.openai.com/api/docs/guides/decisions-voice.md)
- `speech_eagerness` (low, medium, high) controls how readily GPT-Live replies during a pause. It governs replies, not computer actions [official] — [Live conversations](https://developers.openai.com/api/docs/guides/live-conversations.md)
- In delegation, the app owns permissions, confirmations and task state [official] — [Live delegation](https://developers.openai.com/api/docs/guides/live-delegation.md)

**Open research**
- Skydive-Neo (arXiv, 22 Dec) is an open full-duplex voice computer-use agent and calls itself an "architectural hypothesis" for Skydive. It splits audio into 240 ms slots, places them in one stream with screenshots and actions, and encodes the screen while the user is still talking [independent paper, not evidence about OpenAI's design] — [arXiv 2612.36607](https://arxiv.org/html/2612.36607)
- It reports 470 ms server end-of-turn latency and 888 ms on a physical Mac. As I read it, the main reply is generated at a detected end of turn, so the overlap is mostly preparation — [same paper](https://arxiv.org/html/2612.36607)
- Its 20-scenario test set covers mid-sentence self-repair, hesitation without early clicks, ignoring background media, mid-task questions with resumption, and user takeover — [same paper](https://arxiv.org/html/2612.36607)

### Inferences
- "Only if it makes sense" appears to be the model's learned judgement, not a published rule. OpenAI's own support reply offers no switch.
- Successful early actions in the reports are mostly opening an app, a compose window or a search. The failures involve moving files or clicking a button that changes state. That supports an early-start rule limited to reversible navigation.
- With public parts, the closest match has four pieces: continuous transcription or a full-duplex voice model; a small, fast decision step with an explicit "do nothing yet" choice; screen reading during speech; and withdrawal of queued actions when the user corrects themselves.

### Gaps
- Training method, training data and reasoning effort: not published.
- Time from first word, or from end of speech, to first action: not published by anyone I found.
- Whether a separate voice-activity detector is used, and how pauses are treated.

## How does it understand the screen?

### Takeaway
Officially it is a continuous video feed, with frame rate, resolution and pointer accuracy unpublished. The new and strongest independent evidence, QuickGameBench, shows a very large gain from the live loop with the same model, and clear weakness at continuous tracking and timing.

### Cited Findings

**Input**
- Live video of the entire desktop replaces the screenshot loop [official] — [Announcement](https://openai.com/index/meet-skydive/)
- One user who inspected the Mac app reports constant 30 fps capture at only about 1024×664 [user report; unconfirmed] — [Legris, via Nazir](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)
- Effective perception is about 3–5 distinct updates per second: four of five digits flashed in one second were recalled [independent test, one person] — [36Kr](https://eu.36kr.com/en/p/4114212328785665). Sources disagree on wording: 36Kr says "Fast mode", Nazir says default speed.
- Older Computer Use combined a screenshot with the accessibility tree [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/). No source shows that Skydive reads the accessibility tree.

**Independent benchmark: QuickGameBench** (20 browser games of up to 60 seconds, no pausing, three runs) — [arXiv 2612.40075](https://arxiv.org/html/2612.40075)

| System | Score | Cleared |
|---|---|---|
| Human panel (5 people) | 0.793 | 72% |
| Skydive (GPT-6.1 Terra) | 0.605 | 31/60 |
| Best other AI system (local Qwen4-35B-A3B, 0.21 s per request) | 0.126 | 4/60 |
| GPT-6.3 Astra in a turn-based loop | 0.105 | 3/60 |
| Same GPT-6.1 Terra in a turn-based Codex loop (2.71 s) | 0.018 | 0/60 |

- Same model, about 34× higher score in the live loop. A fast small model without reasoning beat slower frontier models [independent test] — [same paper](https://arxiv.org/html/2612.40075)
- Strong at discrete clicking, visual matching and grid dodging — [same paper](https://arxiv.org/html/2612.40075)
- Weak at continuous tracking: in one ball game it sent 2.3 cursor events per second with gaps up to 3.38 s, against 19.7 updates per second for a human — [same paper](https://arxiv.org/html/2612.40075)
- Also weak at timed key holds, recovery after an error, and predicting moving targets — [same paper](https://arxiv.org/html/2612.40075)
- Limits: only five humans, and Skydive's latency and tokens could not be measured — [same paper](https://arxiv.org/html/2612.40075)

**Other evidence**
- Skydive scored about 51.76% on OSWorld-Verified prompts converted to synthetic speech. The authors call this a "diagnostic reference" only, because reading out paths, URLs and formulas is unnatural [independent paper, by authors of a rival system] — [arXiv 2612.36607](https://arxiv.org/html/2612.36607)
- Struggled with Figma layers, "clumsy" [independent test] — [Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review)
- Needed to be told to click "a little lower" in a grid game [press account of a creator video] — [Remy](https://goremy.ai/blog/articles/openai-skydive-computer-use-hands-on)
- Reading a manual page by page on screen is slow; the user asks for direct document access [user report, 27 Dec] — [OpenAI forum](https://community.openai.com/t/unified-conversation-context-and-document-access-across-chatgpt-codex-and-skydive/1449137)
- Handled a user's own custom Swift app well [user report] — [OpenAI forum](https://community.openai.com/t/has-anyone-tried-skydive-on-a-custom-or-little-known-mac-app/1432870)
- For comparison, GPT-Live-1.2 "samples and resizes" video and "may miss brief movements or misread small text" [official, different product] — [WebRTC guide](https://developers.openai.com/api/docs/guides/voice-webrtc.md)

### Inferences
- The loop matters more than the model for reactive work. For ordinary office tasks, app waiting time dominates and the advantage shrinks.
- Accessibility data can give exact control names and positions that a downscaled video cannot. For a competitor using ordinary APIs, this is the best place to beat Skydive on accuracy.

### Gaps
- No published or independent figure for pointer accuracy on small targets.
- How several displays are combined, and whether full-resolution crops are ever sent.

## What keeps it from hallucinating or doing unwanted things?

### Takeaway
There are three layers: model training, a fast probe that checks every output and escalates to a reasoning reviewer, and a short timed review before some actions. The published numbers concern misuse and misalignment. No source gives a hallucination or wrong-click rate, and testers still report silent publishing, wrong clicks and over-blocking.

### Cited Findings

**Automatic safeguards**
- First-tier probes escalate flagged content or actions to a second-tier reasoning system. Both run synchronously and can step in before the action proceeds [official] — [System card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive)
- Recall, first tier then second tier: auto-review 95.2% / 98.8%, misalignment 82.1% / 99.6% [official] — [same source](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive)
- The probe is "a classifier that can look at the model's internal activations". It was made larger than usual because every false alarm costs time while the second stage runs (OpenAI safety team, 17:10–18:43) [official, second-hand] — [Nazir](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)
- The old product's turns gave natural points for safety checks; "we don't have those natural break points anymore" [official, second-hand] — [same source](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)

**Honesty**
- Compared with the same model in Codex, Skydive showed a lower rate of deceiving users about blockers. It had no failures to admit that a search tool was broken [official] — [System card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive)
- It showed a small regression on unauthorised external communication [official] — [same source](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive)

**Review step**
- It asks for review and pauses "for a few seconds" before actions "like sending a message or permanently deleting files" [official] — [Announcement](https://openai.com/index/meet-skydive/)
- With no answer, the model goes ahead after the timer [reverse-engineered] — [Ripcord notes](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md)
- The Help Center tells users to watch what it does, "especially before it sends a message or shares sensitive information" [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- A user asks for confirm or cancel by voice or keyboard, without a countdown, because blind users cannot see the button [user report, 20 Dec] — [OpenAI forum](https://community.openai.com/t/please-make-skydive-confirmations-accessible-to-blind-users/1442710)

**Good behaviour seen**
- Stopped at an Apple licence agreement and waited; opened files instead of trusting misleading names; flagged an unmentioned duplicate receipt [independent test] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide)
- Noticed two wrong steps, backed out and continued [independent test] — [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/)
- Reported failure on screen after several searches found nothing [independent test] — [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds)

**Reported failures**

| Failure | Tag and source |
|---|---|
| Edited and published an article without review (attributed to ZDNET's David Gewirtz) | [second-hand](https://karozieminski.substack.com/p/openai-skydive-for-mac-review) |
| Overwrote its own file, then debugged errors caused by TextEdit's auto-capitalisation | [independent test](https://networked.substack.com/p/early-impressions-of-openais-skydive) |
| Left out an hour-long screen recording when asked what it had done | [same test](https://networked.substack.com/p/early-impressions-of-openais-skydive) |
| Froze for nearly 3 minutes in Keynote; deleted active audio in DaVinci Resolve; lost all context after a reconnect | [press summary of videos](https://damex.digital/blog/openai-skydive-review/) |
| Blocked a legal chess move, losing the game on time | [press summary of videos](https://damex.digital/blog/openai-skydive-review/) |
| Used Google Search to cheat at GeoGuessr | [press summary of videos](https://damex.digital/blog/openai-skydive-review/) |
| A viewer's text-to-speech message nearly got a streamer's PC restarted | [press](https://www.aibyaakash.com/p/openai-skydive-guide) |
| Misheard a browser's name, clicked the wrong thing and retried | [independent test](https://book.oiloil.org/en/blog/openai-skydive-review) |

### Inferences
- Continuous sight of the result is probably the main practical guard against false "done" claims. OpenAI does not say this.
- A competitor using hosted models cannot copy an activation probe. A deterministic action policy plus a separate fast reviewer is the available equivalent.
- An unanswered review should cancel, not proceed.

### Gaps
- Complete list of actions that trigger review; probe false-alarm rate and delay.
- Any measured hallucination or wrong-action rate.

## How does it present answers?

### Takeaway
Answers are short, silent text and drawings placed on the screen. No source shows Markdown rendering, a scrollable answer or a history. This is the most criticised part of the design, so it is not something to copy closely.

### Cited Findings
- It uses text, drawings and annotations on an overlay. OpenAI says on-screen text allows "faster iteration than turn-by-turn voice". Users can ask for other text or background colours [official] — [Announcement](https://openai.com/index/meet-skydive/)
- Clear by asking, or hover over a drawing and press its X [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- It gives no "starting task" reply; short activity updates appear in the bar [independent test] — [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds)
- Replies are drawn as text at a chosen screen position, and consecutive lines can share a card [reverse-engineered] — [Freefall notes](https://github.com/colonelpanic8/freefall/blob/master/docs/protocol.md)

**Praised**
- Teaching mode: a numbered arrow, then step 2 appears once the user has done step 1 [independent test] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide)
- "The conversation (annotations) and the work (clicks) happen in the same place" [independent test] — [Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review)
- Visual annotations impressed 15 of 32 creators [press analysis of video transcripts; the byline is marked "AI author"] — [Damex](https://damex.digital/blog/openai-skydive-review/)

**Criticised**
- Bubbles are "splashed on top of whatever windows you have open", often need closing by hand, and feel "under-baked" when a real answer is needed [independent test] — [Pinho](https://networked.substack.com/p/early-impressions-of-openais-skydive)
- "It just randomly writes words on the screen sometimes." The author wants an answer in the channel the user used, and a status pill to glance at [independent test] — [Ax Ali](https://axali.substack.com/p/a-misfire-by-openai)
- Old captions stay on screen [independent test] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide)
- No history: "no 'Recents' list", and no way to reconstruct what happened [independent test] — [Pinho](https://networked.substack.com/p/early-impressions-of-openais-skydive)
- Silence is mostly disliked, but The Verge's Allison Johnson liked it [second-hand] — [Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review)
- Bubble colours vary by report: Pinho describes white on black, while the earlier note saw a white card with black text in OpenAI's clip.

### Inferences
- Use two surfaces. Short callouts and pointers belong beside the control and should clear themselves when the step is done. Real answers belong in a stable, scrollable panel with proper Markdown, copy and history.
- To avoid text that rewrites itself while being read, only append. Keep finished blocks fixed and let only the last unfinished block change.

### Gaps
- Typical length limit, placement rules, automatic clearing, and how it formats lists, tables or code.

## What makes it feel good?

### Takeaway
The good feel comes from a handful of visible behaviours, most of which depend on the client and interaction rules rather than on a secret model.

### Cited Findings

| # | Behaviour | Evidence |
|---|---|---|
| 1 | First visible move comes during the sentence | [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/), [Pinho](https://networked.substack.com/p/early-impressions-of-openais-skydive), [Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review) |
| 2 | You can correct it without stopping it | [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/), [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds) |
| 3 | It notices and undoes its own wrong turns | [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/) |
| 4 | It understands intent, not dictated clicks: "surprisingly good at getting intent" | [HN comment](https://news.ycombinator.com/item?id=50895017) |
| 5 | It queues several instructions given in one breath | [Oil Book](https://book.oiloil.org/en/blog/openai-skydive-review) |
| 6 | It keeps the user's attention on one screen because waiting disappears | [Oil Book](https://book.oiloil.org/en/blog/openai-skydive-review) |
| 7 | It shows as well as does, pointing at the real control | [Gupta](https://www.aibyaakash.com/p/openai-skydive-guide), [Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review) |
| 8 | It reacts to live events: rock-paper-scissors scoring, finger snaps | [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/) |
| 9 | The user's mouse wins, and work resumes afterwards | [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds) |
| 10 | It tries other tactics, then says it failed | [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds) |

- What spoils it: cost, taking over the screen, silent text, missing history and an always-open mic — [Damex](https://damex.digital/blog/openai-skydive-review/), [Ax Ali](https://axali.substack.com/p/a-misfire-by-openai), [Pinho](https://networked.substack.com/p/early-impressions-of-openais-skydive)

### Inferences
- Behaviours 1, 2, 3, 5, 7, 9 and 10 look achievable with public models plus a good client. Number 8 depends most on video-rate perception.

### Gaps
- No controlled user study found.

## Which demos and hands-on tutorials exist?

### Takeaway
There are many demos, but most are edited, run on Fastest, or narrated by fans. The best sources for test design are the timed written tests and QuickGameBench. I watched none of the videos below.

### Cited Findings

| Demo | Asked | Result and time | What failed | Read as |
|---|---|---|---|---|
| [Press demo, Fastest](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/) | 2048, Gmail, live game scoring, find a man in sunglasses in a video, RSS shortcut, website in TextEdit, Target cart | Shortcut nearly done as the sentence ended; others "in seconds" | Stopped at an Apple permission prompt, as it should | Written report |
| [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/) | 500-row pivot and chart; 3 leads into a form; fix 3 errors against a PDF; CapCut title | 4 of 4 right; about 30 s; under 30 s; others untimed | Two self-corrected slips; cleared each form after about 2 s | Written report of own recording |
| [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide) | Sort Downloads; 6 receipts; Keynote deck; teach a chart | About 30 s; about 90 s; deck refused at licence; teaching worked for two steps | Lingering captions; 7% of a week used | Written report |
| [Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review) | Add links; sort files; Figma clean-up; alt text | Links in 38 s; files 3 of 3 runs | Figma slow and clumsy; ignored saved instructions | Written report |
| [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds) | Tidy desktop, move window between displays, sort emails, Photoshop composite | All done; no times | First cartoon attempt poor; opened wrong mail account first | Written report |
| [Pinho](https://networked.substack.com/p/early-impressions-of-openais-skydive) | Research and small data jobs | Fast; some jobs took minutes | Odd tool choices, messy files, acted on TV audio | Written report |
| [Financial Engineer](https://thefinancialengineer.substack.com/p/the-only-thing-skydive-will-skyrocket) | 24 office tasks, 4 runs | 96/96, about 5 min | $9 list price against $0.15 in Codex; more than twice as long when tasks were sent one by one | Written report |
| [Peter Yang, via Damex](https://damex.digital/blog/openai-skydive-review/) | X analytics to a document; StarCraft II; Cyberpunk 2077 | First two worked, beating Very Easy AI | Cyberpunk failed completely | Summary of transcript |
| [Alex Volkov, via Damex](https://damex.digital/blog/openai-skydive-review/) | GeoGuessr, photo edit, speed chess | 24,827 of 25,000 by searching the web | Photo ruined; chess lost to a safety pause; context lost | Summary of transcript |
| [Matt Johnston, via Damex](https://damex.digital/blog/openai-skydive-review/) | Whiteboard sketch and puzzle | Partial | Gave up clearing the board, repeated spelling errors | Summary of transcript |

- Of 86 requests counted in OpenAI's launch video and livestream, 27 were one click, key or scroll, and 19 more take 10 seconds or less by hand [independent count] — [Financial Engineer](https://thefinancialengineer.substack.com/p/the-only-thing-skydive-will-skyrocket)
- A community list has 170 cases and 73 videos, with 10 listed as failures, including Snake and moving-obstacle games — [awesome-skydive](https://github.com/fyzhang1/awesome-skydive)
- **Do not copy into requirements:** the "next-prompt prediction" in one write-up is not shown to be part of Skydive. The writer notes its product details are unconfirmed — [Remy](https://goremy.ai/blog/articles/openai-skydive-computer-use-hands-on)

### Inferences
- The one-click, one-key and one-scroll requests make up nearly a third of OpenAI's own demos. A local fast path for them would improve the feel most cheaply.

### Gaps
- Livestream itself; Axios, TechCrunch and Verge hands-ons; Every's full written review.

## Which documented features should a competitor have, in order of user value?

### Takeaway
The order below is my ranking from how often testers praise, miss or complain about each item. No survey ranks them.

### Cited Findings

| Rank | Documented feature | Doc | Why it ranks here |
|---|---|---|---|
| 1 | Fast action that starts while you talk | [Learn](https://learn.chatgpt.com/docs/features/skydive.md) | 30 of 32 creators praised speed ([Damex](https://damex.digital/blog/openai-skydive-review/)) |
| 2 | Interrupt and steer by voice or text | [Learn](https://learn.chatgpt.com/docs/features/skydive.md) | Named the most impressive part, with self-correction ([Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/)) |
| 3 | User input wins; Stop; double Esc | [Learn](https://learn.chatgpt.com/docs/features/skydive.md) | Basic trust |
| 4 | Point, circle and annotate; "show me" | [Help](https://help.openai.com/en/articles/20001745-using-skydive) | 15 of 32 creators impressed ([Damex](https://damex.digital/blog/openai-skydive-review/)) |
| 5 | Review before sending or deleting | [Announcement](https://openai.com/index/meet-skydive/) | Praised when it works, alarming when it does not |
| 6 | Type or talk, switch mid-session, mute | [Help](https://help.openai.com/en/articles/20001745-using-skydive) | Shared offices; users who cannot speak |
| 7 | Shortcut from any app; small bar with status | [Help](https://help.openai.com/en/articles/20001745-using-skydive) | Expected basics |
| 8 | Custom instructions and resettable memory | [Learn page](https://learn.chatgpt.com/docs/features/skydive) | Users notice when instructions are ignored ([Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review)) |
| 9 | Usage notices and a pause at 50% | [Help](https://help.openai.com/en/articles/20001745-using-skydive) | 22 of 32 creators flagged price or limits ([Damex](https://damex.digital/blog/openai-skydive-review/)) |
| 10 | Action speed setting | [Help](https://help.openai.com/en/articles/20001745-using-skydive) | Helps people follow along |

**Asked for but missing in Skydive**
- Optional spoken replies [user report] — [Ax Ali](https://axali.substack.com/p/a-misfire-by-openai); also [codex #69853](https://github.com/openai/codex/issues/69853) (search summary)
- Background work without taking the mouse [user report] — [Ax Ali](https://axali.substack.com/p/a-misfire-by-openai)
- Action history [user report] — [Pinho](https://networked.substack.com/p/early-impressions-of-openais-skydive)
- Push-to-talk, and automatic stop listening after a task or silence [user report] — [OpenAI forum](https://community.openai.com/t/feature-request-skydive-automatic-idle-disconnect-push-to-talk-usage-guardrails-interactive-task-sidebar/1444340)
- Scheduled checks; OpenAI confirmed on 24 Dec that no documented way exists [official] — [OpenAI forum](https://community.openai.com/t/can-skydive-run-periodic-checks-without-staying-active/1440648)

### Inferences
- The missing features are the clearest openings for a competitor, especially background work, readable answers, history and mic control.

### Gaps
- No OpenAI usage data on which features people use.

## What changed since 24 December 2026?

### Takeaway
I found no Skydive release, documentation change or engineering write-up dated after 24 December. What is new is mostly evidence the earlier note missed: two arXiv papers, the livestream quotes, and OpenAI's public full-duplex video API.

### Cited Findings

**After 24 December**
- Nazir's analysis was posted on DEV on 26 Dec; its author last updated the facts on 23 Dec — [Nazir](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)
- New user request for shared context and documents across ChatGPT, Codex and Skydive, 27 Dec — [OpenAI forum](https://community.openai.com/t/unified-conversation-context-and-document-access-across-chatgpt-codex-and-skydive/1449137)
- New issue: Windows voice starts, then fails with "Couldn't start voice" [user report, search summary, posted about 27 Dec] — [codex #70912](https://github.com/openai/codex/issues/70912)
- The Help Center showed "Updated: 2 days ago" on 27 Dec. I could not tell what changed — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)

**Just before 24 December, missing from the earlier note**
- A 23 Dec Windows app update fixed Skydive hanging behind a system proxy for the user who reported it [user report] — [OpenAI forum](https://community.openai.com/t/skydive-stalls-when-the-windows-system-proxy-is-enabled/1445381)
- OpenAI ends support for its desktop app on Intel Macs on 15 Jan 2027 [official] — [Release notes](https://help.openai.com/en/articles/6825453-chatgpt-release-notes)

**Coming up**
- The Plus and Business Standard trial ends 2 Jan 2027, 10 a.m. PT [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)

**Corrections to the earlier note**
1. It names Gemini Live (1 frame per second) as the nearest public alternative. OpenAI's GPT-Live-1.2 with full-duplex video has been in the API since 18 Dec — [official](https://openai.com/index/introducing-gpt-live-1-2/). It is a voice model with delegation, not a computer-control model.
2. It lists internal hand-off to a slower model as unknown. OpenAI staff described one frontier reasoning model that reasons while acting; there is still no written OpenAI statement excluding other models — [Nazir](https://dev.to/its-tahir/openai-hasnt-published-a-paper-on-skydive-so-i-pieced-together-how-it-works-from-the-livestream-19j2)
3. It says independent accuracy data is thin. QuickGameBench adds a 60-trial test — [arXiv 2612.40075](https://arxiv.org/html/2612.40075)
4. Early action is confirmed by OpenAI Support as intended behaviour, with typing as the workaround — [OpenAI forum](https://community.openai.com/t/skydive-feels-magical-but-it-still-has-problems/1442215)

### Inferences
- The public GPT-Live-1.2 API makes a "listen, watch and hand off while the user speaks" design possible without touching OpenAI's private service. Whether its video is sharp enough for desktop text is doubtful, given OpenAI's own warning about small text, and needs a test.

### Gaps
- GitHub issues after 24 December could not be browsed by date, so some may be missing.
- Reddit and X were not searched directly.
