# Source audit: ThinkFlowLab/openSkydive (commit 522d0ff, v0.3.3, Apache-2.0)

Audit date 2026-12-27. Read-only; nothing was installed or run. Tags: **[code]** read in source, **[doc]** claimed or measured by the project's own documents, **[web]** GitHub or OpenAI pages read through a page summariser (wording should be re-checked before quoting), **[infer]** my conclusion. "They" = openSkydive. "Driver" = openJiuwen `computer-use` at `a42ba92`, which the repo pins and patches; I read that source separately. Open Dive facts are from its own source.

**The short version**

1. Their "10x faster" is a click test: a coloured square, a local 2B model, a loop without a cloud model. In every recorded everyday run the cloud model never called that local model. On macOS their new agent was not faster than their old one on the main everyday task (93.9 s against 88.1 s).
2. They built "start while I am still speaking", shipped it, and **removed it on 23 December 2026** after measuring it. The first action came 2 to 7 s earlier, but tasks did not finish sooner, model calls multiplied, and half-heard words were typed ("Ada Pi"). This is the most valuable finding for phase 3B.
3. What makes it pleasant is less glamorous: work done before the first model call, several checked steps per model call, the accessibility tree first, tree diffs, one calm pill, one final answer, and a soft hold the moment you speak.
4. ChatGPT plan use is real and goes through OpenAI's documented sign-in for open-source apps. There is no Claude plan support. Claude Code, Codex and Cursor are only MCP *callers*.
5. Answers are plain text. There is no Markdown at all. Open Dive can beat them there.

## 1. Agent loop: observation, model call, action, verification

### Takeaway
A sequential loop: model reply → tool calls in order → next model call. It is not parallel to thinking. Speed comes from removing model turns (`run_plan`, first look, open first, zero-model commands), not from concurrency.

### Cited Findings

**Shape**
- [code] The agent is a Python bridge around openJiuwen's `DeepAgent`, with `parallel_tool_calls: False` ("the tools of a reply run one after another, in order") — [jiuwen_agent.py:332-353](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/jiuwen_agent.py#L332-L353)
- [code] The framework runs a reply's calls after the reply — [jiuwen_rails.py:149-151](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/jiuwen_rails.py#L149-L151)
- [doc] At most 40 model calls per instruction; the conversation grows by about 2,400 tokens per call (median of 139 runs) — [docs/jiuwen-agent.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/jiuwen-agent.md)
- [code] Two main tools. `computer_use` runs model-written Python against the driver SDK. `run_plan` takes up to 24 typed steps in one app — [plan_steps.py:34-118](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/plan_steps.py#L34-L118)

**`run_plan`, the best idea here**
- [code] Each step names an `element` number **and** the `label` beside it, or a point `at`, and carries a check: `tree_text`, `screen_change`, `region_change` or `none` — [plan_steps.py:65-97](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/plan_steps.py#L65-L97)
- [code] Checks poll every 150 ms, up to 2.5 s for `tree_text` and 2.0 s for `screen_change` — [plan_runner.py:130-145](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/plan_runner.py#L130-L145)
- [code] The element is read alone just before the step and must still have the same role and name; it is read again if a yes took over 0.2 s — [plan_runner.py:531-578](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/plan_runner.py#L531-L578)
- [code] A pressed element is looked at again before the next step. If it now has another name, the plan stops; if that name is risky, the task pauses — [plan_runner.py:34-56](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/plan_runner.py#L34-L56)
- [code] A failed check tells the model what the app shows instead, marked as data and not instructions — [plan_runner.py:1166-1178](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/plan_runner.py#L1166-L1178)
- [code] `done: true` plus a `summary` lets a held last check end the task with **no further model call**. A check that only shows back what the plan typed does not count — [plan_steps.py:166-169](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/plan_steps.py#L166-L169)
- [doc] **But models rarely use it.** In the new agent's 54 runs of the macOS suite: `computer_use` 323 calls, `run_plan` 8. On Linux: 0 — [docs/benchmarks.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/benchmarks.md)

**Work before the first model call**
- [code] *First look.* When the request names exactly one running app with a window, the bridge reads that window and inserts it as the model's own tool call and result. The model's first call was such a read in 5 of 5 recordings and 7 of 7 bench runs — [first_look.py:1-16](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/first_look.py#L1-L16)
- [code] *Open first.* A closed app that the request names is opened and read before the first model call; "open Calculator" alone ends with none. The spared call took about 1.6 s on their Mac — [open_first.py:1-43](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/open_first.py#L1-L43)
- [code] *Warm.* Opening the bar connects the driver and lists apps; starting to speak connects it. No screen content is read — [driver_warm.py:1-24](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/driver_warm.py#L1-L24)
- [web] Release 0.2.1 says "the wait before the model is asked went from 1.43 s to 0.25 s" on an M5 MacBook Air — [releases](https://github.com/ThinkFlowLab/openSkydive/releases)
- [code] *Instant.* Browser tab, page, zoom, scroll and text commands run without a model, for finished sentences up to 80 characters, bound to one window that is re-checked before dispatch — [instant.py:1-17](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/instant.py#L1-L17)

**Settling, late answers**
- [code] Normal path: driver observation after the action, or the plan's polling. After a click without a picture the plan waits 0.5 s — [plan_runner.py:137-139](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/plan_runner.py#L137-L139)
- [code] Live-model path: fixed 0.5 s after each action, then re-reads at 1.5 s and 3.0 s if nothing answered. It compares the picture *and* the list, and ignores a change under 12% of the window (the control's own hover or focus look), "or a model clicks again" — [live_brain.py:634-636](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/live_brain.py#L634-L636), [late_answer.py:1-20](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/late_answer.py#L1-L20)

**Interrupting**
- [code] A pause blocks the next model call as well as the next tool. Otherwise the model reads "Stopped" as a result and ends the task — [jiuwen_rails.py:249-276](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/jiuwen_rails.py#L249-L276)
- [code] A new instruction goes into the running task's queue; planned later steps are dropped; a plan stops at the next step. An input step is cut at 15 s — [jiuwen_agent.py:134-148](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/jiuwen_agent.py#L134-L148), [code_loop.py:54](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/code_loop.py#L54)

**Open Dive for comparison**
- [code] Open Dive already carries out each action as it arrives from the model's stream, instead of waiting for the whole reply: `Sources/OpenDiveCore/TaskRunner.swift:277-329`. It polls for an effect every 25 ms, up to 800 ms: `TaskRunner.swift:10-11` — [local source](../../Sources/OpenDiveCore/TaskRunner.swift)

### Inferences
- openSkydive has no eager execution of a streamed tool call in the default agent. Open Dive's core loop is architecturally faster per turn. Its deficit is what happens *before* the first turn and between voice and task.
- A typed plan with a check per step beats an unchecked batch. Since models avoided a separate `run_plan` tool, Open Dive should add an optional `expect` to its existing batched actions, not a second tool.

### Gaps
- No runtime was observed. How often newer versions call `run_plan` is not recorded; the counts are from 17 and 18 December.

## 2. Does it act while the user is still speaking?

### Takeaway
No, not at this commit. It prepares while you speak (hold, connect, warm) and acts when the sentence ends. Early acting existed in v0.3.0 and was measured and removed.

### Cited Findings

**Path today, microphone to first action (cloud voice)**
1. [code] `AVAudioEngine` with voice processing (echo cancellation) — [src-tauri/src/voice/macos.rs:529](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src-tauri/src/voice/macos.rs#L529). [doc] 20 ms frames of 16 kHz PCM go to the bridge — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
2. [code] Local speech detection (Silero VAD). At onset, **first** a soft hold on a running task, then warm the driver, start the local recognizer, open the connection — [live_voice.py:1773-1837](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/live_voice.py#L1773-L1837). [doc] Onset takes 100 to 250 ms; onset to hands held was 17 to 63 ms in an offline replay — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
3. [doc] A sentence stays on the computer until it is longer than a command (2 s, 6 Chinese characters or 4 English words), then streams from its first syllable — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
4. [doc] The sentence ends after 0.5 s of quiet, or 0.8 s when the partial ends in an unfinished phrase ("change it to") — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
5. [code] The cloud "ear" makes one `intent` call: `kind` (request, change, answer, stop, pause, resume, cancel_queued, question, chat, ack, unclear), `evidence` (the user's own words), `complete`, `grave`, `needs_which`, `needs_instead` — [protocol/voice_intent_tool.json](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/protocol/voice_intent_tool.json)
6. [code] One table decides from state × kind; the quoted evidence must be found in the transcript — [voice_decide.py:1-12](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/voice_decide.py#L1-L12), [voice_decide.py:160-165](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/voice_decide.py#L160-L165)
7. [code] What runs is the transcript, never the model's text — [live_voice.py:36-40](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/live_voice.py#L36-L40)
- [doc] "A task starts when you have finished the sentence" — [docs/live-voice.md:449](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md#L449); "early start … which the app no longer does" — [docs/architecture.md:134](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/architecture.md#L134)
- [code] Plain macOS dictation waits longer: 1.5 s without a new word — [src-tauri/src/voice/mod.rs:126-156](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src-tauri/src/voice/mod.rs#L126-L156)

**How early start worked in v0.3.0** (from that tag's source)
- [code] Trigger: the first **three words**, with no other task running. A `listen` tool then returned after five new words, a 0.6 s pause, or the end — [early_speech.py at v0.3.0](https://github.com/ThinkFlowLab/openSkydive/blob/v0.3.0/bridge/openskydive_bridge/early_speech.py)
- [code] Refused until the end: anything the gate would ask about, Return, and any digits ("a number they are saying may go on") — [same file](https://github.com/ThinkFlowLab/openSkydive/blob/v0.3.0/bridge/openskydive_bridge/early_speech.py)
- [code] The front window was read at once but its text was withheld from the model until the sentence proved to be a request — [opening.py at v0.3.0](https://github.com/ThinkFlowLab/openSkydive/blob/v0.3.0/bridge/openskydive_bridge/opening.py)
- [code] Correction rule: the step under way went on only if the final sentence purely *extended* the partial and the rest had no take-back word (no, not, actually, instead, except, only…) — [`only_adds` in early_speech.py](https://github.com/ThinkFlowLab/openSkydive/blob/v0.3.0/bridge/openskydive_bridge/early_speech.py)

**What happened to it**

| When | What | Evidence |
|---|---|---|
| 22 Dec | Added (#334), then made the default (#335). Calculator sentence: median **24.5 s with** early start, **11.2 s without**. The model called `listen` up to six times before acting | [#335](https://github.com/ThinkFlowLab/openSkydive/pull/335) [web] |
| 23 Dec | Off by default (#367). "Type the name Ada, pick Banana" typed "Ada Pi" and submitted it, reported as done; failure in 2 of 6 runs | [#367](https://github.com/ThinkFlowLab/openSkydive/pull/367) [web] |
| 23 Dec | **Removed (#419)** after 35 spoken tasks. First action 2 to 7 s earlier. Median calculator task about 2 s *longer* on macOS. Model calls went from 3, 1, 2 to 14, 4, 5. It also sent words to the provider before knowing they were a request | [#419](https://github.com/ThinkFlowLab/openSkydive/pull/419) [web] |

**Corrections today**
- [doc] While a task runs, a change goes to the next step; a new request is queued and shown ("Next: …"); a cut-off request waits 4 s for its rest; a sentence begun within 1.5 s joins the request just sent — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
- [code] Seven hold words (stop, wait, hold on, pause, 停, 等一下, 暂停) in a sentence of at most four syllables pause at once, locally — [voice_decide.py:30-54](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/voice_decide.py#L30-L54)
- [code] The app's own echo is recognised by content: up to a third of characters may differ, never three in a row — [voice_decide.py:303-322](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/voice_decide.py#L303-L322)

**Open Dive today**
- [code] It opens one app early, only for "open X and/then …", after three agreeing partials — `Sources/OpenDiveSession/Speech.swift:9-33`, [local source](../../Sources/OpenDiveSession/Speech.swift)

### Inferences
- Their failure was **asking a slow cloud model on every fragment**, and letting it type on half-heard words. It does not show that acting on partial speech is wrong.
- A better design has three levels. (a) *Prepare* on any partial, silently: read the front window, warm the model connection, resolve app names. (b) *Do reversible navigation* on a completed clause: open or switch app, open a site, scroll. (c) *Never early*: typing, digits, Return, send, pay, delete.
- Speculate on the model side instead: send the request at a likely end of speech and discard it if speech goes on. This saves the end-of-speech wait without touching the screen. One request, not one per fragment.
- Measure **time to finished task**, not only time to first action. Their early start won the second and lost the first.

### Gaps
- PR texts were read through a page summariser; exact wording should be checked before quoting.
- I found no public source for how OpenAI's Skydive decides. This repo does not know either.

## 3. Screen understanding

### Takeaway
Accessibility tree first, pictures on demand, diffs after actions, and a re-read of the target element before each click. No element marks are drawn on screenshots in the default agent. On macOS the driver is strong.

### Cited Findings
- [code] The prompt says "Default observation is accessibility-first"; pictures only for pixels, OCR only when the tree lacks the target — [driver prompt.py](https://github.com/openJiuwen-ai/computer-use/blob/a42ba925ad758566959737faf4af3d5f4f3e957c/computer_use_agent/prompt.py)
- [code] After a read, a later read returns a tree *diff* against what the model was last given; `full=True` restores the whole — [driver instructions.py](https://github.com/openJiuwen-ai/computer-use/blob/a42ba925ad758566959737faf4af3d5f4f3e957c/interface_adapter/mcp/instructions.py)
- [doc] The reply to an action shows only what changed, unless that is over 4,000 characters and not shorter than the whole window — [docs/jiuwen-agent.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/jiuwen-agent.md)
- [code] macOS window pictures are rendered at the window's size in **points** (not Retina pixels), via ScreenCaptureKit, without cursor and without child windows; the desktop picture is capped at 4096 — [driver WindowCapture.swift](https://github.com/openJiuwen-ai/computer-use/blob/a42ba925ad758566959737faf4af3d5f4f3e957c/os_adapter/macos/Sources/Capture/WindowCapture.swift)
- [code] Pictures get pixel rulers on the right and bottom edges. For a point click the model can call `preview()` and gets a crosshair in a **3x crop**, corrects the point, and clicks in a later call — [driver instructions.py](https://github.com/openJiuwen-ai/computer-use/blob/a42ba925ad758566959737faf4af3d5f4f3e957c/interface_adapter/mcp/instructions.py)
- [code] Each model-written click by number is preceded by a read of that one element (20 to 40 ms on Linux). Reason: a button "Beta" had become "Pay" in 3 of 3 tests — [element_check.py:1-25](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/element_check.py#L1-L25)
- [code] For a click at a point, the text under it is read for the risk check — [point_labels.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/point_labels.py)
- [code] One ledger decides which element numbers are still valid, for every model — [id_ledger.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/id_ledger.py)
- [code] The live-model path instead uses few plain tools (`look`, `click`, `type`, `key`, `scroll`, `steps` up to 16, `press` by name up to 40), points on a 0 to 1000 grid, and a picture after each action — [live_brain.py:107-168](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/live_brain.py#L107-L168)
- [code] macOS driver: sets `AXManualAccessibility`/`AXEnhancedUserInterface` for Chromium and Electron — [AccessibilityActivation.swift](https://github.com/openJiuwen-ai/computer-use/blob/a42ba925ad758566959737faf4af3d5f4f3e957c/os_adapter/macos/Sources/Read/AccessibilityActivation.swift). It delivers background input with `CGEvent.postToPid` after a synthetic key-focus event, and looks up private SkyLight symbols — [BackgroundEvents.swift](https://github.com/openJiuwen-ai/computer-use/blob/a42ba925ad758566959737faf4af3d5f4f3e957c/os_adapter/macos/Sources/Control/BackgroundEvents.swift), [PrepareSyntheticApplication.swift](https://github.com/openJiuwen-ai/computer-use/blob/a42ba925ad758566959737faf4af3d5f4f3e957c/os_adapter/macos/Sources/Control/Prepare/Focus/Passes/PrepareSyntheticApplication.swift)
- [code] The local model GUI-Actor-2B points at a described target. [doc] A 22 px target was hit 17 times in 100 in a whole picture and **99 in 100 with a region** — [docs/local-model.md:246](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/local-model.md#L246)
- [doc] The "58 fps stream" serves only the local click loop. "Neither sends a video stream while it works. The models get single screenshots" — [docs/architecture.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/architecture.md)

### Inferences
- The 17 → 99 result is the strongest argument for *zoom before you point*. It is their local model on their targets; the size of the gain for a cloud model is unmeasured.
- Open Dive sends one picture of at most 1568 px or 1.15 MP (`Sources/OpenDiveCore/Contracts.swift:50`), and I found no text recognition in its sources (searched for Vision OCR names). For canvas pages and small controls, a crop at native resolution plus Apple Vision text would close the gap.
- Window-scoped pictures give more useful pixels than a scaled full screen.

### Gaps
- No accuracy measurement on real Mac apps exists in the repo. Their tests use synthetic canvas pages, Calculator and one form.
- Whether `postToPid` background clicks work on macOS 27 was not verified. Open Dive's CLAUDE.md says a synthetic click does not reach a background app.

## 4. Prompts, tools, context, caching, guards, "done"

### Takeaway
Append-only context for a stable cache, hard trimming only between tasks, and layered refusals with a reason the model can use. The prompts are long and patched. The checks behind "done" are narrow.

### Cited Findings
**Context and cache**
- [code] The history is only appended to within a turn; compaction runs at most once, before the turn's first model call — [jiuwen_agent.py:4-20](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/jiuwen_agent.py#L4-L20), [jiuwen_rails.py:27-40](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/jiuwen_rails.py#L27-L40)
- [code] When a new task begins, earlier tasks keep only the request, calls, results and errors; window text and pictures go — [earlier_tasks.py:1-15](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/earlier_tasks.py#L1-L15)
- [web] Nine tasks in a row had grown a request from about 16,000 to 137,000 tokens and a call from about 1 s to 2 s; in a made-up test the last call fell from 196,658 to 37,994 characters. Seconds saved were not measured — [#702](https://github.com/ThinkFlowLab/openSkydive/pull/702)
- [code] Only when a model refuses the conversation as too long is it cut in steps (8, 4, 2, 0 pictures) and the same call repeated — [jiuwen_rails.py:19-24](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/jiuwen_rails.py#L19-L24)
- [code] Pictures become JPEG above 768 KiB in total. Pixel dimensions never change, so coordinates stay valid, and earlier pictures keep their bytes, so the cache holds — [screenshot_budget.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/screenshot_budget.py)
- [code] Default model `qwen/qwen4-35b-a3b` on OpenRouter with **minimal** reasoning and named fast hosts first; "hosts differ several times over" in speed. The ChatGPT plan runs at low effort — [model_config.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/model_config.py)
- No long-term memory. [doc] Only notes per app: 10 apps, 5 notes each, 200 characters — [docs/using.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/using.md)

**Guards**
- [code] The model writes Python, so a large part of the bridge exists to police code: loops, stored methods, hidden key presses — [code_loop.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/code_loop.py), [code_check.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/code_check.py), [authorizer.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/authorizer.py)
- [code] Risk is judged from the model's own step title and the words on the element. [doc] "It misses some" — [preamble.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/preamble.py), [docs/using.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/using.md)
- [code] "No effect" advice counts repeats, but says that unchanged pixels do not prove that nothing happened — [driver rails.py](https://github.com/openJiuwen-ai/computer-use/blob/a42ba925ad758566959737faf4af3d5f4f3e957c/computer_use_agent/rails.py)

**Before "done"**
- [code] The prompt asks to read back every named value — [preamble.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/preamble.py)
- [code] A deterministic check (`task_outcome.py`) compares the request with the final tree, for unambiguous forms only: quoted field values, checkboxes, pop-ups, sums, save/submit/send — [task_outcome.py:1-5](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/task_outcome.py#L1-L5)
- [code] The final readback runs only when a shared app is set and the outcome needs it, otherwise it returns — [real_agent.py:245-264](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/real_agent.py#L245-L264)
- [doc] The streaming design said "done" wrongly in 3 of its 4 wrong runs; the default in 1 of 4 — [docs/architecture.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/architecture.md)

### Inferences
- Do not copy model-written code as the action format. Open Dive's typed actions need none of that policing.
- Titles as risk evidence are weak. Open Dive's rule (screen text never lowers a tier) is better; keep it.

### Gaps
- Real cache hit rates are not published. The benchmarks ran with caching off.

## 5. Voice: STT, TTS, vocabulary, clean-up

### Takeaway
Two systems. Plain dictation is Apple's old recognizer without hints. Cloud voice is a realtime model as the ear, checked by a small local recognizer. The strong part is the agreement between two hearings, not the recognition itself.

### Cited Findings
- [code] macOS dictation: `SFSpeechRecognizer`, on-device only, refused for a language that does not run on the Mac — [src-tauri/src/voice/macos.rs:136-150](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src-tauri/src/voice/macos.rs#L136-L150). No `contextualStrings` appears anywhere in `src-tauri/src`.
- [doc] Cloud ears: Gemini Live (`gemini-4-live`, default), GPT Realtime (`gpt-realtime-2.1` with `gpt-4o-mini-transcribe`), the same through OpenRouter (never tested with a real key), Qwen Omni — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
- [doc] Local: Silero VAD and X-ASR 160 ms streaming zipformer, Chinese and English, 134 MB — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
- [doc] TTS is the realtime model's own audio, 24 kHz. Quiet by design: it speaks only for a question, a needed OK and a result. There is no separate TTS engine for dictation mode — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
- [doc] Language hint: a one-line transcription *prompt* describing the speaker worked better than a language *code*. With the code, about a third of English commands came back translated into Chinese — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
- [doc] A number heard differently by the two recognizers is read back, only where it may do harm — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
- [code] Self-corrections: when the recognizer writes without commas, the model is given the words with commas — [live_brain.py:214](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/live_brain.py#L214)
- [doc] Cost about $1.4 an hour; capped at $5 in any rolling hour — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)
- [doc] Known misses: "停一下" heard as "听一下"; some single words are lost; a call was missing in 1 of 9 runs; only synthetic voices were tested — [docs/live-voice.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/live-voice.md)

### Inferences
- For the user's complaint about misheard words, this repo offers **no** vocabulary solution. Open Dive should feed names on screen, app names and earlier words into the recognizer as hints. Nobody here does that.
- Worth copying: the ear quotes the user's words, and code checks the quote against the transcript.

### Gaps
- No word error rate is published for any engine.

## 6. Answers, bar, overlay, menu bar, settings

### Takeaway
One calm pill while working, one final answer at the end. No streaming text, no Markdown. Settings are plain but well ordered.

### Cited Findings
- [code] The answer is one `<p class="answer">`, filled by `setText` only when the task is finished — [src/ui/view.ts:1660](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src/ui/view.ts#L1660), [src/ui/view.ts:2339](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src/ui/view.ts#L2339). `package.json` has no Markdown library — [package.json](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/package.json)
- [code] While a task runs, the pill shows only the current step's title, a coloured dot, stop and expand — [assets/appearance/pill.png](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/assets/appearance/pill.png)
- [code] The panel: status and request, input, four modes, then the task as a heading with elapsed time, ticked steps, and the answer in a green box — [assets/appearance/panel.png](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/assets/appearance/panel.png)
- [code] The pill has three fixed widths around one centre: "no step of a task changes it" — [src/styles/glass.css](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src/styles/glass.css)
- [code] One material, four colours with fixed meaning (blue acts, amber your move, green done, red failed), radius 24 px, native HUD vibrancy — [src/styles/glass.css:1-14](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src/styles/glass.css#L1-L14), [src-tauri/src/app.rs:2067-2072](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src-tauri/src/app.rs#L2067-L2072)
- [doc] The screen edge glows blue while it works and amber when it needs you — [docs/using.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/using.md)
- [doc] A button that lets the agent act takes no click for the first half second after it appears or moves — [docs/using.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/using.md)
- [code] Menu bar icon: a monochrome *template* image, so macOS tints it — [src-tauri/src/app.rs:2422-2475](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src-tauri/src/app.rs#L2422-L2475). It had first drawn as a white square; the fix was a transparent 44×44 px export and a test that fails on opaque corners — [docs/superpowers/specs/2026-12-16-overlay-polish-design.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/superpowers/specs/2026-12-16-overlay-polish-design.md)
- [code] All icons come from `brand/*.svg` through one script — [scripts/export-icons.sh](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/scripts/export-icons.sh)
- [code] Settings: sidebar with Models, Voice, Appearance, Shortcuts, Privacy and safety, Notes, History, Updates. Models starts with "In use", then "Your other models" with one-click Use, then "Add a model" — [src/settings/settingsView.ts:31](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src/settings/settingsView.ts#L31), [assets/appearance/settings-models.png](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/assets/appearance/settings-models.png)

### Inferences
- The calm comes from a rule: **model prose during work is never shown.** Only a short step title is. This is the direct cure for "it rewrites a lot of times itself".
- Their settings look like a tidy web form, not a Mac app. Native SwiftUI can look better with the same order.

### Gaps
- Judged from code and three pictures in the repo; motion and feel were not seen.

## 7. Codex, Claude Code, Cursor and plans

### Takeaway
Two separate things. **ChatGPT plan → openSkydive** through "Sign in with ChatGPT", which OpenAI documents for open-source, locally run apps. **Claude Code, Codex, Cursor → openSkydive's hands** through an MCP server. Neither uses the installed Codex or Claude Code as a brain.

### Cited Findings
**ChatGPT plan** (new on 26 December 2026)
- [code] OAuth with PKCE, state and nonce at `auth.openai.com/api/accounts/authorize`, loopback callback `127.0.0.1` on a free port at `/auth/callback`. First sign-in uses the client ID `dynamic_agent_client`; OpenAI returns a client ID of the person's own — [chatgpt_account.py:33-50](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/chatgpt_account.py#L33-L50), [chatgpt_account.py:122-160](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/chatgpt_account.py#L122-L160)
- [code] Scope includes `chatgpt.tokens.use.direct`; the resource is `https://api.openai.com/v1` — [chatgpt_account.py:38-45](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/chatgpt_account.py#L38-L45)
- [code] Calls go to the Responses API with `store: false`, streaming, and only fields that the route accepts — [chatgpt_client.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/chatgpt_client.py)
- [code] The app keeps the refresh token in the system keychain and gives the bridge a short-lived token on request — [src-tauri/src/chatgpt.rs:1-45](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src-tauri/src/chatgpt.rs#L1-L45), [plan_access.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/plan_access.py)
- [doc] It does not read Codex's login files, and never falls back to an API key when the plan is used up — [docs/chatgpt-plan.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/chatgpt-plan.md)
- [web] OpenAI's page: the flow is for "open-source and locally hosted apps"; paid or remotely hosted apps are pointed to an interest form — [OpenAI](https://developers.openai.com/siwc/token-sharing-open-source)
- [web] Limits: no audio, no transcription, no hosted tools, no native computer-use tool, no `previous_response_id`; function tools work — [OpenAI preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)
- [doc] OpenAI does not say which plans work in open-source apps. They tried one account on one Mac: allowed, nine models — [docs/chatgpt-plan.md:9-18](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/chatgpt-plan.md#L9-L18)

**Claude plan**
- [code] Not supported. "Claude plan" and "Gemini plan" are listed as "not yet" — [src/settings/plansNotYet.ts:6](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/src/settings/plansNotYet.ts#L6). The documents say nothing about whether it is permitted.

**MCP server**
- [code] Off by default. The app binary with `--mcp` talks to the running app over 127.0.0.1 with a token. *Drive*: `begin`, `observe`, `act`, `finish`, where the caller's model decides and no openSkydive key is needed. *Hand off*: `run_task`, `set_mode`. Both: `task_status`, `stop` — [mcp_server.py](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/bridge/openskydive_bridge/mcp_server.py), [docs/mcp.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/mcp.md)
- [code] Risky steps are answered by the user in the overlay, not by the caller. A disconnected caller's task ends — [docs/mcp.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/mcp.md)

### Inferences
- *Drive* over MCP is a second, clean way to use a Claude or ChatGPT plan: the person's own installed Claude Code or Codex does the thinking with its own login, and Open Dive only lends hands. Whether Anthropic's terms allow Open Dive to *start* Claude Code itself is not answered here and needs the other researcher's evidence.
- The two halves of the ChatGPT flow can be ported to Swift with `URLSession`, `Network` and Keychain.

### Gaps
- Not run. Eligibility by country and plan is unknown. The website still says that a ChatGPT subscription plays no part, which the code contradicts.

## 8. How "10x faster" is measured, and what supports it

### Takeaway
The number is honest about its method in the docs and misleading as a headline. It measures repeated clicking by a local model. Everyday tasks show no such gain, and the project says so.

### Cited Findings
- [doc] Click test on macOS, 60 s: old agent 15, 15, 11 clicks; new agent with the local model 140, 138, 139. The cloud model made 2 or 3 requests in the whole run — [docs/benchmarks.md:105-109](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/benchmarks.md#L105-L109)
- [web] The website claims 147 a minute at 98.7% and compares with a figure of 10.6 published by OpenAI — [website](https://thinkflowlab.ai/openskydive/). The repo's docs do not contain this run; the closest are 138 to 142 on macOS.
- [doc] Without the local model the new agent made **17 clicks a minute** (one Windows run), about as many as the old — [docs/benchmarks.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/benchmarks.md)
- [doc] The local model needs a 4.5 GB download by hand and is not in the installer; "it is offered but not used: in every qa/demo run so far" — [docs/jiuwen-agent.md:143-150](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/jiuwen-agent.md#L143-L150)
- [doc] Everyday tasks, macOS, 3 runs each, old → new agent (medians): inbox 88.1 → **93.9 s**, export 45.7 → 31.3 s, whiteboard 31.9 → 29.2 s, calculator 11.4 → **12.7 s**, form 15.1 → **15.6 s**. Success 23 of 27 → 24 of 27 — [docs/benchmarks.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/benchmarks.md)
- [doc] Spoken tasks: 17 of 21 right for both designs, with early start **on**, which the app no longer has. Median model call 0.85 s — [docs/architecture.md:119-136](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/architecture.md#L119-L136)
- [web] "93.5% on OSWorld-Verified" belongs to the underlying openJiuwen agent with Claude Opus 5, not to this app — [website](https://thinkflowlab.ai/openskydive/)
- [doc] The four long workflow demos in the README are scripted — [README.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/README.md)
- [code] Tests are many (about 6,200 Python and 1,750 TypeScript test functions by a text count) and mostly use stand-ins. The harness that produced the "through the app" numbers and the spoken round is not in the repo — [docs/benchmarks.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/benchmarks.md)

### Inferences
- The user's "works so well" is best explained by short waits before the first action, the tree-first reading, the calm bar, and a fast default model at minimal reasoning. The 10x figure does not apply unless they installed the local model.

### Gaps
- No public run compares openSkydive with Open Dive or with OpenAI's Skydive on the same tasks.

## 9. Licence

### Takeaway
Porting is allowed with modest duties.

### Cited Findings
- [code] Apache-2.0, section 4: include the licence text, mark changed files, keep copyright and attribution notices, and carry over a NOTICE file if there is one — [LICENSE](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/LICENSE). The repo has no NOTICE file.
- [code] The driver is Apache-2.0 too, copyright Huawei, with its own notice file — [driver LICENSE](https://github.com/openJiuwen-ai/computer-use/blob/a42ba925ad758566959737faf4af3d5f4f3e957c/LICENSE)
- [code] The local model's code is adapted from Microsoft's GUI-Actor (MIT) — [scripts/adapted-code.json](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/scripts/adapted-code.json)

### Inferences
- A Swift port of a specific function is a derivative work: name the source file and commit in a comment, state that it was changed, ship the licence text. Rebuilding an idea from this description needs none of that. The name and logo are not licensed (section 6).

### Gaps
- Not legal advice. Patent and trademark questions were not examined.

## 10. Three lists for Open Dive

### Takeaway
Take the preparation, the checks and the calm. Leave the code-writing agent and the early model calls. Win on Markdown, vocabulary, native Mac quality and safe early action.

### Cited Findings
The evidence for each line is in the section named in brackets. Sizes are my estimates of scope: S = one module, M = several modules and tests, L = a work package of its own.

**Adopt**

| # | What | How in Open Dive | Size |
|---|---|---|---|
| A1 | Only a step title while working, one answer at the end (6) | Never show the model's prose mid-task. Fixed pill widths | S |
| A2 | Prepare at speech onset and when the bar opens (1, 2) | Warm the model connection; read the front window locally; send nothing | S |
| A3 | First look for the app the request *names*, not only the one in front (1) | Resolve the name, read that window, put it in the first observation | S |
| A4 | A check per action in a batch (1) | Optional `expect` on existing tools; stop with "the app shows instead …"; end the task when the last check proves it | M |
| A5 | Soft hold on speech, then decide (2) | No new step while the person speaks; the step under way finishes; an "mm-hm" lets go | M |
| A6 | Intent with quoted evidence (2, 5) | `kind`, `evidence`, `complete`, `needs_which`; code checks the quote; what runs is the transcript | M |
| A7 | Send only what changed after an action; drop old windows when a new task begins (3, 4) | Tree diff against the last observation; append-only inside a task | M |
| A8 | Zoom before a point click (3) | A `zoom` tool or automatic crop at native resolution, plus Apple Vision text | M |
| A9 | Late-answer rule (1) | Re-read at about 1.5 s and 3 s before saying "no effect"; ignore the control's own hover change | S |
| A10 | Sign in with ChatGPT for open-source apps (7) | Port the flow; Keychain; plan never falls back to a key | L |
| A11 | MCP server with *drive* and *hand off* (7) | Same gate, answers only from the person | L |
| A12 | Template menu bar icon with a test, icons from one SVG (6) | Test that the asset is there, a template, and transparent | S |
| A13 | Half-second guard on a new "Allow" button (6) | | S |
| A14 | A timing log per run with no user content (4) | Hearing, model, hands, waiting | S |

**Avoid**
- Asking a cloud model on every speech fragment, and typing or entering digits on half-heard words (2).
- Model-written Python as the action language, and the policing it needs (4).
- Three processes (Rust, web view, Python) and 59 driver patches.
- Fixed waits of 0.5 s per action and 1.2 s per picture, as in the live design (1, and [docs/architecture.md](https://github.com/ThinkFlowLab/openSkydive/blob/522d0ffaf1e5db02185cd6e2146439f74d24e22d/docs/architecture.md)).
- A headline number from a click test.
- A separate `run_plan` tool that models ignore (1).
- Voice rules grown to an 80 KB document. The user cannot predict them.

**Beat them here**
- **Markdown answers**: they have none (6).
- **Eager actions from the model's stream**: Open Dive already has it, they do not (1).
- **Safe early action**: reversible navigation on complete clauses by local code, plus one speculative model request at the likely end of speech (2).
- **Recognition with context**: hints from screen, apps and history. They have none (5).
- **Faster end of speech**: Open Dive's hold-to-talk needs no silence timer; they wait 0.5 s, or 1.5 s in dictation (2).
- **Native Mac quality**: menu bar, settings, overlay in SwiftUI against a web form (6).
- **A published benchmark on real Mac apps**, with time to finished task and wrong "done" counts (8).

### Inferences
- Order by effect on the user's complaints: A1 and Markdown, then A2/A3, A8, A6 with vocabulary hints, A4, then A10.

### Gaps
- None of the expected gains is measured in Open Dive. Each needs a before and after run.
