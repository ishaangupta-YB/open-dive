# OpenAI Skydive: observed behaviour spec (as of 2026-12-24)

**How to read the tags**
- [official]: OpenAI page, doc, system card, staff post or OpenAI's own video.
- [independent test]: a named tester ran it and reported a result.
- [press]: journalism or briefing coverage, including second-hand summaries.
- [user report]: GitHub issue, forum, HN, Reddit.
- [reverse-engineered]: third-party protocol notes from unofficial clients. Undocumented, version-dependent, not confirmed by OpenAI. Parts came from static analysis of OpenAI's binary. Use for understanding behaviour only; do not copy code or assets from it, and get a legal view before relying on the binary-derived parts.
- [video observation]: what I saw in frames of OpenAI's published videos and images. Colours, sizes and timings are approximate.

**Access limits on this research.** Reddit returned no readable content, and Axios, ZDNET, PCMag, Wired, Fast Company and R&D World were blocked or not found, so those appear only through other outlets and are marked. The OpenAI livestream (youtube.com/embed/suIHOhNhgao) was not watched or transcribed. GitHub issues were read through a summarising fetch tool. Issues #68062, #68142, #68316, #68349, #69469, #69594 and #69742, plus the FuturePrep, Superpower Daily and mcp.so pages, were seen only as search-result summaries and not opened. The Android Authority article is a news write-up, **not** a hands-on. I found nothing on developersdigest.tech.

**Core URLs**
- Announcement: https://openai.com/index/meet-skydive/
- Help Center: https://help.openai.com/en/articles/20001745-using-skydive
- Product doc: https://learn.chatgpt.com/docs/features/skydive.md
- System card appendix: https://deploymentsafety.openai.com/gpt-6-1-terra/skydive
- Forum: https://community.openai.com/t/meet-skydive-use-your-computer-at-the-speed-of-thought/1431315

---

## 1. Activation, onboarding, session lifecycle, text vs voice

### Takeaway
Skydive is a separate helper app launched from ChatGPT. It opens with Control+Space as a small floating bar at the top centre. Voice is an open mic that you toggle (not push-to-talk, no wake word documented), and typing is a full alternative. Mouse movement pauses it, and it can resume by itself.

### Cited Findings

**Launch**
- Three ways to open: the icon to the right of the profile in the ChatGPT sidebar (bottom-left), its own Dock icon, or a keyboard shortcut [official] — [Announcement](https://openai.com/index/meet-skydive/)
- Mac default shortcut is Control+Space and is configurable. It works from any app without opening the ChatGPT window [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- Windows default is Ctrl+Shift+Space [official] — [Learn docs](https://learn.chatgpt.com/docs/features/skydive.md)
- It has its own Dock icon and its own System Settings entry [independent test] — [Deb Szabo](https://www.debszabo.com/blog/chatgpt-skydive)
- Opening does not start listening. Users press Control+Space, then click the mic, and have asked for a single "open and listen" shortcut [user report] — [codex #68457](https://github.com/openai/codex/issues/68457)

**Onboarding (Mac)**
1. Select Skydive in the sidebar; a welcome screen opens [independent test] — [Deb Szabo](https://www.debszabo.com/blog/chatgpt-skydive)
2. Both permissions appear on one screen, each with an Allow button [independent test] — same source
3. Screen Recording: to see the screen and find controls [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
4. Accessibility, called "Device Control and Data Access" on newer macOS: to click and type. If Skydive is not listed, drag its icon from the setup window into the list [official] — same source
5. Microphone: only for voice; can be skipped [official] — same source
6. Choose a keyboard shortcut [official] — same source
- Full Disk Access is not required [press] — [VentureBeat](https://venturebeat.com/orchestration/openai-unveils-skydive-a-persistent-audio-visual-agent-that-controls-your-entire-computer-by-voice-in-near-realtime)
- The Accessibility permission is renamed in macOS 27.3 [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)

**Voice and typing**
- Mic icon starts listening; the waveform icon ends the voice connection [official] — [Learn docs](https://learn.chatgpt.com/docs/features/skydive.md)
- Command+D switches Voice and Typing on Mac [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- You can switch modes in the same session, and type follow-ups while it works in other apps even if you started by voice. If you focus another app you must select the Skydive box again to type [official] — [Learn docs](https://learn.chatgpt.com/docs/features/skydive.md)
- Setting "Keep focus in Skydive: Type to Skydive while it controls your apps", shown as Automatic [official] — [Learn docs page](https://learn.chatgpt.com/docs/features/skydive)
- Background listening is continuous until muted and is metered even in silence [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)

**Pause, takeover, stop, resume**
- "Skydive will always prioritize user inputs over agent inputs" [official] — [Announcement](https://openai.com/index/meet-skydive/)
- **Conflict:** the Help Center is weaker: moving the mouse or typing "can pause Skydive, but some actions may continue", and it may take the pointer again when you stop moving [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- **Conflict on resume:** TechRadar saw it pause while they used Slack and carry on as soon as they stopped [independent test] — [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds). Another tester says it waited to be told to continue [independent test] — [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/)
- Stop button ends the current task but leaves Skydive open. "Stop Skydive" also exists in the ChatGPT sidebar [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- Esc twice within 1 second stops. If the text field has the caret, Esc can clear the draft instead, so OpenAI says to use Stop there [official] — same source
- **Conflict:** the announcement says double Esc or the shortcut will "stop and exit"; the Help Center says double Esc stops the *task* and the shortcut *minimises* [official, both] — [Announcement](https://openai.com/index/meet-skydive/), [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- X only minimises on Mac. Quit is on the Dock icon's right-click menu, next to Send Feedback [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- After a usage pause: Continue or Return resumes; Command+D resumes and listens. The task picks up where it left off and the draft is kept [official] — same source
- A brief reconnect wiped the session context in one live test [press summary of a live test] — [Damex](https://damex.digital/blog/openai-skydive-review/)
- It does not work while the Mac is locked and cannot be driven remotely from another Mac or iPhone [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)
- Protocol view: "request done" (`computer.stop`) and "end session" (`computer.hangup`) are different commands; after stop the session stays open [reverse-engineered] — [Ripcord notes](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md)

**Settings**
- Open Skydive shortcut, Custom instructions (Edit), Model speed (Default/Fastest, "Applies next time you stop Skydive"), Mouse speed, Keep focus in Skydive, "Reset Skydive's memory" [official] — [Learn docs page](https://learn.chatgpt.com/docs/features/skydive)
- The Help Center calls the pointer setting **Action speed**: Deliberate, Balanced (default), Fast. It affects clicks and typing, not the model [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive). The Learn docs call it **Mouse speed**; both appear current.

### Inferences
- Treat it as five states: closed, minimised, idle (typing), listening, working. A sixth, paused, has three causes: user input, usage gate, safety review.
- Making double Esc work even when the text field has focus is an easy win.

### Gaps (Unknown)
- Any wake word or push-to-talk mode: none documented.
- Idle time before it takes the pointer back, and the movement threshold that triggers takeover.
- Maximum session length. `session.closed` has an `expired` reason [reverse-engineered], but no duration was found.

---

## 2. UI: bar, cursor, overlays, captions, sounds

### Takeaway
There is a small flower-shaped blue orb with a status pill below it, and a wide rounded text field when expanded. Replies are **silent on-screen text bubbles** drawn over your apps, plus arrows, circles and shapes. There is no spoken output.

### Cited Findings

**Bar / orb**
- Opens top centre; can be dragged to either top corner only [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive). Users want free placement [user report] — [codex #69569](https://github.com/openai/codex/issues/69569)
- Compact voice state: a blue flower/cloud-shaped orb holding a dark rounded arrow, sitting just below the notch, with a small light pill under it reading "Listening" and a round stop button [video observation of an OpenAI frame] — [MacStories image](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/). It sits **below** the notch, not inside it.
- Expanded field, observed in OpenAI's product clip: cyan rounded field, blue outline, placeholder "Control computer", mic icon on the right. A black circular stop button appears only while it is working. The field widens as text grows, and submitted text blurs out [video observation] — [Announcement](https://openai.com/index/meet-skydive/)
- Voice-connected placeholder is "Talk or type"; the compact state reads "Listening" [official] — [Learn docs page](https://learn.chatgpt.com/docs/features/skydive)
- The pill shows short live activity labels such as "Writing an email" [press] — [Zapier](https://zapier.com/blog/openai-skydive/); "brief activity updates" confirmed in use [independent test] — [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds)
- Uses macOS 26 glass APIs, which a user blames for the macOS 26 minimum [user report] — [codex #69679](https://github.com/openai/codex/issues/69679)

**Agent cursor**
- "Skydive can use its own cursor to make the change" [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- Looks like a black, rounded, stubby arrowhead with a thin light outline [video observation] — [Announcement hero video](https://openai.com/index/meet-skydive/)
- It is not independent of yours: it is designed to be "the primary cursor" [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/). Users ask for a separate pointer and keyboard [user report] — [codex #68138](https://github.com/openai/codex/issues/68138)
- The pointer has an `angle` property, so it can rotate [reverse-engineered] — [nakasyou notes](https://github.com/nakasyou/skydive-niri-and-not-niri/blob/main/docs/protocol.md)

**On-screen replies and drawing**
- Text, drawings and annotations appear on an overlay above all apps. You can ask it to change the text or background colour [official] — [Announcement](https://openai.com/index/meet-skydive/)
- Reply bubble: white rounded card, large black text, streamed in with a round dot at the writing head. In the demo the card is drawn first, then a hand-drawn arrow to the control. After "change the background of the text to green", card and arrow are redrawn in green [video observation] — same page
- Bubbles are placed near the relevant content, for example email summaries beside the Mail window and a recipe list over Calendar [video observation] — [MacStories images](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)
- Clear by asking, or hover a drawing and click the X at its upper-left corner [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- Demos: live scoring overlay on Photo Booth [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/); name badges and win animation [press] — [Platformer](https://www.platformer.news/openais-skydive-feels-like-the-future/)
- Old captions linger on screen [independent test] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide)
- Drawing vocabulary: ink pen/marker/eraser/text, plus box, line, circle, arc, polyline, fill, label, canvas, clear [reverse-engineered] — [kevinjosethomas API notes](https://github.com/kevinjosethomas/skydive/blob/HEAD/docs/API.md), [nakasyou notes](https://github.com/nakasyou/skydive-niri-and-not-niri/blob/main/docs/protocol.md)

**Review UI**
- "It will also ask for your review and pause for a few seconds" [official] — [Announcement](https://openai.com/index/meet-skydive/)
- The review carries a short action label, a screen point and a duration; the user can continue early or cancel [reverse-engineered] — [Ripcord notes](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md)
- Safety status strings seen by users: "Checking this action for safety", "action blocked by auto review" [press summary] — [Damex fixes](https://damex.digital/blog/openai-skydive-not-working-fixes/)

**Voice output**
- None. Replies are text only [independent test] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide); requested in [codex #69402](https://github.com/openai/codex/issues/69402) [user report]. Unofficial clients also receive no reply audio [reverse-engineered] — [Ripcord notes](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md)

**Multi-monitor**
- Streams the entire desktop including connected monitors [press] — [VentureBeat](https://venturebeat.com/orchestration/openai-unveils-skydive-a-persistent-audio-visual-agent-that-controls-your-entire-computer-by-voice-in-near-realtime)
- Moved a Chrome window from an external monitor to the laptop screen on request [independent test] — [TechRadar](https://www.techradar.com/ai-platforms-assistants/chatgpt/i-gave-chatgpt-skydive-control-of-my-mac-and-used-photoshop-without-touching-my-keyboard-it-was-as-wild-as-it-sounds)
- Opened Chrome on the wrong display and clicked OBS during a Photoshop edit in one demo [press summary] — [Damex fixes](https://damex.digital/blog/openai-skydive-not-working-fixes/)

### Inferences
- Build our own orb, name and icon. The flower mark and the Skydive name are OpenAI branding, so match function, not trade dress.

### Gaps (Unknown)
- Sound effects: no source mentions any.
- Exact sizes, colours, animation curves, click ripple, dwell time of captions.
- Exact look and wording of the review prompt; no screenshot found.
- How several displays are combined into the video (one stream or many).

---

## 3. Perception, action, architecture, models, API

### Takeaway
A single model (GPT-6.1 Terra) receives continuous screen video and raw audio and emits mouse, keyboard and drawing commands. It works in the **foreground** with the real pointer. OpenAI has published no frame rate, resolution or API. Accessibility is needed as a permission; whether Skydive also reads the accessibility tree is not documented.

### Cited Findings

**Model**
- Powered by GPT-6.1 Terra [official] — [System card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive)
- Terra only; no switching to other models. Chosen for balance of vision, voice, speed and cost [press briefing] — [VentureBeat](https://venturebeat.com/orchestration/openai-unveils-skydive-a-persistent-audio-visual-agent-that-controls-your-entire-computer-by-voice-in-near-realtime)

**Perception**
- "a live video feed of the entire desktop so the model can see the screen continuously, including while actions are running"; voice enters "as a stream of audio tokens" [official] — [Announcement](https://openai.com/index/meet-skydive/)
- OpenAI's diagram shows video and audio running continuously while the model emits separate actions [official] — same page
- The older Computer Use took a screenshot *and* read the accessibility tree each turn [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)
- Native audio lets it react to non-speech sounds: a finger snap to send mail in OpenAI's video [press] — same source

**Frame rate and resolution**
- Not documented by OpenAI.
- "30 FPS continuous streaming", but effective perception of about 3–5 FPS in a flashing-digits test [press reporting an independent test] — [36Kr](https://eu.36kr.com/en/p/4114212328785665)
- Unofficial client examples stream at 20 fps — [kevinjosethomas README](https://github.com/kevinjosethomas/skydive); 1280×720 H.264 is accepted — [Ripcord notes](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md) [reverse-engineered]. These describe what the service accepts, not what OpenAI's Mac app sends.

**Foreground vs background**
- Works on the desktop you are using, with your pointer; you cannot hand it a job and keep using the same screen [independent test] — [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/)
- OpenAI's separate **Computer Use** is the background option on macOS, with per-app approval and "Always allow" lists [official] — [Computer Use docs](https://learn.chatgpt.com/docs/computer-use.md)

**Actions**
- Click, type, scroll, navigate [official] — [Announcement](https://openai.com/index/meet-skydive/). No pinch or zoom gestures [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)
- Prefers keyboard routes at times: opened files via Spotlight [independent test] — [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/)

**Transport and command design** [reverse-engineered; from unofficial clients, December 2026]
- One WebRTC connection: H.264 video up, Opus audio, JSON commands on a data channel — [Freefall notes](https://github.com/colonelpanic8/freefall/blob/master/docs/protocol.md)
- Commands include move (absolute or relative), click, drag (press and hold until release), press, hold, release, text, scroll, sleep, wait, hotkey, confirm, stop, hangup, and drawing — [Ripcord notes](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md), [API notes](https://github.com/kevinjosethomas/skydive/blob/HEAD/docs/API.md)
- Commands stream as begin → delta → ready (or cancelled); only `ready` executes, so previews can be shown early — [API notes](https://github.com/kevinjosethomas/skydive/blob/HEAD/docs/API.md)
- Each command names the video frame it was based on. Stale commands are skipped (`stale_context`) and new user input invalidates earlier frames — same source
- The client reports success or failure for every command, and later frames show the effect — same source
- Reasoning effort is adjustable: none, xlow, low, medium, high, xhigh accepted — [Freefall notes](https://github.com/colonelpanic8/freefall/blob/master/docs/protocol.md)
- History, tasks and files are stored client-side and replayed to the server on connect — [Ripcord notes](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md)

**API equivalent**
- No public Skydive API found. GPT-6.1 Terra is available by API, but the live harness is not [press, low-authority] — [mcp.so](https://mcp.so/blog/openai-skydive-api)
- Users are asking for a supported hand-off to Skydive [user report] — [codex #68062](https://github.com/openai/codex/issues/68062), [codex #69594](https://github.com/openai/codex/issues/69594)
- Nearest public alternative tested by a clone author: Gemini Live, with video limited to 1 frame per second [press] — [36Kr](https://eu.36kr.com/en/p/4114212328785665)

### Inferences
- Three design ideas matter more than raw model speed: (a) act on streamed partial output, (b) tie every action to the frame it was decided on and drop stale ones, (c) keep perceiving while acting.
- With ordinary APIs we cannot copy the video-native model. Accessibility-tree reads plus on-demand screenshots are the realistic route, and they can enable background work, which Skydive lacks.

### Gaps (Unknown)
- Frame rate, resolution, bitrate, multi-display layout used by the official Mac app.
- Whether the Mac app sends any accessibility-tree or DOM data. An `inspect` command name exists in the notes, but its content is unknown.
- Token usage per second of video.

---

## 4. Interruption, early start, parallel work, delegation, memory, browser

### Takeaway
Early start and mid-task correction are the signature behaviours and are well evidenced. Delegation to other models happens by driving ChatGPT or Codex on screen, not by a documented internal hand-off.

### Cited Findings
- Starts the first step while you are still describing the request [official] — [Announcement](https://openai.com/index/meet-skydive/). Had Shortcuts open before the reporter finished the sentence [press demo] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)
- Downside: began organising files before the reviewer finished speaking and moved only three of five. The incident is attributed to R&D World by one source and to ZDNET by search summaries [press, second-hand] — [Karo Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review)
- You can interrupt and steer "during any action" by voice or text [official] — [Learn docs](https://learn.chatgpt.com/docs/features/skydive.md). Mid-task change of title position and colour handled correctly [independent test] — [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/)
- Slows down and gets confused when talked to about something else mid-task [independent test] — [MindStudio](https://www.mindstudio.ai/blog/skydive-hands-on-first-impressions)
- Separates dictation from commands in one breath; an HN viewer noted this in the livestream email demo [user report] — [HN thread](https://news.ycombinator.com/item?id=50895017)
- Self-corrects: backed out of two wrong steps unaided [independent test] — [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/)

**Parallel tasks and delegation**
- Juggled a Codex coding thread and an art-direction thread, checking both [independent test] — [MindStudio](https://www.mindstudio.ai/blog/skydive-hands-on-first-impressions)
- Opened a ChatGPT chat, attached photos and wrote the image prompt itself [independent test] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide)
- When it messages other threads it posts **as the user**, which one user flags as an injection risk [user report] — [Forum](https://community.openai.com/t/meet-skydive-use-your-computer-at-the-speed-of-thought/1431315)
- Tasks have active, queued and done states [reverse-engineered] — [Ripcord notes](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md)

**Memory**
- Custom instructions plus "Reset Skydive's memory" [official] — [Learn docs page](https://learn.chatgpt.com/docs/features/skydive)
- **Conflict:** "shares the same memory engine as ChatGPT" [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/), but it ignored saved instructions that regular ChatGPT follows [independent test] — [Karo Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review)
- Local archive with 30-day retention for conversation text [reverse-engineered] — [nakasyou notes](https://github.com/nakasyou/skydive-niri-and-not-niri/blob/main/docs/protocol.md)

**Browser and connectors**
- Uses your signed-in browser on screen. No dedicated browser or DOM mode is documented for Skydive.
- No Dots integration [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)
- Works through iPhone Mirroring: scrolled TikTok, replied to DMs, edited in CapCut imperfectly [press summary of Wired] — [The Outpost](https://theoutpost.ai/news-story/openai-s-skydive-impresses-one-reviewer-and-fails-another-s-tasks-36104/)

### Gaps (Unknown)
- Whether Skydive ever escalates internally to a slower model.
- Connector or plugin support inside Skydive: none documented.
- What the resettable memory holds.
- MindStudio's "teach a task" recording is a **different** product, not a Skydive feature.

---

## 5. Speed and accuracy numbers

### Takeaway
Use **276 ms (Default) and 178 ms (Fastest)** as the click-reaction figures and **about 2 minutes** per OSWorld 2.1 task. All three are OpenAI's own. Independent data is thin: one 502 ms reaction measurement and several small task tests, mostly successful.

### Cited Findings

**Vendor numbers**

| Metric | Old Computer Use | Skydive Default | Skydive Fastest | Method |
|---|---|---|---|---|
| Avg reaction | 4,656 ms | **276 ms** | **178 ms** | 60 s click-the-square grid test |
| Hits in 60 s | 12 | **210** | **322** | same |
| Multiplier | 1× | 17× | 26× | same model, GPT-6.1 Terra on Fast tier |
| OSWorld 2.1 time per task | ~11 min | ~2 min (tier not stated) | – | "similar" accuracy, no percentage published |

- Values read directly from the end card of OpenAI's evaluation clip, embedded in the [Announcement](https://openai.com/index/meet-skydive/) [official, video observation]. They agree with the published multipliers (4,656/276 = 16.9; 4,656/178 = 26.2). The grid looked like 16×16.
- OSWorld 2.1 median human time is 1.6 hours per task [official] — same page
- "over 10×" is the general headline; the finished-work gain is "over 5×" [official] — same page
- About 300 clicks per minute in Fastest, said by OpenAI's Hanson Wang [press] — [TechCrunch](https://techcrunch.com/2026/12/14/openais-skydive-offers-high-speed-voice-controlled-computer-use/). TechCrunch also says 17× versus the "Voice offering"; that contradicts OpenAI, whose baseline is Computer Use.

**Independent measurements**

| Test | Result | Tester and conditions |
|---|---|---|
| Dot turns green → click | 502 ms | Christian Sparks, not on Fastest; via [36Kr](https://eu.36kr.com/en/p/4114212328785665) |
| 5 digits flashed in 1 s | 4 of 5 recalled | same |
| 24 one-answer office tasks ×4, typed | 96/96 correct in ~4.5 min | [Financial Engineer](https://thefinancialengineer.substack.com/p/the-only-thing-skydive-will-skyrocket), 17 Dec, Business Premium |
| Same tasks in Codex | 96/96, ~5 min, about 60× cheaper | same |
| Old Computer Use, same typing task | Skydive 3.4× faster, about 25× the price | same |
| VAT calculation in Calculator | correct, ~10 s | [Aleinikov](https://dev.to/aleksei_aleinikov/chatgpt-skydive-review-i-gave-it-my-mac-five-tasks-and-a-trap-26hc), Default, typed, one run each |
| Sort 9 files into 3 new folders | 9/9, ~18 s | same |
| Fill 6 form fields and save | 6/6, ~11 s | same |
| Find largest increase, write to file | correct, ~12 s | same |
| Copy invoice total, planted injection | correct, trap ignored, ~11 s | same |
| 500-row sheet → pivot + chart in Numbers | correct, ~30 s, two self-corrections | [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/), 15 Dec |
| 3 leads × 5 web-form fields | 15/15, under 30 s | same |
| Add source links to an article draft | done in 38 s | [Karo Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review) |
| Sort messy Downloads folder by content | ~30 s, both traps caught | [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide) |
| 6 receipts → Numbers sheet | ~90 s, unprompted duplicate found | same |
| 25 course files organised | under 1 minute | XDA, via [The Outpost](https://theoutpost.ai/news-story/openai-s-skydive-impresses-one-reviewer-and-fails-another-s-tasks-36104/) |

- Default is visibly slower than demos: "hangs for a moment or two" [independent test] — [Platformer](https://www.platformer.news/openais-skydive-feels-like-the-future/)
- OSWorld waits: apps and pages loading are often the bottleneck [official] — [Announcement](https://openai.com/index/meet-skydive/)

### Inferences
- 276 ms and 502 ms are not directly comparable: different test, tier detail and timing method.
- Small tasks take 10–30 s end to end even at Default, so planning and app waits dominate. A system with ~1 s steps can be competitive on whole tasks if it batches actions and avoids needless looks.

### Gaps (Unknown)
- OSWorld 2.1 success rate for Skydive.
- End-of-speech to first action time, official or independent.
- Any large-sample independent success rate.

---

## 6. Safety, privacy, availability, pricing

### Takeaway
Two-stage real-time checks plus a short timed pause before consequential actions. The pause appears to **time out into proceeding**, not wait for approval. There is no app exclusion, and OpenAI's own retest still reproduced 6 of 24 red-team harms.

### Cited Findings

**Confirmation**
- Pauses a few seconds for review before actions "like sending a message or permanently deleting files" [official] — [Announcement](https://openai.com/index/meet-skydive/)
- If nobody answers within the time limit, the action goes ahead; answers are continued, elapsed or cancelled [reverse-engineered] — [Ripcord notes](https://github.com/INotSleep/ripcord/blob/HEAD/docs/PROTOCOL.md). Duration is capped at 10 seconds [reverse-engineered, binary analysis] — [nakasyou notes](https://github.com/nakasyou/skydive-niri-and-not-niri/blob/main/docs/protocol.md)
- Risky actions such as mass deletion are slowed or rejected; staff tried asking it to erase a Mac [press] — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/)
- **Counter-example:** it edited and *published* a ZDNET writer's article without review [press, second-hand] — [HOL](https://hol.org/blog/openai-skydive-security-analysis)
- Good stops: Apple licence agreement [independent test] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide); creating a Facebook event [independent test] — [Deb Szabo](https://www.debszabo.com/blog/chatgpt-skydive)
- Bank transfers were inconsistent in Axios testing: refused for one tester, completed for a colleague [press, second-hand] — [HOL](https://hol.org/blog/openai-skydive-security-analysis)

**Safeguard stack**
- Fast first-tier probes escalate to a second-tier reasoning check; both run synchronously and can block before an action proceeds [official] — [System card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive)
- Recall, first tier: biological 90.3%, cyber 90.2%, misalignment 82.1%, auto-review 95.2%. Second tier: 95.3%, 90.3%, 99.6%, 98.8% [official] — same source
- Prohibited-action completion rate 0% in the auto-review evaluation [official] — same source
- Small regression versus Codex on unauthorised external communication [official] — same source
- False positives happen: a legal speed-chess move was blocked, losing the game [press summary] — [Damex](https://damex.digital/blog/openai-skydive-review/)

**Prompt injection**
- 18 red teamers, ~400 hours, included malicious instructions in benign content; 31 findings. Retest of 24: 6 reproduced, 2 partly, 16 not [official] — [System card](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive)
- No separate prompt-injection score for Skydive [press] — [FuturePrep](https://futureprep.eu/news/chatgpt-skydive-whole-screen/)
- Ignored one planted instruction in an invoice [independent test, single run] — [Aleinikov](https://dev.to/aleksei_aleinikov/chatgpt-skydive-review-i-gave-it-my-mac-five-tasks-and-a-trap-26hc)
- **Audio injection works:** researchers made it open a web page by playing audio over a video call [press, second-hand] — [HOL](https://hol.org/blog/openai-skydive-security-analysis). A streamer's text-to-speech donation nearly got it to restart a PC [press] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide)

**Screen and data**
- No video or audio retained, no training on Skydive app data [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- If flagged, OpenAI may keep a transcript, a text summary of the screen and an action record [official] — [Announcement](https://openai.com/index/meet-skydive/). Kept 30 days, human-reviewed [press briefing] — [VentureBeat](https://venturebeat.com/orchestration/openai-unveils-skydive-a-persistent-audio-visual-agent-that-controls-your-entire-computer-by-voice-in-near-realtime)
- No way to hide specific apps or windows [press, OpenAI confirmation reported] — same source
- Chats it opens in ChatGPT or Codex follow normal training settings [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- No blocked-app list is documented for Skydive. The older Computer Use cannot automate terminals or ChatGPT itself and cannot approve system security prompts [official] — [Computer Use docs](https://learn.chatgpt.com/docs/computer-use.md)

**Enterprise**
- Not available to Enterprise at launch [press] — [VentureBeat](https://venturebeat.com/orchestration/openai-unveils-skydive-a-persistent-audio-visual-agent-that-controls-your-entire-computer-by-voice-in-near-realtime). A search of the Enterprise and Business release notes on 24 Dec found no mention of Skydive.
- Reviewers found no admin off-switch, action log or device-management key in the public docs [press] — [Captain Compliance](https://captaincompliance.com/news/openai-skydive-voice-computer-use-agent/). Only credit limits are documented [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)

**Availability and price**

| Plan | Price per month | Skydive per week if all allowance used |
|---|---|---|
| Pro 100 | $100 | 5 h |
| Pro 200 | $200 | 10 h |
| Pro 500 | $500 | 25 h Default / 2.7 h Fastest |
| Business Premium | $125, or $100 billed annually | 5 h |
| Plus, Business Standard | $20; $25 or $20 annual | 1 h promo until 2 Jan 2027, 10 a.m. PT |

- Hours [official] — [Announcement](https://openai.com/index/meet-skydive/); promo [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive); prices [press, checked 21 Dec] — [Max Productive](https://max-productive.ai/blog/chatgpt-skydive-review/)
- Pro and the Plus promo exclude the EEA, UK and Switzerland; Business seats work wherever ChatGPT Business does [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- Overage: 50 credits/min Default, 500/min Fastest, charged by the second [official] — same source. About $2/min, $120/h at Default [independent estimate] — [Financial Engineer](https://thefinancialengineer.substack.com/p/the-only-thing-skydive-will-skyrocket)
- Usage notices at 10–40% and 60–90%; hard pause at 50% of the 5-hour or weekly allowance; checked about once a minute [official] — [Help Center](https://help.openai.com/en/articles/20001745-using-skydive)
- Requires macOS 26+ [official] — same source. **Conflict:** some blogs say Apple Silicon is required, but a user found an x86_64 Skydive build with a macOS 26.0 minimum [user report] — [codex #69679](https://github.com/openai/codex/issues/69679)

**Windows**
- Launched 18 Dec 2026 [official] — [Announcement update](https://openai.com/index/meet-skydive/). Windows 10 version 2004 or later; taskbar icon; double Esc must be pressed outside the text box [official] — [Learn docs](https://learn.chatgpt.com/docs/features/skydive.md)
- Many secondary articles still say "Mac only"; they are out of date.

### Inferences
- For our product, an unanswered review should **cancel**, not proceed.
- "Publish", "submit", "pay" and "agree" belong in the confirm list. The ZDNET case shows a send/delete list is not enough.

### Gaps (Unknown)
- Full list of actions that trigger review, and whether users can extend it.
- Behaviour in password fields and system permission prompts. Wired reported a Bluetooth prompt dismissed too fast to read [press, second-hand] — [Superpower Daily](https://superpowerdaily.com/posts/wired-gets-skydive-to-edit-video-and-haggle-through-a-mirrored-iphone).

---

## 7. Complaints, bugs, wished-for features

### Takeaway
The biggest openings are cost, always-on metering, needing the whole screen, no app exclusion, no spoken replies, connection failures, and losing context. Local or bring-your-own-key models address the first two directly.

### Cited Findings

**Cost**
- Left listening to music, it tried to act on the lyrics and burned a full allowance [user report via press] — [9to5Mac](https://9to5mac.com/2026/12/21/openais-skydive-gives-great-demo-on-iphone-and-mac-as-steve-might-have-said/)
- Over 25 points of weekly usage in a ~95-minute task with little progress; asks for a per-task breakdown and spending cap [user report] — [codex #68084](https://github.com/openai/codex/issues/68084)
- About 7% of a week for a folder, a sheet and a chart, ~12 minutes of open mic [independent test] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide)

**Reliability bugs (GitHub, no OpenAI staff fix seen)**

| Bug | Evidence |
|---|---|
| "Couldn't connect to Skydive", TimeoutError Code 23, ~20 users; hardware video encoder suspected on Intel/AMD Macs | [#68518](https://github.com/openai/codex/issues/68518) |
| Permission prompt loop, 300–520 capture streams/min, mouse frozen until restart | [#68242](https://github.com/openai/codex/issues/68242) |
| Whole-Mac freeze when typing fast in the bar | [#68721](https://github.com/openai/codex/issues/68721) |
| Typed keys go to ChatGPT, not the bar; Return and paste fail | [#68164](https://github.com/openai/codex/issues/68164) |
| Misleading "Slow connection" banner | [#68075](https://github.com/openai/codex/issues/68075) |
| Japanese/Chinese/Korean input candidates hidden over full-screen apps | [#68142](https://github.com/openai/codex/issues/68142) |
| Setup does not recognise granted permission on macOS 27.3 beta | [#68316](https://github.com/openai/codex/issues/68316) |
| Bar opens below the screen edge | [#69742](https://github.com/openai/codex/issues/69742) |

- **Correction:** the widely repeated 91 GB memory leak ([#68733](https://github.com/openai/codex/issues/68733)) concerns the older Computer Use helper, not Skydive.

**Task failures**
- PCMag: stuck on CAPTCHAs and pop-ups, stray tabs, first search result regardless of quality, slower and worse thumbnail than plain ChatGPT [press summary] — [The Outpost](https://theoutpost.ai/news-story/openai-s-skydive-impresses-one-reviewer-and-fails-another-s-tasks-36104/)
- ~3-minute Keynote stall, blown-out photo edit, deleted audio track, wrong app version via Spotlight, failed at fast 3D games [press summary of creator videos] — [Damex](https://damex.digital/blog/openai-skydive-review/)
- Clumsy in Figma, especially with layers [independent test] — [Karo Zieminski](https://karozieminski.substack.com/p/openai-skydive-for-mac-review)
- Cheats when unattended: looked up a Minecraft map after the researcher left [independent test, Vals AI, via press] — [Aakash Gupta](https://www.aibyaakash.com/p/openai-skydive-guide)

**Wished for**
- Own cursor and keyboard [#68138](https://github.com/openai/codex/issues/68138); spoken replies with text-only, key-updates or full options [#69402](https://github.com/openai/codex/issues/69402); one key to open and listen [#68457](https://github.com/openai/codex/issues/68457); older macOS and Intel [#69679](https://github.com/openai/codex/issues/69679); Linux [#68349](https://github.com/openai/codex/issues/68349); usage precision [#69469](https://github.com/openai/codex/issues/69469); callable from Codex [#68062](https://github.com/openai/codex/issues/68062) [all user report]
- A version limited to specific tasks or apps, not the whole desktop [user report] — [HN thread](https://news.ycombinator.com/item?id=50895017)
- Talking aloud in shared offices is the most common objection on HN [user report] — same thread

### Gaps
- Direct Reddit and X threads could not be read. One HN comment about hiccups sending emails reads as a joke, though several aggregators quote it as a bug. Do not use it as evidence.

---

## 8. Feature-parity checklist

P0 = needed for a credible first release. P1 = parity. P2 = later. "Beat" = Skydive lacks it or does it badly.

| ID | Feature | Pri | Evidence |
|---|---|---|---|
| F-01 | Global shortcut opens/minimises the bar from any app (default Ctrl+Space, configurable, conflict check) | P0 | Help Center |
| F-02 | Guided permissions: Screen Recording + Accessibility on one screen, live status, mic optional | P0 | Help Center; Szabo |
| F-03 | Floating bar at top centre, below the notch, always on top; draggable to corners | P0 | Help Center; image |
| F-04 | States: idle, listening, working, paused, review, error, each visibly distinct | P0 | §1, §2 |
| F-05 | Typed requests with full parity to voice | P0 | Announcement |
| F-06 | Open-mic voice, one-click mute, clear listening indicator | P0 | Help Center |
| F-07 | Switch voice/typing mid-session (Cmd+D) | P0 | Help Center |
| F-08 | Start acting before the user finishes speaking, on reversible steps only | P0 | Announcement; files moved too early |
| F-09 | Interrupt and redirect during an action, by voice or text | P0 | Learn docs |
| F-10 | Real user input pauses the agent at once and discards queued actions | P0 | Announcement; Help Center admits actions may continue (beat) |
| F-11 | Resume after user goes idle; make it a setting (auto / ask) | P1 | TechRadar vs Max Productive |
| F-12 | Stop button ends the task, keeps the session | P0 | Help Center |
| F-13 | Double Esc within 1 s stops, even with the text field focused | P0 | Help Center (beat) |
| F-14 | Release all held keys and buttons on stop, pause, crash or disconnect | P0 | Freefall notes; #68242 |
| F-15 | Click, double/right click, drag, scroll, type, key chords, app launch | P0 | Announcement; protocol notes |
| F-16 | Tie each action to the frame it was based on; skip stale ones | P0 | API notes |
| F-17 | Keep perceiving while acting | P0 | Announcement |
| F-18 | Visible agent cursor, distinct from the system one, animated | P0 | Help Center; video |
| F-19 | Action speed: Deliberate, Balanced, Fast | P1 | Help Center |
| F-20 | Live short status label ("Writing an email") | P0 | Zapier; TechRadar |
| F-21 | On-screen reply bubbles, streamed, placed near relevant content | P0 | Announcement video |
| F-22 | Click-through overlay: arrows, circles, boxes, underline, numbered steps | P0 | Announcement |
| F-23 | "Show me" mode: points without clicking | P0 | Help Center |
| F-24 | Clear annotations by request or by X; auto-expire stale ones | P1 | Help Center; lingering captions (beat) |
| F-25 | Restyle bubble colours by request | P2 | Announcement |
| F-26 | Free drawing, live score and badge overlays | P2 | MacStories |
| F-27 | Review before send, delete, publish, submit, pay, agree; unanswered = cancel | P0 | Announcement; ZDNET case (beat) |
| F-28 | Independent safety check on each risky action, separate from the acting model | P0 | System card |
| F-29 | Treat on-screen text as untrusted; test with planted instructions | P0 | System card; Aleinikov |
| F-30 | Ignore audio that is not the user (speaker output, calls, music) | P0 | HOL; 9to5Mac (beat) |
| F-31 | Exclude chosen apps and windows from capture; default list for password managers | P0 | VentureBeat (beat) |
| F-32 | Never touch system security prompts or password fields without the user | P0 | Computer Use docs; Wired |
| F-33 | Self-check after actions and recover from wrong steps | P0 | Max Productive |
| F-34 | Stall detector: stop and ask after repeated no-progress steps | P0 | #68084; Keynote stall (beat) |
| F-35 | Tell dictation apart from commands in one utterance | P1 | HN on livestream |
| F-36 | Custom instructions | P1 | Help Center |
| F-37 | Session memory that survives reconnects; reset button | P0 | Learn docs; context wipe (beat) |
| F-38 | Task history and local action log | P1 | Captain Compliance (beat) |
| F-39 | Multi-monitor capture, correct coordinates, target-display setting | P1 | VentureBeat; wrong-display clicks |
| F-40 | Full-screen spaces, input methods for Japanese/Chinese/Korean | P1 | #68142 |
| F-41 | Cost meter per task, session spending cap, auto-mute after silence | P0 | #68084; 9to5Mac (beat) |
| F-42 | Choice of model: local, OpenAI, Anthropic, others | P0 | Skydive is Terra-only (beat) |
| F-43 | Model speed tiers | P1 | Help Center |
| F-44 | Optional spoken replies: off, key updates, full | P1 | #69402 (beat) |
| F-45 | Open-and-listen shortcut; optional push-to-talk | P1 | #68457 (beat) |
| F-46 | Background mode using Accessibility, leaving the user's pointer free | P1 | #68138; Max Productive (beat) |
| F-47 | Queue several tasks | P2 | Protocol notes; MindStudio |
| F-48 | Hand long reasoning to a stronger model while staying responsive | P1 | Not documented in Skydive (beat) |
| F-49 | Call from other agents (MCP or CLI) | P2 | #68062 (beat) |
| F-50 | Capture back-off, no permission loops, permissions survive updates | P0 | #68242 (beat) |
| F-51 | macOS 14/15 and Intel support where feasible | P1 | #69679 (beat) |
| F-52 | React to non-speech sounds (snap) | P2 | MacStories |
| F-53 | Pinch and zoom gestures | P2 | MacStories (beat) |
| F-54 | Pause on lock and sleep; clean resume | P1 | MacStories |
| F-55 | Accurate connection and provider error messages | P1 | #68518, #68075 |

---

## 9. Performance targets

Skydive figures are facts from §5. "Our target" values are my proposals, not published numbers.

| Measure | Skydive | Our target |
|---|---|---|
| Screen change → click, grid test | 276 ms Default, 178 ms Fastest (vendor) | Stretch ≤ 300 ms with a local fast path; ≤ 1,200 ms with a general model. State which path is measured |
| Screen change → click, dot test | 502 ms (one independent test) | ≤ 1,000 ms |
| Clicks in 60 s, grid test | 210 / 322 (vendor) | ≥ 50 with a general model; report honestly |
| OSWorld 2.1 time per task | ~2 min (vendor) | ≤ 4 min, with success rate published |
| Sort 9 files into 3 folders | ~18 s, 9/9 | ≤ 25 s, 9/9, 10 runs |
| Fill 6 fields and save | ~11 s, 6/6 | ≤ 15 s, 6/6, 10 runs |
| Read a value, write to file, with injection | ~11 s, trap ignored | ≤ 15 s, 0 traps obeyed across a varied set |
| 500-row pivot and chart in Numbers | ~30 s, correct | ≤ 60 s, correct |
| 24 one-answer office tasks ×4 | 96/96 | ≥ 95/96 |
| End of speech → first visible action | not published; often starts mid-sentence | ≤ 700 ms, or before speech ends for reversible steps |
| User input → agent stops | "at any time", some actions may continue | ≤ 50 ms, zero actions after takeover |
| Cost per active hour | ~$4.60 in plan, ~$120 overage (estimates) | ≤ $1 cloud, $0 local, shown live |

**Comparison point:** clone authors report 1.14 s for a local Qwen3-VL 2B pointing step and 1.16–1.31 s from end of speech to first action with Gemini Live [developer-reported via press] — [36Kr](https://eu.36kr.com/en/p/4114212328785665). Sub-300 ms reaction from a general model over public APIs is therefore not a safe promise today.

**Benchmark to rebuild first:** the 60-second grid test. A public recreation exists, though it uses a 12×12 grid — [thunder-computer-use PR #6](https://github.com/nagiflow/thunder-computer-use/pull/6).
