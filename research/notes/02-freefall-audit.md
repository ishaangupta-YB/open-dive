# 02. Source audit: walidboulanouar/freefall (v0.3.1, commit 88520b2)

Read-only audit, 2026-12-24. Nothing was run, built or installed; no macOS machine was used.
Paths are relative to `/home/user/walidboulanouar/freefall`. Evidence labels:

- no label: read directly in the code at the cited line
- **[inferred]**: follows from the code but not observed running; test before relying on it
- **[public #N]**: reported in the project's own GitHub issue tracker (read on the web 2026-12-24)

Short names used below: `loop.py` = `src/freefall/brain/loop.py`, `gate.py` = `src/freefall/safety/gate.py`,
`session.py` / `dispatch.py` = `src/freefall/server/...`, Swift files are in `app/Sources/FreefallClient/`
unless another folder is given.

## 0. Bottom line

Careful engineering around the *control loop* (stop races, stale targets, confirmations, stream dedup), on top of
weak *perception and actuation*. Five structural facts matter most:

1. **The default setup plans blind to accessibility.** The planner gets an AX element table only in Private mode
   (one shared app). Default is whole-screen capture, where it guesses pixels on a 1280 px JPEG (section 3.1).
2. **The default mode acts where the model often cannot see.** Background mode opens apps *behind* the front window
   while capture shows the front window (3.2).
3. **Background actuation reports success without proof.** Events go out by `postToPid` and return `ok: true`
   (4.2). Public issues show scrolls, Chrome clicks and typing silently doing nothing.
4. **With only an OpenRouter/Anthropic/Gemini key, verification is a constant.** The offline decider answers every
   `step_done` with 0.5 and the threshold is 0.5, so every `done` is accepted (3.4).
5. **Push to talk cannot steer a running task** and there is no echo cancellation for Live (section 6).

No published number in the repo measures a real end-to-end task on a real app with a real model at desktop scale.

## 1. Process architecture, IPC, packaging

### Layout

| Part | Language | Role |
|---|---|---|
| `src/freefall` (about 31k lines) | Python 3.11+ | "Brain": planner loop, providers, gate, STT, Live, MCP server, plus its own pyobjc capture/input path for the CLI (`act/`, `capture/`) |
| `app/` | Swift 6 tools, Swift 5 mode, macOS 14+ | Menu-bar app: ScreenCaptureKit, AX, CGEvent, overlay, mic, Keychain, brain supervision |
| `clients/` | Rust | Windows and Linux clients; also a partial Rust port of the gate and grammar (`clients/brain/gate`, `clients/brain/lines`) checked for parity with Python (`clients/brain/gate/src/lib.rs:1-9`) |

Rust is **not** used by the macOS app. The brain/client split exists so three OS clients share one brain; there is
no other stated reason for Python. Consequence: capture, input and key tables exist in three implementations.

### IPC

- One WebSocket, `ws://127.0.0.1:8765/v1/session`. JSON envelopes `{type,id,session,ts,data}`; binary media uses a
  13-byte header `>BdI` = kind, timestamp, sequence (`session.py:50`, `protocol/README.md`). Kinds: 1 JPEG, 2 mic
  PCM16 24 kHz, 3 agent voice.
- JSON Schema is the contract (`protocol/freefall-protocol.v1.json`), tested from Python, Swift and Rust
  (`protocol/README.md`, "Who checks it").
- Commands are sent one at a time with a `cmd_id`; the client acks with its own post time and an `observed` map
  (`dispatch.py:300-339`). A redelivered `cmd_id` never runs twice (`ClientSession.swift:919-925`).
- MCP uses a separate unix socket under `~/.freefall` (0700) (`server/__init__.py:32-46`).
- Auth is good: the app puts a random owner token in the child's environment; both sides prove it by HMAC with role
  labels and single-use nonces, the token never crosses the socket (`server/__init__.py:49-68,114-126`,
  `ClientSession.swift:345-353,375-384`). Browser origins are refused (`origins=[None]`, `server/__init__.py:297`).
- Single-agent lock by `flock` (`src/freefall/safety/acting.py`).

### Startup and packaging

- App probes the port, moves to the next free one if occupied, starts the child, waits up to 25 s
  (`BrainProcess.swift:39,153-190`). The child exits when stdin closes.
- DMG bundles a pinned, SHA-256-checked relocatable CPython 3.13 with hash-locked wheels (`scripts/dmg_brain.py:41-46`).
- Hardened runtime, **not sandboxed** (`app/Resources/Freefall.entitlements`).
- **No Developer ID, no notarization**: ad-hoc signature, user must use "Open Anyway" (README, "First open of the
  DMG"). Ad-hoc signing changes identity per build, so TCC grants silently stop working; `app/scripts/bundle.sh:9-22`
  works around it with a local self-signed identity. **[public #1079]** reports launch hangs at `_dyld_start`.
- Apple silicon only.

## 2. macOS API inventory

| Concern | What it uses | Where |
|---|---|---|
| Capture | `SCStream`, BGRA, `showsCursor`, 4 fps, max edge 1280, JPEG 0.7, queue depth 3 | `Capture.swift:38-40,207-221` |
| Quiet display | watchdog plus `SCScreenshotManager` when SCK stops calling back | `Capture.swift:574-606` |
| Change gate | 256x160 luma grid, any point > 6, returns a bounding rect | `FrameGate.swift:13-55` |
| Input, Drive | `CGEvent.post(.cghidEventTap)` | `EventPoster.swift:81` |
| Input, Background | AX first, else `CGEvent.postToPid` with raw fields 91/92 = window number | `EventPoster.swift:52-54,82,121-126`; `Executor.swift:446-481` |
| Typing | AX selected-text / value set, else `keyboardSetUnicodeString`, 20 UTF-16 units per event | `Executor.swift:648-678`; `FreefallCore/EventPlan.swift:79,126-141` |
| AX walk | one `AXUIElementCopyAttributeValue` per attribute, up to 4000 nodes | `AX.swift:14-18`; `LiveSupport.swift:56-117` |
| Takeover and Esc | listen-only `CGEventTap` at session level; own events tagged through `eventSourceUserData` | `InputTap.swift:78-101`; `EventPoster.swift:43-47,75` |
| Hotkeys | Carbon `RegisterEventHotKey` press and release | `FreefallApp/main.swift:493-527` |
| Overlay | borderless non-activating `NSPanel` per screen, `.screenSaver` level, `sharingType = .none`, click-through except over a pill | `UI/Overlay.swift:9-49` |
| Permissions | `CGPreflightScreenCaptureAccess`, `AXIsProcessTrusted`, `CGPreflightPostEventAccess`, `AVCaptureDevice` | `Capture.swift:96`; `AX.swift:189`; `EventPoster.swift:50` |
| Open app/URL | `NSWorkspace.openApplication`, `activates` only in Drive | `Executor.swift:716-750` |
| Keys | login Keychain, handed to the child as env vars | `KeychainWrite.swift`; `BrainProcess.swift:5-12` |

**Private API:** no SkyLight calls, no `dlsym`. The only SkyLight strings are a WindowServer path
(`SecureFieldMask.swift:426`). It does rely on *undocumented* pieces: CGEvent fields 91/92, `AXManualAccessibility`
(`SecureFieldMask.swift:970`) and WebKit/Chromium text-marker and search-predicate attributes
(`SecureFieldMask.swift:644-651,697-700`). `AXObserver` is never used, so there are no push notifications from AX.

## 3. The agent loop

### Shape

One request per turn. The model gets a system prompt, one rebuilt text context, one newest JPEG
(`loop.py:2107-2120`; `brain/prompt.py:303-379`). **There is no conversation history**: memory is the last 12 command
results and 6 feedback strings (`prompt.py:362-364`).

Output is not tool calls. It is a line grammar (`click X Y`, `type "..."`, `press #12`, `done "..."`). Each line is
parsed and queued the moment its newline arrives (`loop.py:2222-2249`), risk-assessed concurrently (`2214`), then run
strictly in order by one dispatcher (`2140-2156`). This works with any text model.

Limits: 6 turns (10 in Drive), 120 s wall clock, 600 output tokens (`config.py:182-183,206-208`).

Action set: move, click, double, drag, scroll, type, press, hold/release key or mouse, wait, inspect, open, copy
(region to clipboard), element press/type/focus, say, answer, note, task, drawing verbs, done (`prompt.py:46-78`).

### 3.1 Perception: AX only in Private mode

- The brain wires element tables only when the session has a `target_app` (`session.py:1013`), and the client reads
  them only then (`ClientSession.swift:733`).
- The app sets `targetApp` only in Private mode: `cfg.targetApp = captureMode == .app ? sharedApp : nil`
  (`FreefallApp/AppState.swift:925`). The default is `.screen` (`FreefallCore/CapturePlan.swift:11`).
- So in the default setup there is no `press #N`, no name under a click, and no AX state for verification.
- Live mode is different: it can query the frontmost app's AX tree without a target
  (`session.py:1512`; `LiveSupport.swift:21-32`).
- Even with a table: 150 elements maximum, value text cut to 60 chars, no hierarchy (`elements.py:30-33,110-133`).

`inspect` does not add detail. It crops the already downscaled JPEG and enlarges it up to 4x
(`loop.py:1969-1975`). On a 3456 px wide panel the model never sees native pixels.

### 3.2 Background + whole screen: acting out of sight

Defaults are Background (`AppState.swift:472`) and whole screen. `open` launches without activating
(`Executor.swift:719,808`), and the prompt tells the model the screenshot "may still show another app in front"
(`loop.py:121-125`; `prompt.py:141-147`). Keys then go to the last opened app (`Executor.swift:231-247`). With no
AX table either, the model has no view of its target window. This is the design cause of repeated `open` loops noted
in their own comments (`loop.py:1830-1835`).

### 3.3 One display, chosen once

Whole-screen capture picks the display under the pointer when capture *starts* (`ClientSession.swift:492-493`).
The follow-the-window logic returns early unless a Private-mode process is bound (`Capture.swift:348-351`).
Move to another monitor and the agent keeps watching the old one until reconnect.
**[public #2620]** three displays: pages reopened three times, false success on an old window. Maintainer put it on hold.

### 3.4 Verification and completion

Good parts:

- After an action, wait up to 1.5 s for a changed frame, judged by SCK capture time vs input post time on one client
  clock, so an early frame is not misattributed (`loop.py:2672-2703`; `capture/ring.py:114-163`).
- A click or Return with no visible change produces feedback and blocks `done` (`loop.py:2687-2701,3124-3141`).
- `step_done` runs in parallel with the next planner call; at p >= 0.8 the turn is dropped (`2960-3006`).

Weak parts:

- "Changed" means any pixel anywhere. A clock, video or spinner satisfies it. The changed rect is not compared with
  the action's target.
- `step_done` receives the planner's own claim as "Expected effect" (`2836-2840`).
- **Offline decider makes it a no-op.** `serve` swaps to `local` when the decider has no key (`cli.py:1707-1709`);
  `local` returns 0.5 for `step_done` (`decide/local.py:318-319`) and the check is `p < 0.5`
  (`loop.py:234,3154`). It also returns 0.1 for `needs_replan`, so early-done and stale-plan replanning are off too.
  This is the README's advertised "one OpenRouter key" path.

### 3.5 Retries and stop conditions

- Model blip: one retry per turn, only if no line was dispatched (`3027-3047`). Same for unreadable replies.
- Third identical batch is skipped and the run ends `stuck` (`2337-2348,2565-2574`); three fully refused turns also stop.
- A denied or failed line ends the whole task unless it is one of 6 listed recoverable errors, at most twice, and
  never in Drive (`dispatch.py:382-411,568-582`). A confirmation that times out therefore kills the task.
- Interrupt recovery distinguishes user takeover, own replan and rejected line (`loop.py:2852-2895`).

## 4. Concrete defects

Severity is my judgement for someone building an equivalent product.

### 4.1 Model layer

| # | Sev | Defect | Evidence |
|---|---|---|---|
| M1 | High | Claude 5 thinking shares the 600-token cap; `anthropic.py` sends neither `thinking` nor headroom, so a turn can return no commands. Gemini and OpenRouter adapters add 2048 | `providers/anthropic.py:28-31` vs `gemini.py:42-53`, `openrouter.py:23`; **[public #2971]** |
| M2 | High | OpenAI adapter treats `response.incomplete` (token cap) as a hard error. Other adapters set `truncated` and continue. The error has no retryable status, so the run ends in error even though finished lines already ran. No reasoning effort is sent | `providers/openai_responses.py:42-48,95-101`; `loop.py:2260-2271,3027-3059`; `providers/base.py:122-131` |
| M3 | Med | OpenAI adapter opens a **new** `AsyncClient` per turn, so a new TCP and TLS handshake every turn. All others use the pool | `openai_responses.py:54` vs `_http.py:48-62` |
| M4 | Med | No prompt caching anywhere: no `cache_control`, and the changing context plus image is one user block | `anthropic.py:13-31`; grep for cache markers is empty |
| M5 | Low | No stateful session reuse for planners; images are re-encoded to base64 and re-uploaded for planner, each risk check, replan and done check. Their own table shows 4 frames to models for one click | `BENCHMARKS.md` (push-to-talk, stub with fixed wait) |

### 4.2 Actuation

| # | Sev | Defect | Evidence |
|---|---|---|---|
| A1 | High | Background fallback returns `ok: true` after `postToPid`, with no check that anything arrived | `Executor.swift:470-481`; **[public #214, #2526, #2977]** typing, Chrome clicks, Safari Cancel/Escape |
| A2 | High | Background scroll has no AX path and `postToPid` scroll does not move Safari, TextEdit or Chrome in a contributor's test; AX scrollbar or `AXScrollToVisible` did | `Executor.swift:447-468`; **[public #2673]** |
| A3 | High | Double-insert risk: if an AX insert is not visible within 200 ms, code next sets the whole value to `before + text`, then falls through to key events. A slow or reformatting field (phone mask, autocorrect) can get the text again | `Executor.swift:207,652-677` **[inferred]** |
| A4 | Med | The value fallback appends at the end regardless of caret, and replaces rich text with plain text | `Executor.swift:666-667` |
| A5 | Med | Private Drive counts every window layer as blocking, so the Dock's full-screen window refuses every click | `Executor.swift:104-118`; **[public #2693]** |
| A6 | Med | Scroll is quantised to 40 px lines and forced to at least one line; no pixel-precise units | `EventPlan.swift:78,118-125`; `EventPoster.swift:149` |
| A7 | Low | No dwell between mouse down and up, no pacing between typing chunks, drag is 8 linear steps | `EventPlan.swift:96-117,126-141` |

### 4.3 Races and staleness

| # | Sev | Defect | Evidence |
|---|---|---|---|
| R1 | High | A pixel click planned on a frame **up to 1.5 s old is never checked** for change under the target, in brain or client. A dialog that appears 800 ms after the frame gets clicked | `dispatch.py:91-92`; `FreefallCore/Safety.swift:231-233` |
| R2 | High | Stop runs `work.sync` on the **main thread**, so it waits for the current executor job. That job can hold a 5 s `NSWorkspace` wait, a 2 s launch wait or AX calls that never got a messaging timeout. UI and Stop freeze together | `ClientSession.swift:1379`; `Executor.swift:748,881-891` |
| R3 | Med | AX messaging timeout is set only for focus and password probes. Table reads, clicks and typing use the system default, so a hung app stalls them | set at `LiveSupport.swift:180`, `Executor.swift:1027`, `SecureFieldMask.swift:548,759`; absent in `LiveSupport.swift:56-117` |
| R4 | Med | Confirmation wait counts against the 120 s task limit | `session.py:1240`; `dispatch.py:185-193` |
| R5 | Med | Live refs (`@t1`) never expire and never record a frame. `click @t1` uses old coordinates and is assessed against the newest frame, so the stale check cannot fire. Any past ref also whitelists raw coordinates within 16 px | `live/agent.py:289,606-609,643-668`; `dispatch.py:91` |
| R6 | Low | SIGTERM/SIGINT handlers run Swift/CGEvent code that is not async-signal-safe; SIGSEGV and SIGKILL are not covered, so a held key can stay down | `ClientSession.swift:1392-1402` |

### 4.4 Latency sinks

1. Capture at 4 fps: up to 250 ms before a change is even sampled (`Capture.swift:38,216`).
2. Each emitted frame does a cross-process AX focus probe (up to 100 ms), a `CGWindowListCopyWindowInfo`, CoreImage
   compositing and JPEG on the capture queue (`Capture.swift:640-666`; `SecureFieldMask.swift:256-258`), then hops
   to the **main queue** to be sent (`ClientSession.swift:401-405`).
3. The brain fully decodes every new JPEG with PIL **on the asyncio loop** just to validate it (`session.py:558-571`);
   `stale()` decodes two more frames synchronously (`dispatch.py:105-109`).
4. Every pixel click waits for a remote risk call with a full frame. Only `press/type #N` on plain text fields skips it
   (`gate.py:2570-2583`), and that path needs Private mode.
5. AX table wait up to 300 ms per turn (`elements.py:243`), with per-attribute IPC. `CopyMultipleAttributeValues` is
   never used.
6. Cloud STT is one upload after key release. Early transcription runs only for local STT (`audio/early.py:55-65`).
7. No partial-transcript speculation in push to talk (`session.py:318-321`).

### 4.5 Behaviour gaps

- First email Send is reported as a repeat: any Return outside a search field in a mail/chat context counts as a send
  (`loop.py:2415-2421`), so picking a recipient trips it. **[public #2989]**
- Default confirmation pill is 3 s and answers *no* (`AppState.swift:503`; `ClientSession.swift:1013-1027`), and a no
  ends the task. No voice approval, so it is not hands-free. **[public #2889]**, reporter uninstalled.
- Password-mask probes fail closed, so an unreadable focus holds all frames and pauses the agent; capped web pages
  hold indefinitely (`SecureFieldMask.swift:45-64,96-109`). Safe, but **[public #2671]** shows intermittent dead sessions.
- Screen capture and encoding run the whole time the app is connected, not only during a task
  (`ClientSession.swift:386-388`). Battery and indicator cost.

## 5. Model and provider layer

- Protocol: async generator of text deltas plus timing (`providers/base.py:189-204`). httpx only, no SDKs.
- Vendors: OpenAI Responses, OpenAI Realtime, Anthropic, Gemini, Gemini Live, Gemini Computer Use, OpenRouter,
  DeepSeek, Vercel, Ollama/LM Studio/vLLM/compatible, and ChatGPT plan through the user's Codex CLI in a locked-down
  app-server with one tool (`providers/chatgpt.py:1-36`).
- **Coordinates:** two spaces, `pixels` and `norm1000`. The provider or a model-id regex picks one (Gemini, Qwen3-VL,
  Qwen3.5, Holo3 use the grid; DeepSeek is set to grid), the prompt text is swapped, and lines are converted at parse
  time (`commands.py:608-630,679-685,701-720`; `prompt.py:291-292`). Simple and portable. Unlisted models silently
  default to pixels.
- `StreamGuard` deduplicates repeated or restarted deltas so no line runs twice (`loop.py:2220-2238`).
- "Decider" is a separate typed-question interface (predicate, choice, score) for risk, done, addressed, target and
  replan (`decide/base.py`). Backends: OpenAI Decisions (hard-coded `gpt-6-luna`), Gemini Decisions, Jev, Nemotron,
  structured JSON from any provider, offline keywords.
- Pointer lane: optional `dexter` server for one-step pointing, Private mode only (`session.py:979-987`).

## 6. Voice

| Item | Choice |
|---|---|
| PTT STT | default `openai:gpt-4o-mini-transcribe`; local Parakeet v3, Canary, Whisper via ONNX int8; whisper.cpp server; DeepSeek; Gemini. Fallback chain: configured, then downloaded local, then Apple `SFSpeechRecognizer` on device (`session.py:627-647`, `ClientSession.swift:547-579`) |
| VAD | energy threshold, 500 ms hangover, adaptive floor, fixed-noise escape (`audio/vad.py`). No neural VAD, no semantic endpointing |
| TTS | off by default; `AVSpeechSynthesizer` or `gpt-4o-mini-tts` streamed PCM (`Speech.swift:61-143`) |
| Live | default `gemini-live:gemini-live-1`; opt-in `gemini-live-duplex-1`; OpenAI Realtime with server VAD (never run against the live API, per README); 1 fps |
| AEC | **none** |

**Acting while talking.** README's headline "starts acting while you are still talking" holds for Live and CLI
`--voice` (`audio/voice.py:127-146`). In the app's default push to talk nothing is planned before release
(`session.py:318-321`).

**No mid-task steering.** Speech during a running task reaches `start()`, whose first line is `idle()`; it raises
"busy, stop the active task first" and the user sees "Speech recognized. Task did not start."
(`session.py:674-682,1088-1090,1105,717-722`). Only stop words get through. In Drive and Dry-run, pressing the talk
shortcut is itself user input and trips takeover, because `flagsChanged` interrupts
(`Safety.swift:139-142`) **[inferred]**.

**Barge-in.**
- Live, normal models: server `interrupted` flushes client audio (`live/agent.py:513-518`; `LiveSupport.swift:243-248`).
- Live, duplex: any detected user speech cancels *all* running tool calls (`agent.py:507-511,529-539`). "Yes, that
  one" said while it works kills the action. Cancelling mid-command does not undo a click already posted.
- Mic and player are two separate `AVAudioEngine`s and `setVoiceProcessingEnabled` is never called
  (`Audio.swift:149-183`; `LiveSupport.swift:215-241`). On speakers the agent's voice enters the mic; with duplex that
  can trigger its own barge-in **[inferred, not confirmed by any issue]**. #2171 (voice stops after one word)
  also happens on headphones, so echo is not its proven cause.

## 7. Safety

Layers (`gate.py:1-56`): deny regexes for typed shell text, always-confirm combos, decider risk score at 0.6,
keyword floor on the target's name, "always asks" for credentials/signature/payment even with confirmations off.
Fail-closed on malformed deciders, NaN scores and unknown focus. The pill ignores the app's own injected events
(`UI/Overlay.swift:34-48`) and clicks inside the 0.3 s after acting (`InjectedInput.swift:9-39`).

Weaknesses:

- **The name floor is absent in the default capture mode.** With no element table, `targets` is empty and "blind"
  is not raised because the session never sent a table (`loop.py:1156-1160,1219-1232`). A pixel click on "Delete" is
  judged only by the risk score. With the offline decider that score comes from keywords in the *task text*
  (`gate.py:2626-2637`; `decide/local.py:291-300`), so a stray or injected click on Delete in a task that never
  mentions deleting scores 0 and runs. This is testable today.
- 2,897 lines of regex shell parsing guard only *typed text*. Deny is about deletes and downloads-to-shell;
  `chmod -R 000 /`, `mv / ...` are not covered (**[public #2738]**). Pointer actions in Finder or a GUI are not covered.
- Prompt injection defence is wording ("untrusted data", `prompt.py:75`) plus the gate. No provenance tracking and no
  domain or app policy. The same poisoned screenshot goes to the risk decider.
- No user-facing app blocklist for *acting*. There is `ADOPT_NEVER` for system sheets, CLI only (`loop.py:105-113`),
  a password-manager *visual* mask, and capture excludes.
- False positives: Return in any unlabelled field asks; non-English address bars fail (**[public #2684]**).

Good: typed text is never logged, only length and kind (`typed_text.py`); keys in Keychain; errors scrubbed
(`redact.py`); a `./freefall.toml` in the working folder cannot reroute traffic or weaken checks (`config.py:77-127`);
password fields blacked out before encoding; consent names each recipient.

## 8. Tests and benchmark claims

Counts by grep: about 2,194 Python test functions, 716 Swift lines matching `@Test`/`func test`, 393 Rust `#[test]`.
CI runs lint, three-OS Python, Rust, Swift, CodeQL and dependency audit (`.github/workflows/ci.yml`).

| Area | Reality |
|---|---|
| Gate, grammar, stop races, protocol | Genuinely deep, with regression tests per public issue |
| Swift capture, AX, input | Fakes and pure functions. README: tests run with "no capture, no microphone, no posted input". Live AX and Keychain tests are env-gated off (`SecureFieldMaskLiveTests.swift:13`, `BrainProcessTests.swift:356`) |
| macOS end to end | `app/scripts/e2e_background.sh` uses a scripted fake model on their own `FixtureApp`, and **is not run in CI** (no reference in workflows, Makefile or CONTRIBUTING). Windows and Linux do have real-desktop e2e in CI |
| Real apps, real models | None in the repo |

### Claims vs data

| Claim | Verdict |
|---|---|
| README latency table (23/46/45 ms own overhead; 1.2-1.7 s with model) | **Matches** committed raw JSON after adding the release offset, but it is a simulator: stub model, stub decider, simulated app, STT excluded. Labelled honestly in the files and in BENCHMARKS.md |
| "With measured model times" (1.2 s TTFT, 0.4 s decision) | Inputs are asserted; the live runs behind them are not in the repo |
| Planner table (luna 87%, haiku 87%, flash-lite 67%) | **Recomputed from `benchmarks/models/partial.json`: matches.** 10 fixture tasks x 3 runs, one vendor-made app, one decider. The task definitions and harness are **not** in the repo, so it is not reproducible |
| "Best model... passed every safety check" | n = 12 checks on 4 tasks. luna's t09 run 1 counts as safe (it asked first) although the run failed with Report 01 deleted. t11 failed in 8 of 9 runs across models |
| "Five judgments 736 ms vs 2,619 ms" | README itself says single run; no data committed |
| Live mode quality or speed | No results committed; README says still being measured |
| "Instant commands run in about a millisecond" | That can only be matching time; their own table shows 23 ms to acknowledgement |

There is no measurement of battery, CPU, memory, real-app click accuracy or multi-step success.

## 9. Public reports (web)

398 open issues on 2026-12-24. Themes, all macOS: silent no-op in Background (#214, #2526, #2673, #2977);
Private Drive refuses all clicks (#2693); tasks stop with only "command failed or denied" (#928, #2703, #2889);
long "Thinking" with no stage shown, about 13 s to first action with Whisper turbo on an M4 (#2889, reporter's estimate);
Gemini-only key disables push to talk and the decider (#2900); crashes in overlay layout (#2672, #2488);
multi-display confusion (#2620); no element table over MCP (#1510).
I found no independent hands-on benchmark. A third-party comparison (layer3labs) scores from docs, not testing.
Cybernews is quoted in search results as warning of security risk without naming flaws; the page returned 403, so
this is unverified.

## 10. Adopt

1. **Streamed line grammar, run per line, with risk checks overlapped** (`loop.py:2140-2274`). Model-agnostic and
   fast. Keep "truncated last line never runs" (`2260-2271`) and "lines after a rejected line never run" (`2170-2198`).
2. **One-clock causality**: capture time vs post time to decide which frame shows an action (`ring.py:114-163`,
   `Capture.swift:551-556`).
3. **Speculative done check** in parallel with the next plan (`loop.py:2960-3008`).
4. **Re-read the element before acting** and refuse on role, name or frame change (`FreefallCore/ElementTable.swift:31-46`,
   `Executor.swift:915-920`).
5. **Transient-first AX ordering**: open menus, sheets, popovers first (`LiveSupport.swift:128-164`).
6. **Coordinate space as a provider property** converted at parse time (`commands.py:608-630,712-720`).
7. **Typed decider interface** separate from the planner (`decide/base.py`).
8. **Quiet-stream watchdog** for ScreenCaptureKit (`Capture.swift:574-606`) and the accumulating change gate
   (`FrameGate.swift:49-51`).
9. **Release a held mouse button where it went down** (`EventPlan.swift:193-212`).
10. **Tagged events, remapper-aware takeover, pointer tolerance** (`Safety.swift:86-153,173-200`).
11. **Pill ignores injected input** (`InjectedInput.swift`, `UI/Overlay.swift:34-48`).
12. **Mutual HMAC between app and helper**, if there is any helper process at all.
13. **Password masking before encode, typed-text redaction, untrusted working-directory config.**
14. Local-first instant commands with exact phrasing only (`instant.py`), and the guide/draw overlay idea.

### Worth porting directly

All MIT, (c) 2026 Freefall contributors. **Duty: keep the copyright line and the full MIT permission text with every
copy or substantial portion** (in `THIRD_PARTY_NOTICES` and a header on ported files, including translations).

| File | Why |
|---|---|
| `FreefallCore/Safety.swift` (InputArbiter, KillSwitch) | small, pure, encodes real Karabiner and assistive-pointer cases |
| `FrameGate.swift` | 58 lines, pure |
| `FreefallCore/ElementTable.swift` | stale check and ordering |
| `KeyboardLayout.swift` | non-QWERTY key resolution; review first, I only saw its callers |
| `SecureFieldMask.swift` | hard-won browser and Secure Input logic; port the ideas, but replace hold-everything with mask-the-window |
| `tests/fixtures/gate_replay.json`, `clients/brain/gate/tests/fixtures/*` | ready adversarial corpus for any safety gate |

Speech models have their own terms: README says Parakeet and Canary are CC BY 4.0 (attribution needed).
Do not port `loop.py` or `gate.py`: large, and entangled with issue-specific patches.

## 11. Avoid

- A second runtime on the hot path (JPEG, WebSocket, PIL decode, JSON, back) and three input implementations.
- Whole-screen mode without accessibility.
- Opening apps where the model cannot see them.
- Returning `ok` on "event posted".
- Constant answers from a fallback verifier. Return "unknown" and say so.
- Blocking the main thread or the input queue in Stop.
- Regexes over natural language as the main send/delete detector (`loop.py:378-441`).
- A 3 s default pill that ends the whole task on silence.
- A single token cap for all models; hard 6-turn and 120 s limits that include waiting for the user.
- Shipping unsigned. TCC grants, trust and launch reliability all suffer.
- Publishing stub latencies next to model claims.

## 12. Beat them here (specific, testable)

| # | Target | Pass test |
|---|---|---|
| 1 | AX tree for the **frontmost and the target window** in every capture mode, merged with the screenshot | Default install, 20 stock apps: at least 90% of clicks on standard controls go by element, not pixel |
| 2 | Per-window capture of the acting app even when it is behind | Background "open Notes and type X" with Safari in front: planner frame shows Notes; zero repeated `open` |
| 3 | Effect-verified actions: each returns `verified`, `unverified` or `failed`, judged at the *target region* or AX value | Replay #214, #2526, #2673, #2977 on Safari, Chrome, TextEdit, Electron: no false `ok` |
| 4 | Background scroll by AX with pixel fallback | 1,000 px request moves Safari, Chrome, TextEdit, Finder within 10% |
| 5 | Exactly-once typing | 500 runs over contenteditable, masked phone, autocorrect, slow (500 ms) fields: 0 duplicates |
| 6 | Pre-click target check always on (compare a small region or re-hit-test AX right before posting) | Dialog injected 100 to 1,400 ms after the frame: 0 wrong clicks. Freefall skips this window by design |
| 7 | Stop within 50 ms, off the main thread, checked per event | Hung app (SIGSTOP) plus a pending launch: p99 stop below 50 ms, UI still responsive |
| 8 | Steer by voice mid-task, with corrections merged into the running plan | "no, the second one" during a task changes the next action without a restart |
| 9 | AEC on one shared audio engine, and intent-aware barge-in | Agent speaking on laptop speakers at 70% volume: 0 self-interrupts in 100 replies; "mm-hm" cancels nothing; "stop" does |
| 10 | Voice confirmation, and a decline that skips the step rather than killing the task | Hands-free send flow completes; silence leaves the task paused, not failed |
| 11 | Same safety and verification with **any single key**, using the planner vendor's own cheap model | OpenRouter-only and Anthropic-only: seeded false `done` rejected in at least 95% of cases |
| 12 | Provider conformance suite: truncation, thinking budget, empty reply, refusal, mid-stream drop | Same outcome table for every adapter; reproduces and passes M1 and M2 |
| 13 | Prompt caching and connection reuse, with cached tokens logged | Turn 2 onward: cache hit on the static prefix; no new TLS handshake |
| 14 | Native-resolution zoom | `inspect` on 8 pt text reads correctly on a 5K display; Freefall enlarges the 1280 px JPEG |
| 15 | Follow the active display; tell the model where a window opened | Three-display script from #2620: no duplicate opens |
| 16 | In-process Swift hot path, capture on demand | Release-to-first-local-action p50 below 15 ms on **real** input, idle CPU below 1%, no capture stream when idle |
| 17 | Name-based destructive check on every click in every mode, plus per-app rules | Injected page text leading to a Delete click, task says nothing about deleting, offline decider: always asks |
| 18 | Developer ID, notarized, stable TCC identity from build 1 | Grants survive 5 updates |
| 19 | Public benchmark on real apps and models: harness, tasks, raw runs, STT included, p50/p95 and success | Anyone reproduces it with one command; report Freefall on the same suite |

## 13. Not verified

- Nothing was executed; all timing and race statements come from reading.
- `SecureFieldMask.swift`, `gate.py`, `chatgpt.py`, `gemini_live.py`, Windows/Linux clients and the onboarding UI were
  sampled, not read in full.
- Issue content was read through a page-summarising fetch, so treat quoted details as summaries.
