# 03 · Source audit: Valen `open-skydive` and Saad Kamal `opensky`

Audit date 2026-12-24. Read-only source review. Nothing in either repo was installed, launched or modified, and no project script was run.

- **V:** = `/home/user/valen-team/open-skydive` @ `6d3e44b`, v0.6.4, Apache-2.0
- **O:** = `/home/user/saadkamal/opensky` @ `20b21ac`, v0.9.12, MIT

Evidence tags: **[code]** read in source. **[eval]** I loaded the pure policy function (`cost.js`, `safety-floor.mjs`) in a scratch script outside the repos and called it. **[web]** from the web. **[infer]** follows from code but needs a Mac to confirm. No macOS machine was available, so no runtime behaviour was observed.

## 0. The short version

1. Both are Electron plus JavaScript that call macOS C and Objective-C APIs through `koffi` FFI. Neither ships a Swift helper, an event tap, or per-process event posting. Neither uses ScreenCaptureKit directly.
2. Both are **screenshot → model → act → settle → screenshot** loops. Neither feeds continuous video into an acting model. Their live modes sample about 1 frame/s.
3. Their real strength is the *guard around the click* (stale-target checks, identity re-checks, takeover, no blind retries). That is the part to learn from.
4. Their real weaknesses are speed per step (fixed sleeps, serial capture), macOS semantic coverage (no Chromium/Electron AX wake-up, few roles), US-keyboard assumptions, English-centred risk checks, and no measured success on real macOS apps.
5. V is the more elaborate state machine with an unwaivable approval floor. O is the better product: lighter setup, bundled Whisper and a bundled VLM, native tool calls, batching, AXPress without moving the mouse, and macOS in CI.

---

# PART A · Valen `open-skydive`

## A1. Processes and the macOS bridge

| Concern | How it works | Where |
| --- | --- | --- |
| Shell | Electron 45.7, one large main process (4,342 lines), sandboxed renderers | V:package.json; V:desktop/main.mjs:154-157 |
| FFI | `koffi` loads CoreGraphics, CoreFoundation, AppKit through `objc_msgSend` | V:desktop/macos.mjs:224-275 |
| Capture | `desktopCapturer.getSources` thumbnail **per frame**, capped at a 3840 px edge, then crop, resize, `toBitmap`, mask own panel, JPEG q78/q90 | V:desktop/capture.mjs:300-315, 382-386, 421-438 |
| Capture binding | Matches the selected display ID, fails closed, never falls back to the primary display | V:desktop/capture.mjs:327-359, 399-400 |
| Accessibility | Separate worker thread. `AXUIElementCopyAttributeValue` one attribute at a time, breadth-first, defaults 150 ms / depth 12 / 600 visited / 120 nodes / 4,000 prompt chars | V:desktop/ax-macos.mjs:19-24, 366-370, 848-967; V:desktop/ax.mjs:708 |
| **Private API** | `_AXUIElementGetWindow` maps an AX window to a CGWindowID. Optional, falls back to rectangle matching | V:desktop/ax-macos.mjs:221-226, 182-202 |
| Private-ish key | `CGSSessionScreenIsLocked` for the lock check | V:desktop/macos.mjs:116-121 |
| Input | `CGEventPost` at tap 1 (session) with a private event source (state −1) | V:desktop/macos.mjs:260, 308-316 |
| Text | `CGEventKeyboardSetUnicodeString`, 10 code points per event, 18 ms apart. WeChat only: clipboard paste with restore | V:desktop/macos.mjs:42, 45-94, 562-601 |
| Click | **Warps the real cursor**, presses, then returns it. The blue pointer is only an overlay | V:desktop/control.mjs:880-985, 621-645 |
| Overlay | Transparent click-through `BrowserWindow` at `pop-up-menu` level | V:desktop/main.mjs:2617-2635 |
| Overlay hygiene | `setContentProtection(true)` **and** hide the window, wait 24 ms, capture, show | V:desktop/main.mjs:2631, 1672-1686; V:desktop/virtual-pointer.mjs:145-152, 223-276 |
| Helper binaries | None native. Shells out to `tesseract`, `/usr/bin/say`, optional `codex` | V:desktop/ocr.mjs:1-2; V:desktop/tts.mjs:234 |

**Takeover detection.** A 16 ms `setInterval` polls cursor position, Esc state, button state, wheel counter and the HID key-down counter (V:desktop/control.mjs:307-317; V:desktop/macos.mjs:432-437, 518-533). Because input is posted from a private source and state is read from HID, the app separates its own events from the person's. Synthetic moves are matched by position within 2 px and 100 ms (V:desktop/virtual-pointer.mjs:76-79). Mouse movement alone does not stop a task by default (V:desktop/virtual-pointer.mjs:118-136).

## A2. Agent loop

- **One model call → one interaction.** A batch is cut to click + optional select-all + type (V:src/session.mjs:421-432). The prompt says the same (V:desktop/vision.mjs:39). A five-field form is at least five round trips.
- **Actions are JSON text, not tool calls.** The envelope is `{"actions":[…]}` (V:desktop/vision.mjs:35). A provider that answers with a function call is rejected as invalid (V:desktop/action-stream.mjs:146, 348).
- **Action set:** move, click, double, right, drag, scroll, type (single line, ≤500 chars), a fixed list of 33 keys, wait, overlay marks, movePanel, done (V:src/actions.mjs:4-38, 404-463).
- **Perception options:** plain screenshot; AX candidates with short IDs (`c1`…); OCR labels; or numbered visual patches made from edge detection (V:desktop/main.mjs:1349-1364). AX and Dual are mutually exclusive (V:desktop/native-route.mjs:112).
- **Verification.** A hash of the new frame must differ after input, otherwise the model gets one explanatory retry (V:src/session.mjs:684-734). `done` is refused if nothing changed (V:src/session.mjs:357-370). Pixel "evidence" thumbnails reject blank or moved targets (V:desktop/capture.mjs:109-183).
- **Planning watcher.** While the model thinks, a local sampler (100 ms with voice, 500 ms otherwise) compares the screen with the frame the model saw and invalidates the plan on change (V:desktop/planning-watch.mjs:8-100; V:desktop/main.mjs:1077).
- **Budgets:** 20 rounds and 60 steps per checkpoint, 60 and 180 hard maximum (V:src/session.mjs:44-47).
- **Retries:** 429 waits 10 s then 20 s inside a 45 s deadline. 502/503/504 are retried only for the *reviewer*, not the planner (V:desktop/action-stream.mjs:492-496, 565-589).

## A3. Speed techniques

- Streaming JSON parser surfaces the first closed action early (V:desktop/action-stream.mjs:21-106). **It speeds up review and overlay only.** The press still waits for the whole response (V:src/session.mjs:2699-2706).
- Incremental planning on partial transcripts, and clause-by-clause execution (V:docs/performance.md "Duplex controls"; V:desktop/voice-flow.mjs).
- Adaptive frame sampler, 100→800 ms back-off, one capture in flight (V:desktop/visual-stream.mjs:3-4, 111-135).
- Speech model preloaded without opening the microphone (V:desktop/main.mjs:1566-1590).
- **Fixed costs per step** [code]: after a click 220 ms, plus 280 ms if the front app changed; after Enter up to 4×120 ms polling; then the session adds 72–160 ms (V:desktop/main.mjs:1470-1501; V:src/session.mjs:3083-3092). Before a click, the re-check starts with 36 ms plus a fresh full capture (V:desktop/main.mjs:1186-1192).
- No prompt-cache controls and no server-side conversation state anywhere in `desktop/` (grep for `cache_control`, `prompt_cache`, `previous_response`: no hits). Each turn resends the full instructions and history.

## A4. Voice and acting at the same time

- `holdVoiceInput` pauses *dispatch* the moment speech starts, without killing the task. The final transcript then decides (V:src/session.mjs:1091-1120, 2733-2776). This is the best idea in the repo.
- Every dispatch carries a voice epoch, so approval given before new speech cannot fire afterwards (V:src/session.mjs:2848-2872, 2937-2945).
- Live barge-in is a local RMS threshold: 0.035 for 80 ms (V:desktop/live/session.mjs:25-26, 388-396).
- **Speaker mode mutes the microphone while the app speaks**, plus a 450 ms tail, so voice barge-in works only in headphone mode (V:desktop/tts.mjs:9, `shouldGateMic` at 446-450).
- Interrupted live goals need an explicit "continue" and a fresh frame (V:desktop/live/interruption.mjs:9-13, 113-128).

## A5. Providers

| Provider | Route | Note |
| --- | --- | --- |
| OpenAI | `/v1/responses`, `store:false`, JSON mode | V:desktop/vision.mjs:176-213 |
| Anthropic | native Messages, text JSON | V:desktop/anthropic.mjs:15-49. **Broken by default, see A8** |
| Gemini, DeepSeek, OpenRouter, any OpenAI-compatible | separate adapters | V:desktop/config.mjs:207-252 |
| Ollama, LM Studio | loopback discovery | V:desktop/local-discovery.mjs:9-22 |
| ChatGPT plan | official Codex CLI `app-server`, read-only sandbox, tools and MCP disabled, config verified at runtime | V:desktop/codex-planner.mjs:228-308, 893-914 |
| Live | OpenAI Realtime, Gemini Live, Qwen Omni | V:desktop/openai-realtime.mjs:14; V:desktop/live/ |
| "Dual" checker | **Hosted Valen 4B**, `https://api.valen-team.workers.dev`, no key, enabled by default when Dual is chosen | V:desktop/valen-decision.mjs:4; V:desktop/config.mjs:80-84, 160-161 |

- **Coordinates:** integers 0–1000 over the image, for every provider (V:src/actions.mjs:3, 572-577). The image pixel size is added to the prompt for OpenAI, Gemini, DeepSeek, Codex and Chat, but not for Anthropic (V:desktop/vision.mjs:87-96, 182; V:desktop/chat-vision.mjs:314; V:desktop/anthropic.mjs:24).
- **Credential isolation** is careful: OpenAI Realtime refuses proxy tokens, custom base URLs, ChatGPT login and other vendors' keys (V:desktop/openai-realtime.mjs:71-100).
- **Terms check:** see section C.

## A6. Speech

- STT: sherpa-onnx streaming Zipformer zh-en (134 MB) by default; optional Whisper Base with Silero VAD, optional Qwen3-ASR (V:desktop/speech-packs.mjs:39, 109-144; V:desktop/speech.mjs:277-329). CPU provider, 2 threads. **No Apple Neural Engine or Metal path.**
- Endpointing 0.4 s fast, 0.55 s normal (V:desktop/speech.mjs:83-85).
- Echo: Chromium `echoCancellation`, `noiseSuppression`, `autoGainControl` (V:ui/media.mjs:6-11) plus a text-similarity echo guard (V:desktop/tts.mjs:453-470).
- TTS: macOS `say` in a child process, ≤140 characters. It rejects voice names containing Siri, neural or cloud (V:desktop/tts.mjs:8, 14, 111-116). Basic quality.
- Offline path is real: local ASR, local commands, `say`, and Ollama or LM Studio for vision.

## A7. Safety

- Three policies: Always, Smart, Turbo. Turbo is never restored from storage (V:src/safety-floor.mjs:4, 22-28).
- **An unwaivable floor** runs under all three: terminals, password controls, secret-looking text, dangerous keys, multi-line text, high-risk words, protected rectangles (V:src/safety-floor.mjs:354-469, 562-578).
- Password fields are detected as `AXSecureTextField` and kept as protected rectangles that clicks and drags may not hit (V:desktop/ax-macos.mjs:62-65, 870-884; V:src/session.mjs:2486-2501). Only when AX is enabled, which is **off by default** (V:src/session.mjs:89-90; V:desktop/native-route.mjs:114).
- `messageReview` binds approval to recipient plus full draft text (V:src/actions.mjs:473-480).
- Prompt injection: a sentence in the prompt (V:desktop/vision.mjs:33, 99) and the floor. No separation between trusted and untrusted text.
- Secrets: Electron `safeStorage`, 0600 file, checksum (V:desktop/setup.mjs:237-254). MCP bridge token compared in constant time (V:desktop/bridge.mjs:41-50).
- No blocked-app list in either project (password managers, banking, Keychain).

## A8. Defects and gaps shown by the code

1. **Anthropic does not work out of the box.** The default is `claude-sonnet-4-5` (V:desktop/anthropic.mjs:6). Anthropic retired that model on 30 Nov 2026 [web: Claude release notes]. The request also always sends `temperature: 0` (V:desktop/anthropic.mjs:23), which newer models such as Haiku 5.5 reject with HTTP 400 [web]. The adapter passes no `optionalParams` (line 50), so the parameter-drop retry at V:desktop/action-stream.mjs:541 never runs.
2. **Wrong shortcuts on non-US keyboards.** Key codes are fixed ANSI positions with no layout lookup (V:desktop/macos.mjs:8-36, 547-560). On French AZERTY, code 0 is the Q key, so "select all" (`primary+a`) becomes **⌘Q and quits the app** [infer]. On Dvorak, the ⌘V in the WeChat paste path is a different key.
3. **Same-app window switches are invisible.** The macOS focus token is a *process ID* (V:desktop/macos.mjs:234-238). For typing, `assertDisplay(null, true)` compares no window identity (V:desktop/control.mjs:689-694). Approve typing into one Chrome or Mail window, let another window of that app come forward, and the text goes there.
4. **Risk words cover English and Chinese only.** [eval] `Löschen`, `Senden`, `Eliminar`, `Enviar`, `Supprimer`, `削除`, `送信`, `삭제` are all "not high risk". In Smart mode with one model, a click on a control labelled `Löschen`, `Enviar`, `Supprimer`, `Don't Save` or `Move to Trash` returns `requiresReview: false`, while `Delete` returns true (V:src/safety-floor.mjs:174-185, 690-711). The UI itself is offered in Spanish.
5. **Live mode reports success it did not check.** When all queued inputs are sent, the outcome is `verified: true` with no screen comparison (V:src/session.mjs:2409-2416), and the model is told so (V:desktop/live/tools.mjs:129-138).
6. **The model cannot open an app.** No `open` action exists, Spotlight's shortcut is not in the key list, and `primary+tab` is mapped to Control-Tab on macOS (V:src/actions.mjs:4-38; V:desktop/macos.mjs:552-554). Cross-app tasks depend on the Dock being visible. An `/app open` command exists for the *user* only (V:desktop/main.mjs:2662-2690).
7. **Chrome, Slack, VS Code expose little AX.** Neither `AXManualAccessibility` nor `AXEnhancedUserInterface` is set anywhere in `desktop/` or `src/`. Chromium and Electron apps often keep the tree off until asked, so AX targeting falls back to pixels there [infer].
8. **AX timeouts discard everything.** On budget expiry the snapshot returns `ok:false` with no partial result (V:desktop/ax-macos.mjs:850-853). One attribute per IPC call makes that likelier on big windows.
9. **Smart mode needs Tesseract.** Without AX, the label evidence for auto-approving a click comes from the `tesseract` command (V:src/session.mjs:2553-2570; V:desktop/main.mjs:1201; V:desktop/doctor.mjs:32). Not installed means every click asks. Apple Vision OCR is not used.
10. **Saved keys lock at every launch.** On macOS the stored connection starts as `locked` and needs a manual unlock (V:desktop/setup.mjs:201-204).
11. Text is split by code point, so joined emoji can be cut between events (V:desktop/macos.mjs:575-584). O notes that Calculator reads only the first character of an event (O:app/input-guard.js:216-222); V always sends up to 10 per event.
12. Many error strings are Chinese literals translated by a lookup in the UI (V:src/actions.mjs:55-68; V:ui/language.mjs). Hard to maintain, and raw Chinese can leak through logs and MCP.

## A9. Tests and claims

- About 1,636 `node:test` cases [code]. CI runs on **Ubuntu and Windows only**; macOS appears only in the release packaging workflow (V:.github/workflows/ci.yml:20, 47; installers.yml:286).
- The macOS driver tests say so themselves: "All event delivery is captured by this fake CoreGraphics/AppKit implementation, including on macOS" (V:tests/macos.test.mjs:1-2).
- "30/30 tasks" is 10 controlled fixtures plus 20 simulated protocols, zero real-device tasks. The docs are honest: "Real desktop success rates remain unmeasured" (V:docs/performance.md).
- Voice-to-click numbers come from Linux X11, synthetic speech, scripted approval, 6 trials per build (V:docs/performance.md "Browser replay"; V:docs/benchmarks/duplex-streaming.json). Useful: 249 ms from last audio packet to second click *when the lookup was already prepared*, but 3,028 ms from first audio to first click.
- Live latency is stated as unmeasured. The README demo is a trimmed recording with seven human approvals, as disclosed.

---

# PART B · Saad Kamal `opensky`

## B1. Processes and the macOS bridge

| Concern | How it works | Where |
| --- | --- | --- |
| Shell | Electron, CommonJS, main (4,296 lines), bar, overlay, setup, separate approval window | O:app/main.js:4045-4060; O:app/controls/review.js |
| Capture | One persistent `getDisplayMedia` stream in the bar window; a frame is drawn to canvas, 1440 px long edge, JPEG q0.78; close-ups q0.92 | O:app/bar.js:557-588; O:app/screen-sample.js:28-37 |
| Accessibility | Worker thread; batched `AXUIElementCopyMultipleAttributeValues`; 160 ms read, 240 ms act; ≤256 nodes, ≤64 controls; system-wide hit test per control for z-order | O:app/controls/worker.js; O:app/controls/mac.js:56-58, 184, 337-411, 445-479 |
| Press | **`AXPress` on buttons**: no cursor movement, works on background windows | O:app/controls/mac.js:413-443; O:app/controls/guard.js:391-425, 939-989 |
| Pointer fallback | Borrows the real cursor for ~45 ms, checks for drags, and returns it *including the hand's own movement* | O:app/pointer.js:26-70 |
| Events | Mouse at HID tap (0), text at session tap (1), so typed text is not mistaken for the person's | O:app/native.js:86-89, 113-124 |
| Focus identity | `AXFocusedWindow` and focused element compared with `CFEqual`; opaque IDs only | O:app/controls/front.js:68-116; O:app/controls/mac.js:145-162, 299-321 |
| Helpers | Bundled `whisper-server`, `llama-server`; Windows C# helper. No macOS native helper, **no private API found** | O:package.json build.mac.extraResources; O:app/whisper.js; O:app/on-device.js |
| Overlay | Electron window with content protection switched on while the pointer shows | O:app/main.js:2219-2230 |

**Takeover on macOS.** Typing stops the task; mouse movement does not. If the person types in one window, the app keeps going only through background `AXPress` in another (O:app/main.js:2061-2073, 2648-2652). Esc is registered globally while working (O:app/main.js:1684-1701).

## B2. Agent loop

- **Native tool call** `desktop({steps:[1..8]})`, every step declares an `effect`: none, pay, delete, run, send, move, agree (O:app/commands.js:279-347; O:app/controls/cost.js:4-7).
- **Batching with a rule:** a click may not follow a step that changed the screen in the same batch, the whole plan is rejected first (O:app/controls/guard.js:616-625). The prompt encourages "click, select all, type, tab, type" in one call (O:app/realtime.js:413-415).
- **One-use screen binding.** Each picture yields one closure. Acting twice on it, or after a newer picture, throws (O:app/controls/guard.js:577-637).
- **Zoom** returns a close-up as the only picture and maps coordinates back with a pixel-edge check (O:app/zoom.js:15-99).
- `click_control` uses random per-frame refs like `c<hex>-3` (O:app/commands.js:366-384). Sharing button names is opt-in (O:app/main.js:3217-3219).
- **After each step:** compares pictures, settles until calm (bounded), and tells the model "No visible change … do not repeat" (O:app/controls/guard.js:14-21, 1292-1445). Three stalled attempts pause (92-98).
- **Lively targets:** tells an animated button or video from a real change (O:app/controls/guard.js:1029-1086; O:app/controls/review.js:91-132).
- **Re-plan instead of fail:** if the screen moved before sending, the model gets a new look, at most twice (O:app/controls/guard.js:1101-1175).
- Only the newest screenshot is kept in history (O:app/chat-completions.js:271).
- 20 rounds per request, then stop (O:app/chat-completions.js:154, 278; O:app/codex.js:429).

## B3. Speed techniques

- **Local command fast path.** Exact commands skip the model and the screenshot (O:app/commands.js:167-240; O:app/shortcuts.js).
- **Speculative transcription.** Whisper starts during the pause, about 120 ms after sound stops, and is discarded if speech resumes. A complete known command ends the turn at 260 ms, anything else at 1.2 s (O:app/speech.js:71-76, 102-107, 238-248, 343-358).
- Whisper and llama run as warm loopback servers; Whisper is warmed with silence (O:app/whisper.js:145-190).
- OpenAI Realtime path captures while the person talks and uploads at most the first and last picture (O:app/realtime.js:224-246, 283-304).
- ChatGPT path omits an unchanged screenshot (O:app/codex.js:474-504).
- **Fixed costs** [code]: 220 ms pointer glide, 45 ms borrow, 55 ms after input, then settling checks at 100 ms intervals (O:app/main.js:2229, 3060; O:app/pointer.js:26-51; O:app/controls/guard.js:1412-1426).

## B4. Voice and acting at the same time

- A sound during work is *held*. No new step starts while a clip is unclear, but a cough does not cancel the task (O:app/speech.js:204-235; O:app/main.js:2491-2498). A real new instruction replaces the task, with a note in history that the earlier one was interrupted (O:app/chat-completions.js:67-69, 318-325).
- "Stop" is handled locally before anything else (O:app/main.js:3194-3198).
- **No spoken replies at all.** There is no TTS in `app/`. Realtime asks for text only (O:app/realtime.js:81); Gemini must return audio, which is discarded (O:app/gemini-wire.js:23, 125, with no playback code in `app/`).

## B5. Providers

- ChatGPT plan through the official Codex `app-server` with `experimentalApi` and one dynamic `desktop` tool (O:app/codex.js:82-108, 170-184, 295-316). The app downloads a pinned, SHA-512-checked Codex release (O:app/connector.js:11-33, 142-152).
- OpenAI Responses with real function calls and encrypted reasoning replay (O:app/openai.js:78-100). Gemini Live, OpenAI Realtime, OpenRouter, Vercel, DeepSeek, TrustedRouter, custom servers (O:app/main.js:3096-3112).
- **No native Anthropic adapter.** Claude only through a router (O:app/ai.js:70-75, 102-107, 128-139).
- Local: bundled Qwen3-VL 2B on llama.cpp with a JSON schema, and a text-only "question or task" pre-step (O:app/on-device.js:9-57; O:app/local-vision.js:49-107).
- Coordinates 0–1000 with a shared last-pixel rule (O:app/pointer.js:95-104).
- Provider errors never show raw text, because it can hold the key (O:app/chat-completions.js:31-65). API keys are removed from child-process environments (O:app/providers.js, `takeProviderEnvironment`).

## B6. Speech

- STT: whisper.cpp `ggml-base-q5_1` bundled (O:app/whisper.js:10-12). VAD is an **energy threshold** with an adaptive noise floor, no neural VAD (O:app/speech.js:20-60). Capture uses Chromium echo cancellation and noise suppression (O:app/bar.js:368-369).
- TTS: none.
- Offline: voice, vision and commands can all run locally on Mac and Windows after a 1.9 GB download.

## B7. Safety

- Modes: ask when it matters (default), ask always, **never** (O:app/providers.js:6-9).
- Asking uses the control's own name, the app in front and the key, plus the model's declared effect (O:app/controls/cost.js:199-217). Word lists cover about ten languages (O:app/controls/cost.js:11-119).
- Money, deletion, commands and unnamed clicks need a hand, not a spoken "Allow" (O:app/controls/cost.js:219-226). Spoken approval must be the whole sentence (O:app/controls/answer.js:15-21).
- "Send" shows the exact words that were typed, bound to the same window (O:app/controls/guard.js:264-301).
- Approval lives in its own window that the bar cannot answer (O:SECURITY.md; O:app/controls/review-preload.js).
- "Only this window" sharing mode, which verifies the window before and after capture (O:app/window-only.js; O:app/main.js:427-435, 2137-2141).

## B8. Defects and gaps shown by the code

1. **The model can switch off the question about an unnamed click.** The comment says a declared effect "only ever adds a question. It can't remove one" (O:app/controls/cost.js:1-3). The code asks about an unknown control only if `effect !== "none"` (line 208), and the same for Enter (line 155). [eval] An unlabelled click or Enter in Chrome with `effect:"none"` returns `null`, so no question. A page that persuades the model can use this directly.
2. **Text fields, pop-up menus and combo boxes are never named.** Only nine button-like roles are mapped (O:app/controls/mac.js:6-15). Everything else is an unnamed click, which feeds defect 1.
3. **No password-field or secret guard on typing.** The keyboard focus check records only an ID and box (O:app/controls/mac.js:299-321) and `cost()` ignores the text. [eval] Typing any one-line text returns `null`, including `rm -rf ~` in Terminal; the later Enter is what asks.
4. **"Never ask" has no floor.** `asks()` returns false even for pay and delete (O:app/controls/guard.js:220-229). Only workflows and numbered picks still ask.
5. **The harmless-name exception runs first.** [eval] `Shared drive: Delete forever` and `Orders – cancel and delete` return `null` (O:app/controls/cost.js:128-135). Swedish, Danish, Finnish, Turkish, Indonesian and Vietnamese delete or send words are also missed.
6. **A single keystroke can be missed.** Typing is "last key-down under 32 ms ago" (O:app/native.js:91) but is polled every 45 ms (O:app/main.js:2041, 2099). The exact stroke counter is used only when voice is on (2036-2039, 2060). So about 3 in 10 lone keystrokes during a typed request are not seen by the poll [infer]. Some pre-send checks compare counters again, which narrows the gap but does not close it.
7. **US key positions**, as in V (O:app/native.js:43-49, 416-456). `primary+a` is ⌘Q on AZERTY [infer]. The docs admit a US assumption for `+` only (O:app/commands.js:119-121).
8. **Transient errors end the session.** Any non-200, including 429 and 5xx, throws, and `fail()` closes the client and clears its history (O:app/chat-completions.js:192-204, 326-337).
9. **No lock-screen handling** found in `app/` (no lock events, no `CGSSessionScreenIsLocked`). V has it.
10. **No Chromium/Electron AX wake-up**, as in V. A name over 96 UTF-16 units is dropped, not shortened (O:app/controls/mac.js:90-96).
11. **The blue pointer may appear in its own evidence.** On macOS the app relies on `setContentProtection` alone; the fade-out fallback is Windows-only (O:app/pointer.js:73-93; O:app/main.js:4147-4152). Reports from Apple's forum say macOS 15.4+ ScreenCaptureKit captures such windows anyway [web]. If so, the pointer sits exactly where the pre-click comparison looks. Verify on macOS 15 and 26.
12. `⌃Space` is the default shortcut in both apps and is also macOS's own input-source switch, so it collides for bilingual users (O:README "Quick start"; V:desktop/window-policy.mjs:57-60).

## B9. Tests and claims

- About 1,436 test cases [code]. CI matrix is **Ubuntu, macOS and Windows**, including an Electron smoke run and a packaged launch check on macOS (O:.github/workflows/ci.yml:23, 61-66, 156).
- macOS AX tests are still fakes; real macOS checks cover wheel events and startup (O:test/mac-controls.test.js; O:test/mac-scroll.test.js:8).
- **README numbers match the raw logs.** I recomputed: scroll median 266.15 ms and 267.15 ms (n=10 each, all correct), Gemini 4 Live 830 ms connect and 1,311 ms to action (n=4), Qwen3-VL 2B 1,142 ms median.
- **What they do not show:** the scroll test is synthetic speech into an *offscreen Electron window*, not OS input. The vision test is **seven targets on Opensky's own screenshots**. The Gemini test stops when an action is *proposed*.
- The most useful benchmark is 23 tasks in 14 stand-in apps with a real model: 19/23 → 23/23, median 28.2 s → 11.9 s, after fixing picture delivery and allowing batches (O:docs/desktop-benchmarks.md). **Batching and correct image return halved task time**, more than any model change.

---

# C. Subscription and unofficial-endpoint check

- **No unofficial endpoint, cookie or token scraping found in either repo.** Both use OpenAI's own Codex binary and its `app-server`.
- OpenAI now documents plan sharing for apps ("Sign in with ChatGPT", token sharing, codex-app-server) [web]. Its terms require: the app's own name at sign-in, tokens through the supported flow, local token storage, use for the authenticated user only, use only inside the connected app, and no general-purpose API for other tools.
- **Grey areas to avoid:** (a) both repos predate or skip that flow and reuse the shared `~/.codex` login; V warns that signing in changes the account for other tools (V:ui/launch.mjs `confirmCodexLogin`). (b) Exposing a plan-backed agent to other clients through MCP could look like "general-purpose API access". (c) O depends on `experimentalApi`, which can change.
- **V offers third-party GitHub proxies** (`gh-proxy.org`, `ghproxy.net` …) for downloading Codex (V:desktop/codex-bootstrap.mjs:32-38). Downloads are SHA-256 pinned, but it is a poor trust signal. Do not copy.
- Other clones advertise Claude Pro/Max through Claude Code. One of them states this is not allowed. Treat Anthropic as API-key only unless their terms say otherwise. **Not verified here.**

---

# D. Other open alternatives (web pages only, self-reported, not run)

Star counts are what each page showed and move daily. Several conflict between sources.

| Project | Stack, licence | Distinctive idea | Maturity signal |
| --- | --- | --- | --- |
| [Abhishek764/opensky](https://github.com/Abhishek764/opensky) | Python engine + Electron, MIT | Numbered controls through Windows UIA; Parakeet v3 STT, Pocket TTS | 131★, 74 commits; macOS build from source, no macOS AX; 4–5 s per step on ChatGPT plan |
| [Anil-matcha/open-skydive](https://github.com/Anil-matcha/open-skydive) | Python brain, **SwiftUI Mac app**, Rust clients, MIT | One command per line streamed through a safety gate; change-gated frames; dry-run, background, drive, guide modes | 4.8k★ but 47 commits; not notarised |
| [Steelman-Labs/open-skydive](https://github.com/Steelman-Labs/open-skydive) | Python + MLX, Apache-2.0 | Planner LLM over **Dexter-1 0.8B**, a small model that outputs mouse actions from video; starts before you finish speaking | 210★; adds 700 ms+ locally and "some gestures fail" |
| [nafisfaysal/OpenSkydive](https://github.com/nafisfaysal/OpenSkydive) | **Swift**, ScreenCaptureKit, Apple Vision OCR, MIT | Unique on-screen label → click without a model, 65–88 ms on its own sample | 191★, 23 commits, experimental |
| [lymvista/DeskDive](https://github.com/lymvista/DeskDive) | **Rust**, MIT or Apache-2.0 | 10–17 MB binary; confirmation needs a *physical* click that MCP clients cannot fake; claims 5.6–10.6 ms takeover on M4 | 121 commits, v0.4.2; star counts disagree widely |
| [elreco/opendive](https://github.com/elreco/opendive) | Electron, MIT, builds on `saadkamal/opensky` | Swaps the input layer for **Cua Driver**, adds background control and MCP | 146★, 318 commits; Mac build ad-hoc signed |
| [trycua/cua](https://github.com/trycua/cua) | Driver MIT (Spaces and Driver Bench are FSL) | **Background input without moving the cursor or taking focus**, through private SkyLight `SLEventPostToPid` [web, their own account]; keeps Chromium AX trees alive | 36.9k★; most credible native layer, but private-API risk each macOS release |
| [openclaw/Peekaboo](https://github.com/openclaw/Peekaboo) | **Swift 6.2**, MIT, macOS 15+ | Element IDs from a snapshot; menu, Dock, Spaces commands; background semantic input | 5.7k★, ~4,050 commits; best reference for macOS breadth |
| [farzaa/clicky](https://github.com/farzaa/clicky) | Swift, MIT | Tutor beside the cursor; inline `[POINT:x,y:label:screenN]` tags while speaking | 8.2k★, 21 commits; new work is private |
| [mediar-ai/fazm](https://github.com/mediar-ai/fazm) | Swift + TypeScript bridge, MIT | Voice-first agent on Claude | 361★, 5,177 commits; needs a hosted backend |
| [simular-ai/Agent-S](https://github.com/simular-ai/Agent-S) | Python, Apache-2.0 | Research agent; 72.6% OSWorld (S3), 21.3% OSWorld V2 (S4) | 13.3k★, active; accuracy first, not low latency |
| [bytedance/UI-TARS-desktop](https://github.com/bytedance/UI-TARS-desktop) | TypeScript/Electron, Apache-2.0 | GUI-specialised vision model | 39.6k★, **archived** |
| [browser-use/macOS-use](https://github.com/browser-use/macOS-use) | Python, MIT | Early AX-driven Mac agent | 2.0k★, **archived** |

Also seen: `walidboulanouar/freefall` (audited separately), `BOT-HARI-01/opendive`, `zicojiao/opendive` (macOS, Gemini Live), `scuba` (cua-driver). A [third-party comparison](https://tokenstrom.com/posts/skydive-for-free-the-open-source-clones-compared-and-where-local-hits/) notes that local setups reach 1–2 s per step and none matches Skydive's continuous video loop.

---

# E. Comparison

| | V: Valen open-skydive | O: saadkamal opensky |
| --- | --- | --- |
| Licence | Apache-2.0 | MIT |
| macOS bridge | koffi FFI, one private AX symbol | koffi FFI, public APIs only |
| Capture | New `desktopCapturer` shot per frame, ≤3840 px | Persistent stream, 1440 px + zoom |
| Click | Always borrows the cursor | `AXPress` first, borrow second |
| Background work | No | Yes, native buttons only |
| Focus identity | Process ID | AX window and field |
| Output format | JSON text | Native tool call |
| Steps per model call | 1 interaction | Up to 8 |
| Open an app | User command only | Yes, fixed list of ~19 names |
| Verify after action | Frame hash + pixel evidence | Region compare, settle, stall limit |
| Voice while acting | Dispatch hold, epochs | Held clips, step gate |
| STT | Streaming Zipformer; Whisper, Qwen3 options | Whisper base, speculative |
| TTS | macOS `say` | None |
| Voice barge-in on speakers | No, mic is gated | Not applicable, no speech output |
| Bundled offline vision | No, bring Ollama | Yes, Qwen3-VL 2B |
| Anthropic | Native, broken default | Through routers only |
| Approval floor | Unwaivable | None in "never" |
| Risk words | English, Chinese | ~10 languages |
| Non-US keyboards | Wrong shortcuts | Wrong shortcuts |
| Lock screen | Handled | Not found |
| macOS in CI | No | Yes |
| Real-app success rate | Not measured | Not measured on real apps |

## Adopt

1. One-use screen binding: a proposal is valid only for the exact picture that produced it (O:app/controls/guard.js:577-637).
2. AX press first, cursor second; identity re-checked after approval (O:app/controls/mac.js:413-443; V:desktop/ax-macos.mjs:1036-1202).
3. Hold dispatch on speech onset and let the transcript decide (V:src/session.mjs:1091-1120; O:app/speech.js:204-235).
4. Private event source for output, HID state for input, so takeover never confuses the two (V:desktop/macos.mjs:247-248, 431-437).
5. Batches with "no click after a change in the same batch" (O:app/controls/guard.js:616-625).
6. Local fast path plus speculative transcription in the pause (O:app/speech.js:343-358).
7. Never resend an input whose result is unknown (O:app/controls/guard.js:983-987; V:src/session.mjs:1141-1147).
8. A floor no mode can waive, and approval bound to recipient plus full text (V:src/safety-floor.mjs:562-578; V:src/actions.mjs:473-480).
9. Return the cursor to where the hand would have moved it (O:app/pointer.js:52-69).
10. Benchmarks that label evidence as real, fixture or simulated (V:tools/benchmark-suite.mjs:31-42).
11. On-demand zoom with exact mapping back (O:app/zoom.js).

## Avoid

1. FFI from Electron as the native layer. Use a signed Swift helper with ScreenCaptureKit, a `CGEventTap` and AX observers.
2. Polling for takeover. Use a listen-only event tap, which cannot miss a tap between ticks.
3. Fixed sleeps after each action. Wait on AX notifications and frame changes.
4. Hard-coded ANSI key codes. Resolve through the active layout (`UCKeyTranslate`), or prefer AX menu actions.
5. Letting the model's own label remove a question. It may only add one.
6. Risk decisions from keyword lists alone, or in two languages.
7. Reporting `verified: true` without a check.
8. Hard-coded model IDs with no availability check, and unconditional sampling parameters.
9. Sending screenshots to a first-party hosted checker by default.
10. `setContentProtection` as the only way to keep the overlay out of captures. Exclude own windows in the `SCContentFilter`.
11. 4,000-line main files, and Chinese strings as error identifiers.

## Beat them here

1. **Time per step.** Target under 150 ms local overhead between model output and the next usable frame. Both spend several hundred.
2. **Execute from the stream.** Dispatch the first safe action as soon as its arguments close. V waits for the full response, O waits for `response.done` when a screen binding is used (O:app/realtime.js:310-326).
3. **Chrome, Slack, VS Code.** Turn on `AXManualAccessibility`, read text fields, pop-ups, combo boxes, menus and rows, and keep partial trees on timeout.
4. **Work in the background** beyond simple buttons: AX value setting, menu actions, optional per-process events.
5. **Spoken replies with barge-in on speakers**, using the system voice-processing unit for echo cancellation. Neither project has this.
6. **Every keyboard layout and at least the top ten languages** for shortcuts and risk checks.
7. **Password and secret fields blocked by role**, a default blocked-app list, and on-screen text marked as untrusted.
8. **First-class Anthropic, OpenAI and local paths** with native tools, prompt caching and each model's native coordinate system.
9. **Any app opened by name or bundle ID**, not a fixed list.
10. **A published real-Mac benchmark**: real apps, macOS runners, success rate, wrong clicks, missed stops, p50 and p95. Nobody here has one.

## Open items to verify on a Mac

- AZERTY ⌘A → ⌘Q in both apps.
- Overlay visibility in ScreenCaptureKit captures on macOS 15 and 26.
- AX tree size and latency for Chrome, Slack and VS Code, before and after `AXManualAccessibility`.
- O's missed-keystroke rate, and V's capture cost at full resolution.

## Web sources

- OpenAI: [codex app-server token sharing](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server), [Sign in with ChatGPT terms](https://openai.com/policies/sign-in-with-chatgpt-terms/)
- Anthropic: [Claude Platform release notes](https://platform.claude.com/docs/en/release-notes/overview)
- Apple forum: [content protection and ScreenCaptureKit](https://developer.apple.com/forums/thread/792152)
- Cua: [inside macOS window internals](https://cua.ai/blog/inside-macos-window-internals)
- Dexter-1: [model summary](https://ai-tldr.dev/models/dexter-1-0-8b/)
- Project pages linked in section D
