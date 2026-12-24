# macOS platform engineering for a fast, reliable computer-use agent

Researched 2026-12-24. Current OS: **macOS 27.3.1 (26C91)**, 21 Dec 2026; 27.3 (26C62) shipped 14 Dec, the day Skydive launched; 27.4 beta is out ([Apple releases](https://developer.apple.com/news/releases/)). macOS 26 Tahoe gets security updates (26.7.4, per a search summary of 27.3 coverage).

**Evidence tags.** `[Apple]` Apple docs/support/release notes. `[Source]` read in real source code or its comments. `[Measured]` number with source; hardware given when stated. `[Report]` one developer's report, not reproduced by us. `[Ours]` run in this session on Linux. Nothing here was run on a Mac by us: every macOS number needs re-measuring on our hardware.
Apple Developer Forums threads returned HTTP 429 or a bot check, so forum content comes only from search summaries and is marked so.
Source-code links to `trycua/cua`, `openclaw/Peekaboo` and `walidboulanouar/freefall` were read at HEAD on 2026-12-24.

## 0. Read this first: macOS 27.3 changed the permission this product depends on

### Takeaway
"Accessibility" no longer covers agents on current macOS. It is now **System & App Protection Override (SAPO)**, and the user can grant it per target app. In that partial state `AXIsProcessTrusted()` returns true while global clicks are silently dropped. Treat permission scope as a runtime state, not a yes/no setting.

### Cited Findings
- macOS 27.0-27.2 renamed Accessibility to "Device Control and Data Access"; 27.3 splits that into (1) **System & App Protection Override** and (2) **Accessibility**, the latter for assistive tech. Users pick the app from a list, can limit it to chosen apps, and can choose "ask every time". An indicator shows when an app controls another. Old grants stay valid; new installs see the new flow — [Apple 27.3 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes), [Apple news](https://developer.apple.com/news/?id=oqng0zjk) `[Apple]`
- Dialog choices: **Choose Apps** (each "Ask First" or "At Any Time") or **Bypass System Protections** (confirm each listed power, then password) — [Apple support 149699](https://support.apple.com/en-us/149699) `[Apple]`
- Disk-backup and assistive-technology apps can request entitlements for the old flow; "known apps" are exempt; more details "soon" — [Apple news](https://developer.apple.com/news/?id=oqng0zjk) `[Apple]`. No source shows a computer-use agent qualifying.
- `AXIsProcessTrusted()` returns true if **any** app is granted. The full-access probe is `AXIsProcessTrustedWithOptions` with `kAXTrustedCheckOptionTargetBundleIdentifier` set to `kAXTrustedCheckTargetAllApplications` (`"*"`), both resolved with `dlsym` so older SDKs/OSes still work — [try-omarchy PR 526](https://github.com/omacom/try-omarchy/pull/526) `[Report]`, consistent with [yabai fork issue 19](https://github.com/Christian-SC26/yabai/issues/19), checked on final build 26C62
- An **active** event tap returns NULL under per-app access; it needs the full grant — [yabai fork issue 19](https://github.com/Christian-SC26/yabai/issues/19) `[Report]`
- Behaviour under a **partial** grant, tested on 27.3 beta 2 (26C5047e), not the final build — [cindy PR 12506](https://github.com/makecindy/cindy/pull/12506) `[Report]`:

| Action | Result with "Choose Apps" |
|---|---|
| AX read/action on a chosen app | works |
| AX on an unchosen app | fails at once with -25211 (plus a system prompt if "Ask First") |
| System-wide `AXFocusedApplication` | fails -25204; query the target's `AXFrontmost` instead |
| Keys and text by `postToPid` to a chosen app | delivered |
| Wheel by `postToPid` | dropped |
| Click by `postToPid` | reaches the app but does not act on controls |
| Any HID-level `CGEventPost` | dropped, even for the chosen frontmost app |
| `CGPreflightPostEventAccess()` | false |

- **System-wide slowdown:** with a *limited* SAPO grant, merely installing a passive (`.listenOnly`) tap can make window dragging "extremely sluggish": WindowServer's main thread blocks on `tccd` for per-app checks. Removing the tap fixes it. Apple feedback FB26064832, with sample project and spindumps — [siracusa/EventTapSlowness](https://github.com/siracusa/EventTapSlowness/) `[Report, strong evidence]`
- The menu-bar Live Activity can be turned off per app (admin auth needed), but a plain menu item remains and cannot be removed; recently used apps stay listed — [Daring Fireball](https://daringfireball.net/2026/12/macos_27-3_live_activity_protection_override)
- 27.3 fixed two related bugs: SAPO apps having trouble with Safari/WebKit, and CoreGraphics-posting apps not showing the activity correctly — [27.3 notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes) `[Apple]`
- `AXIsProcessTrustedWithOptions(prompt: true)` was reported as showing nothing and not adding the app to the list on 27.3 beta 2 — [forum 860570](https://developer.apple.com/forums/thread/860570) (search summary only)
- Deep link `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility` still opens the SAPO pane — [try-omarchy PR 526](https://github.com/omacom/try-omarchy/pull/526) `[Report]`. The Full Disk Access link (`Privacy_AllFiles`) is dead in 27.3 — [27.3 notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes) `[Apple]`
- macOS 27 privacy lists refuse a dragged-in app; only "+" adds one — [cua `permissions/guide.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/permissions/guide.rs) `[Source]`. [Issue 254](https://github.com/iFurySt/open-codex-computer-use/issues/254) instead drags the app into the **file picker** that "+" opens; that is compatible.
- Relaunch after granting: **sources conflict.** VoiceInk tested on 27.3 and found grants take effect live, removing its restart prompt ([PR 1096](https://github.com/Beingpax/VoiceInk/pull/1096)). VoiceIQ says the *preflight* value only updates after relaunch, but did not test on a device ([PR 75](https://github.com/Srini-B/voiceiq-dictation/pull/75)). Both fit if the AX probe is live and `CGPreflightPostEventAccess` is cached at launch.
- Reset needs both services on 27.3: `tccutil reset Accessibility <id>` and `tccutil reset AccessibilityPerTarget <id>` — [try-omarchy PR 526](https://github.com/omacom/try-omarchy/pull/526) `[Report]`

### Inferences (design rules)
- Model `ControlScope = .none | .scoped | .full | .unknown`. Gate each action on scope plus target app. Never infer "clicks work" from `AXIsProcessTrusted()`.
- Drive mode (real cursor) needs **full**. Offer a real **scoped mode** as a privacy feature: AX actions plus `postToPid` text, no HID clicks, no continuous event tap.
- In scoped mode do not install a tap. Candidate takeover signals: Carbon hotkeys and polling `CGEventSource` counters. Untested here.
- Name the pane by OS version: ≤26 "Accessibility"; 27.0-27.2 "Device Control and Data Access"; ≥27.3 "System & App Protection Override".

### Gaps
- Apple documentation for the new target key, or for `CGEventPostToPid` under per-app grants: not found.
- The partial-grant matrix on final 27.3/27.3.1: not found. **Must be our first Mac test.**
- Whether "At Any Time" first requires a temporary 24-hour grant: one tester says so ([recall.ai](https://recall.ai/blog/ax-app-access)); no Apple confirmation.

## 1. App stack

### Takeaway
**Native Swift, AppKit shell with SwiftUI views, one signed process, plus a platform-independent Swift core package tested on Linux.** This is also what Skydive itself is. Building on the MIT cua-driver is the fallback for background mode, not the base.

### Cited Findings
- Skydive is a separate native Swift arm64 app (`com.openai.sky.dive`, 18.3 MB binary) embedded in ChatGPT.app, not part of the Electron app. It uses `SCStream` and `SCScreenshotManager`, VideoToolbox H.264 High with `RealTime=true`, LiveKit WebRTC, and CGEvent **and** `IOHIDPostEvent` injection. It releases all held keys/buttons on interruption. Static analysis only; timing was not observed — [skydive-teardown](https://github.com/divyanshsinghtomar-ds/skydive-teardown/blob/main/SKYDIVE-TEARDOWN.md) `[Report]`
- Bundle size: Tauri 57 MB vs Electron 323 MB in one macOS comparison ([Better Stack](https://betterstack.com/community/guides/scaling-nodejs/tauri-vs-electron-vs-deno-vs-electrobun/)); another reports 8.6 vs 244 MiB. Idle RAM figures vary widely between blogs (Tauri 30-80 MB, Electron 150-300 MB); directional only.
- TCC identity: macOS attributes grants to the *responsible app*, not an executable path. A helper spawned by a terminal or IDE inherits that host's identity; a helper that disclaims responsibility triggers a second prompt and second Settings entry — [cua README](https://raw.githubusercontent.com/trycua/cua/main/libs/cua-driver/README.md), [EMBEDDING.md](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/Skills/cua-driver/EMBEDDING.md) `[Source]`
- Existing clones: Opensky and Open Skydive are Electron/JS (each has one Swift file); Freefall is a Swift client (196 Swift files) plus a Python "brain". Counted in the local clones `[Ours]`.
- Linux: Swift 6.4.4 (14 Dec 2026) is the current release ([swift.org API](https://www.swift.org/api/v1/install/releases.json)) and has an Ubuntu 24.04 toolchain.
- **We tested it** `[Ours]` (Swift 6.4.4, Ubuntu 24.04 x86-64, 4 vCPU): built Freefall's `FreefallCore` (37 files) outside its Apple package.
  - 33 files compiled after small import edits: `CryptoKit` → `swift-crypto`, `CoreGraphics` → `Foundation` (CGRect/CGPoint exist there), and adding `FoundationNetworking` for `URLRequest`.
  - 3 files really are Darwin-bound: `Security`, `posix_spawn` types, `kCGWindow*` constants. A 4th (`Safety.swift`) was dropped as collateral by our script.
  - A filtered run of 104 tests finished in 0.018 s: 102 passed, 2 failed because they read a repo file we had not copied. The unfiltered run crashed after a missing resource file.
  - Conclusion: feasible and very fast, but purity has to be enforced by CI, because "Foundation-only" code drifts.

| Criterion | Native Swift | Tauri 2 | Electron | Python core + UI |
|---|---|---|---|---|
| SCK / AX / CGEvent access | direct, zero-copy IOSurface | Rust FFI (good crates) | native addon or helper process | PyObjC, or helper process |
| Processes to sign / TCC identity | one | one, plus WebView | several | app + interpreter; easy to get wrong |
| Overlay control (NSPanel, levels) | full | needs native code | limited; needs native code | needs native code |
| Bundle | smallest | small | largest | bundled interpreter |
| Contributors | smaller, Apple-focused | Rust + web | largest | large (ML) |
| Linux testing of logic | yes, proven above | yes | yes | yes |
| Path to Windows/Linux | core only | good | best | core only |

(Cells without a citation are engineering judgement.)

### Inferences
- **Decision:** `OpenDiveCore` (pure Swift: protocol, command parser, coordinate maths, planner loop, safety policy, takeover state machine, provider clients) builds on macOS and Linux with `swift test` on every PR. `OpenDiveMac` implements protocols such as `ScreenSource`, `InputSink`, `AXTree`, `PermissionProbe`. Linux tests use recorded fixtures.
- Rule: no `import CoreGraphics/Security/CryptoKit/AppKit/os` in Core; a CI grep plus the Linux build enforces it.
- Keep STT and local LLM engines behind XPC or a child process so a model crash cannot kill the input layer. Keep **capture, AX and input in the main app** so there is one TCC identity.
- Reuse versus build: cua-driver's macOS crate is about 109k lines of Rust with a C ABI and Swift-embeddable daemon. Port the specific techniques below; put it behind `InputSink` as an optional background backend.
- Minimum OS: **macOS 15, arm64-only first.** The MCP Swift SDK 1.0 needs macOS 15 ([README](https://github.com/modelcontextprotocol/swift-sdk)); macOS 27 is Apple-silicon-only ([MacRumors](https://www.macrumors.com/2026/06/09/macos-golden-gate-marks-end-of-era/)). Secondary sources say Skydive needs macOS 26.

### Gaps
- Head-to-head input latency of the four stacks: not found.

## 2. Screen capture

### Takeaway
Use **one persistent `SCStream` per active display** for the agent loop, and `SCScreenshotManager` only for one-off window shots. A stream gives frames at refresh rate (~17 ms at 60 Hz); one-shots cost roughly 60-130 ms.

### Cited Findings
**Latency** `[Measured]`

| Operation | p50 / p95 | Setup | Source |
|---|---|---|---|
| Stream next frame, 60 fps | 17.4 / 18.2 ms | "M-series", 1080p, macOS 26.3 | [sckit-go](https://pkg.go.dev/github.com/LocalKinAI/sckit-go) |
| Stream cold open | 81 / 85 ms (first frame within ~150 ms) | same | same |
| One-shot window | 89 / 108 ms | same | same |
| One-shot display, incl. enumeration | 132 / 225 ms | same | same |
| One-shot window, shareable content cached 2 s | 59.9 ms median (117 before) | macOS 26, hardware not stated | [mac-control-mcp PR 18](https://github.com/AdelElo13/mac-control-mcp/pull/18) |
| Screen, 1280 px JPEG | 38 ms median | same | same |
| `SCShareableContent`, unfiltered, 12,391 leaked windows | **8,407 ms** → 19-20 ms on-screen only | M3 Ultra, macOS 26.6.2 | [macrdp PR 426](https://github.com/clintcan/macrdp/pull/426) |

- **Stream rules** `[Apple]`: `queueDepth` 3-8 (default 3); more surfaces mean more throughput but possibly more latency; holding surfaces starves the stream. Frames carry `status`, `dirtyRects`, `contentRect`, `contentScale`, `scaleFactor`, `displayTime` — [WWDC22 10155](https://developer.apple.com/videos/play/wwdc2022/10155/), [SCStreamFrameInfo](https://developer.apple.com/documentation/screencapturekit/scstreamframeinfo)
- `minimumFrameInterval` defaults to 0, documented as the maximum supported rate; set it explicitly — [Apple](https://developer.apple.com/documentation/screencapturekit/scstreamconfiguration/minimumframeinterval) `[Apple]`
- cua uses a tiny 256-px-wide stream only as a **"has the UI settled?" detector** from dirty rects, stopping it after 30 s idle — [cua `damage_watch.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/damage_watch.rs) `[Source]`
- **Overlay exclusion:** `NSWindow.SharingType.none` is documented as "a legacy constant that macOS no longer uses" and must not be used to hide content — [Apple](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none) `[Apple]`. Forum reports say SCK still captures such windows on 15.4+ ([792152](https://developer.apple.com/forums/thread/792152), search summary). Freefall still sets it, but also excludes its own app through `SCContentFilter` (`Capture.swift`) `[Source]`.
- **Consent prompt:** besides the Screen Recording toggle, macOS 15+ shows "<App> is requesting to bypass the system private window picker…" on first direct capture. Measured on 26.5.2: `SCScreenshotManager`, `CGWindowListCreateImage`, SkyLight capture and `screencapture` **all** raise it; listing `SCShareableContent` does not. It steals key focus. `replayd` records it in `ScreenCaptureApprovals.plist` — [cua `capture_consent.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/capture_consent.rs) `[Source]`
- **Monthly repeat:** the cadence was set to monthly in macOS 15 ([MacRumors](https://www.macrumors.com/2024/08/15/macos-sequoia-screen-recording-app-permissions/)). cua found on 26.5.2 that later captures, "also after the entry's hint date", raise nothing. No source confirms the 27.x cadence.
- **Entitlement:** `com.apple.developer.persistent-content-capture` is for VNC apps, by request — [Apple](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.persistent-content-capture) `[Apple]`. Do not plan on it.
- **HDR:** `captureDynamicRange` with SDR / HDR local / HDR canonical (macOS 15) — [Apple updates](https://developer.apple.com/documentation/updates/screencapturekit) `[Apple]`. macOS 26-era `SCScreenshotConfiguration` adds SDR/HDR output, `ignoreShadows` and `includeChildWindows` — [Apple](https://developer.apple.com/documentation/screencapturekit/scscreenshotconfiguration)
- **Minimised window:** its single-window stream pauses until restored. A single-window filter excludes child and popup windows; a display filter with included apps keeps them — [WWDC22 10155](https://developer.apple.com/videos/play/wwdc2022/10155/) `[Apple]`
- **Multi-display:** Skydive reportedly sends one large active view plus low-res thumbnails of every display, and lets the model click a thumbnail to switch — [teardown §3.3](https://github.com/divyanshsinghtomar-ds/skydive-teardown/blob/main/SKYDIVE-TEARDOWN.md)
- **Concurrency hazard:** Peekaboo saw a second Peekaboo process's SCK request hang after its daemon had used SCK; it now allows one owner process and bounds every call with a timeout — [engine.md](https://github.com/openclaw/Peekaboo/blob/main/docs/engine.md) `[Source]`
- One remote-desktop app's session raised `CGEventPost` for the whole Mac from ~0.01 ms to a 21.9 ms median (M2 Max, macOS 14.5). Capture is the author's unproven suspect — [rustdesk 16955](https://github.com/rustdesk/rustdesk/issues/16955) `[Measured]`

### Inferences
- Config: active display only, longest edge capped to model input size, SDR sRGB, `minimumFrameInterval` 1/30 (1/60 if streaming video), `queueDepth` 3, release surfaces immediately, encode off-main. Let SCK scale on the GPU rather than downscaling afterwards.
- Fetch shareable content once with `onScreenWindowsOnly: true`; refresh on display-change notifications.
- Exclude the overlay with `SCContentFilter(display:excludingApplications:[self])`. Do not rely on `sharingType`.
- Keep image pixels ↔ points in Core: `point = display.origin + px / imageScale`. Never expose backing scale to the model.
- Trigger the consent during onboarding with one deliberate capture, never mid-task.
- Detect all-black or wallpaper-only frames and tell the user; do not let the model guess.

### Gaps
- `SCStream` vs one-shot on macOS 27: no benchmark found. DRM video under SCK: only a [2022 Mozilla report](https://bugzilla.mozilla.org/show_bug.cgi?id=1781122) of Netflix blacking out in the system screenshot tool. ScreenCaptureKit API changes for macOS in the 27 SDK: not found (it did extend to iOS 27).

## 3. Accessibility (AX)

### Takeaway
AX is the fastest and most accurate path when the tree is good, and it lies in known places. Batch attributes per node, cap nodes and time, run off-main, and verify results. Budget ~25-35 ms for a 350-420-node window.

### Cited Findings
- Every read is a Mach round trip answered on the **target app's main thread** — [cua `ax/batch.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/ax/batch.rs) `[Source]`. No bulk subtree fetch; `AXUIElementCopyMultipleAttributeValues` batches one node ([xa11y quirks](https://xa11y.dev/explanation/accessibility-quirks/)).

| Case `[Measured]` | Before | After | Setup |
|---|---|---|---|
| Chrome, 422 nodes | 3,774 calls, ~65 ms | 422 calls, ~26 ms | macOS 26, hw not stated ([PR 18](https://github.com/AdelElo13/mac-control-mcp/pull/18)) |
| Messages, ~364 elements, full walk | 55.2 ms | 25.4 ms | M3 Max, macOS 27.2.1 ([BetterSwiftAX PR 6](https://github.com/beeper/BetterSwiftAX/pull/6)) |
| 5 attributes × 50 elements | 9.1 ms | 3.8 ms | same |
| `AXUIElementCopyHierarchy` (private), ~400 elements | – | 190 ms, vs 92 ms lazy walk | same; so not worth it |

- **Timeouts:** the default is 6 s ([BetterSwiftAX](https://github.com/beeper/BetterSwiftAX/pull/6)). cua uses 0.2-0.25 s. On -25204 (`cannotComplete`) it does not retry attribute by attribute, since each would wait out the same timeout `[Source]`.
- Trees can be **cyclic** (Font Book, ~14,500 levels deep) — [BetterSwiftAX](https://github.com/beeper/BetterSwiftAX/pull/6). Handles are fresh on every read, so do not key on pointer identity; strip bidi control characters before comparing — [xa11y](https://xa11y.dev/explanation/accessibility-quirks/)
- **Chromium/Electron:** the web tree is off until asked for. Set `AXManualAccessibility` on the app element ([Electron docs](https://github.com/electron/electron/blob/main/docs/tutorial/accessibility.md)); fall back to `AXEnhancedUserInterface` only when unsupported *and* the app is Chromium. Chrome may report refusal yet enable about 2 s later, and **each new request restarts that countdown**. A fresh Chrome can take over a minute to build its tree — [cua `ax/enablement.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/ax/enablement.rs) `[Source]`
- **Side effect:** `AXEnhancedUserInterface` breaks window positioning and animation for window managers — [accessibility-dev list](https://lists.apple.com/archives/accessibility-dev/2020/Sep/msg00007.html), [Hammerspoon 3224](https://github.com/Hammerspoon/hammerspoon/issues/3224)
- Occluded Electron windows stop updating their tree; the private `_AXObserverAddNotificationAndCheckRemote` keeps them live — [cua blog](https://cua.ai/blog/inside-macos-window-internals)
- **AX lies:** on Electron the shim echoes a written value back through `AXValue` although the page never saw it; Catalyst text views behave similarly. The screenshot is the only truth there — [cua MACOS.md](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/Skills/cua-driver/MACOS.md) `[Source]`. Qt spin boxes and egui fields can report success without changing — [xa11y](https://xa11y.dev/explanation/accessibility-quirks/)
- **No useful tree:** Monaco, Figma, WebGL, xterm, games, Blender — same MACOS.md.
- `AXObserver` callbacks are run-loop bound; `AXValueChanged` carries the element but no delta — [xa11y](https://xa11y.dev/explanation/accessibility-quirks/)
- System facts: the login lock from idle display sleep makes AX windows read as empty; an IOKit `PreventUserIdleDisplaySleep` assertion avoids it — [cua `display_awake.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/display_awake.rs) `[Source]`
- Nested bundles need their own grant in scoped mode (Teams' WebView Helper) — [recall.ai](https://recall.ai/blog/ax-app-access) `[Report]`

### Inferences
- Read order: focused window → batched walk (≤12 attributes, ≤500 nodes or 60 ms, visible rect only) → stop. Run up to ~6 apps in parallel, one serial queue per target pid.
- Click policy: `AXPress` when the element advertises it and the app is not on the "AX lies" list; otherwise a real click at the element's centre. `AXPress` needs no cursor and works in the background, but skips hover and mouse-down behaviour.
- Text policy: known-good native field → set `AXSelectedText`/`AXValue` and read back; Electron, Catalyst or unknown → focus by click, then type.
- Poke Chromium once per process lifetime (pid + start time), back off ≥3 s, use the screenshot meanwhile.
- Tell the user that a Chromium tree adds load; quantified cost: not found.

## 4. Input synthesis

### Takeaway
**Ship foreground "drive mode" first with public `CGEventPost`.** It matches how Skydive is reported to work, and is public API. Background control needs private SkyLight calls and is brittle; make it an optional backend with fail-closed fallbacks.

### Cited Findings
**Public posting**
- `CGEventPost` costs 0.008-0.017 ms median on an unloaded Mac (M2 Max, 14.5) — [rustdesk 16955](https://github.com/rustdesk/rustdesk/issues/16955) `[Measured]`. Real latency is the pacing you add plus other apps' filtering taps.
- **Other apps' taps** (dictation, hotkey tools) hold events; back-to-back posts can be reordered or lose modifiers. xa11y waits until a tail listen-only tap sees each post: 65-339 µs p50 overhead with no other tap, 100 keys in 73 ms instead of 12 — [xa11y PR 714](https://github.com/xa11y/xa11y/pull/714) `[Measured]`
- Default local-event suppression after a post is 250 ms. Set `localEventsSuppressionInterval = 0` or the user's own input is swallowed — [cua `source.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/input/source.rs), same in Freefall's `EventPoster.swift` `[Source]`
- **Unicode typing:** `CGEventKeyboardSetUnicodeString` has a 20 UTF-16-unit ceiling; cua sends 16 per event, never splits a character, and sends Return/Tab as real keys. It bypasses keyboard layout. Screen Sharing and iOS Simulator ignore the string and type "a" — [cua `keyboard.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/input/keyboard.rs) `[Source]`
- Per-character typing, macOS 27, TextEdit in background, 185 characters: ~3,650 ms at an 8 ms gap (~20 ms/char), ~980 ms at 2 ms (~5 ms/char), all 10 read-backs exact — [EMBEDDING.md](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/Skills/cua-driver/EMBEDDING.md) `[Measured]`
- **Keyboard-layout APIs crash off-main:** in a UI app all TIS/TSM calls must be on the main thread; macOS 26.4-26.6 abort otherwise — [cua `input_source.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/input/input_source.rs) `[Source]`
- **Secure input:** while any process has it enabled, even in the background, keyboard taps get no key events — [TN2150](https://developer.apple.com/library/archive/technotes/tn2150/_index.html) `[Apple]`. Check `IsSecureEventInputEnabled()`.
- `PostEvent` is a TCC service separate from Accessibility (`CGPreflightPostEventAccess` / `CGRequestPostEventAccess`); denied posts are dropped silently — [Hammerspoon2 PR 556](https://github.com/Hammerspoon/Hammerspoon2/pull/556)

**Background delivery** (all [cua source](https://github.com/trycua/cua/tree/main/libs/cua-driver/rust/crates/platform-macos/src/input) or [MACOS.md](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/Skills/cua-driver/MACOS.md) unless noted) `[Source]`
- `CGEvent.postToPid` is public and does not move the cursor, but Chromium and Catalyst ignore its clicks.
- Private `SLEventPostToPid` adds the activity-monitor tickle those apps need. Keyboard events to Chromium on 14+ also need an `SLSEventAuthenticationMessage`; mouse events must **not** carry it. The selector used needs macOS 15.
- Chromium click recipe: stamped `mouseMoved`, wait 15 ms, off-screen primer click, wait 100 ms, then the real click. So about **115 ms fixed cost per background click**.
- **macOS 27 broke coordinates:** `CGEventSetWindowLocation` is now read as window-local, not screen, so clicks and drags landed offset by the window origin.
- Focus without raise: two `SLPSPostEventRecordTo` records, skipping `SLPSSetFrontProcessWithOptions` (from [yabai](https://github.com/asmvik/yabai)). cua leaves 120 ms between records, since without it about half of LibreOffice switches failed.
- Not possible in the background: opening menus without the window jumping, hover and tooltips, Chromium right-click (becomes left), modified clicks, canvas/games/Blender/Unity, Tk and other pointer-reading toolkits.
- Electron drags fail through CGEvent because Chromium reads the hardware button state; cua uses the app's Node inspector/CDP instead.
- Apps self-activate (`NSApp.activate` on launch; Chrome on ⌘L); cua watches and re-activates the user's app within tens of ms.
- `agent_display` creates a private-API **virtual display** so agent windows live off the user's screen. Stage Manager may keep a returned window in its strip.

**Notarisation and private API**
- cua-driver ships signed and notarised while `dlopen`ing SkyLight ([installer](https://github.com/trycua/cua/blob/main/libs/cua-driver/scripts/_install-rust.sh)); Peekaboo is notarised and has a private SCK window lookup with an opt-out ([changelog](https://github.com/openclaw/Peekaboo/blob/main/CHANGELOG.md)). Notarisation checks signing, hardened runtime and timestamp ([Apple](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)), and the listed requirements do not mention private API. The risk is breakage, not rejection.

| Call | Public | Verdict for us |
|---|---|---|
| `CGEventPost(.cghidEventTap)` | yes | default |
| `CGEventPostToPid` | yes | text and keys to native apps |
| AX actions | yes | default where reliable |
| `_AXUIElementGetWindow` | private, very widely used | use with fallback |
| `SLEventPostToPid`, `SLPSPostEventRecordTo` | private | optional backend, resolved by `dlsym`, off by default |
| `IOHIDPostEvent` | deprecated-era IOKit | only as a games fallback, later |

### Inferences
- Pacing for drive mode: move with a short timed path (interruptible), mouse-down 1 frame after arrival, 20-40 ms hold, text in 16-unit chunks. Verify by dirty rects, not sleeps.
- Long text: paste is faster, but Peekaboo needs 250 ms before restoring the clipboard and slow readers can still get the old contents ([changelog](https://github.com/openclaw/Peekaboo/blob/main/CHANGELOG.md)). Prefer AX set, then chunked typing, then paste.
- IME active: Unicode-string typing usually bypasses composition, but shortcuts do not. Switch to an ASCII source for hotkeys and restore it. Needs testing with Japanese and Chinese.
- On every stop path release all held keys, modifiers and buttons (Skydive reportedly does).
- Spaces: `CGEventPost` only reaches the visible Space; activating the app follows its window. Direct Space switching is private API.

### Gaps
- IME composition with synthetic events, and Stage Manager click behaviour: no authoritative source found.

## 5. Detecting user takeover, and hotkeys

### Takeaway
Tag every event you post, watch with a listen-only tap, and treat any untagged input as the user. Only do this with a full grant.

### Cited Findings
- Working pattern: private `CGEventSource`, `userData` = your tag, `.eventSourceUserData` set on each event; a listen-only session tap ignores tagged events, and re-enables itself on `tapDisabledByTimeout` / `tapDisabledByUserInput` — Freefall [`InputTap.swift`](https://github.com/walidboulanouar/freefall/blob/main/app/Sources/FreefallClient/InputTap.swift), `EventPoster.swift` `[Source]`; cua tags with `CUA_AGNT`.
- Freefall's tuning: Esc twice within 1.0 s stops everything; a user click, key, scroll or drag interrupts at once; plain motion needs 3 events within 0.25 s, so a bumped trackpad does not stop a task (an "assistive" setting also requires 48 points of straight travel within 0.5 s, for drifting pointers); modifier events that do not change state are ignored because key remappers post them untagged; 0.3 s grace for its own late events; its confirmation pill refuses tagged input, so the agent cannot approve itself — `Safety.swift`, `InjectedInput.swift`, `Overlay.swift` `[Source]`
- Skydive: user input always wins; Esc twice stops; resumes when you pause — [notes](https://notes.nicolasdeville.com/ai/skydive/), [teardown](https://github.com/divyanshsinghtomar-ds/skydive-teardown)
- Permissions: listen-only taps are governed by Input Monitoring (`CGPreflightListenEventAccess` / `CGRequestListenEventAccess`). On 27.3 RC a `keyDown` tap returned nil with only Accessibility granted — [Deck 279](https://github.com/yuzeguitarist/Deck/issues/279) `[Report]`. macOS 27.0 VM: an Accessibility grant also satisfied PostEvent — [Hammerspoon2 PR 556](https://github.com/Hammerspoon/Hammerspoon2/pull/556).
- Global hotkeys through Carbon (`KeyboardShortcuts`) raise **no** permission dialog — [readme](https://github.com/sindresorhus/KeyboardShortcuts)

### Inferences
- Push-to-talk/summon: `KeyboardShortcuts`. Modifier-only holds (e.g. right ⌥) need the tap.
- Kill switches must not depend on the tap alone: also a hotkey, a clickable Stop pill, and a watchdog that pauses if the tap is disabled.
- `eventSourceStateID` alone is not proof of real hardware; other tools post events too. Untagged third-party input counting as "user" is the safe choice.
- Tap callback: copy the fields needed, enqueue, return. Dedicated thread with its own run loop, not main.

## 6. Overlay

### Takeaway
One borderless, non-activating, click-through `NSPanel` per screen, excluded from capture by an SCK filter.

### Cited Findings
- Proven recipe (Freefall [`Overlay.swift`](https://github.com/walidboulanouar/freefall/blob/main/app/Sources/FreefallClient/UI/Overlay.swift)) `[Source]`: `[.borderless, .nonactivatingPanel]`, `level = .screenSaver`, `ignoresMouseEvents = true` (toggled only while the pointer is over a pill), `hidesOnDeactivate = false`, `becomesKeyOnlyIfNeeded = true`, `collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]`.
- cua instead uses the *normal* level ordered above the target window, so the agent cursor sits with its window; macOS 26 can misplace it, needing `orderFrontRegardless` — [cua `overlay.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/cursor/overlay.rs) `[Source]`
- Notch: `NSScreen.safeAreaInsets` gives the camera-housing inset ([Apple](https://developer.apple.com/documentation/appkit/nsscreen/safeareainsets)). `DynamicNotchKit` (MIT, macOS 13+, 1.1.0) is an option. On the new MacBook Pro the 27.3 privacy indicator occupies the Dynamic Island ([Daring Fireball](https://daringfireball.net/2026/12/macos_27-3_live_activity_protection_override)).
- Skydive cursor: logarithmic timing calibrated at 600 points, three speed presets — [teardown §4.3](https://github.com/divyanshsinghtomar-ds/skydive-teardown/blob/main/SKYDIVE-TEARDOWN.md)

### Inferences
- Animate with Core Animation layers driven by `CADisplayLink`; keep SwiftUI for pills and settings. Start input immediately rather than waiting for the glide in background mode; in drive mode the real cursor is the animation.
- Prefer a floating bar to a notch UI for v1, since the system indicator competes for that space.
- Menus and pop-ups can sit above ordinary floating levels, so keep `.screenSaver` level for the stop control.

## 7. TCC and onboarding

### Takeaway
Grants follow the **designated requirement**, not the file. Use one bundle ID and one Developer ID forever, ask in sequence, and never fire two prompts together.

### Cited Findings
- Ad-hoc signed code has a designated requirement tied to that exact build, so macOS cannot recognise the next one — [TN3127](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements) `[Apple]`. This is why unsigned/ad-hoc builds lose grants on every rebuild (Settings may still show "on" for the old one).
- Fix for contributors: a **stable self-signed local certificate** in its own keychain makes grants survive rebuilds — Freefall [`local-identity.sh`](https://github.com/walidboulanouar/freefall/blob/main/app/scripts/local-identity.sh) `[Source]`
- Changing signing team resets grants, as Peekaboo's did in 3.9.6 — [permissions.md](https://github.com/openclaw/Peekaboo/blob/main/docs/permissions.md)
- macOS shows one prompt at a time and drops the second. `CGRequestScreenCaptureAccess` alone sometimes left the app missing from the list on 15+; also asking for `SCShareableContent` registers it — [cua `status.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/permissions/status.rs) `[Source]`
- Screen Recording needs quit and reopen; Skydive has a relaunch flag for it ([teardown §7.1](https://github.com/divyanshsinghtomar-ds/skydive-teardown/blob/main/SKYDIVE-TEARDOWN.md)).
- During the 27.3 flow System Settings blanks its window titles and changes dialog size at each step, so guide panels anchored to it jump — [issue 254](https://github.com/iFurySt/open-codex-computer-use/issues/254)
- MDM: cua documents pre-approval of Accessibility by PPPC profile, while Screen Recording can only be made user-switchable. A search summary of [forum 839069](https://developer.apple.com/forums/thread/839069) says macOS 27 **removed** that Accessibility path. Unresolved conflict. macOS 27 also blocks direct access to the user's TCC database ([27.0 notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes)) `[Apple]`, so CI cannot rely on editing it.

| Permission | Needed for | Check / request | Relaunch |
|---|---|---|---|
| Screen & System Audio Recording | capture, other apps' window titles | `CGPreflight…` / `CGRequestScreenCaptureAccess`, then `SCShareableContent` | yes |
| Direct-capture consent | first real capture | one deliberate capture | no |
| SAPO (27.3+) / Accessibility | AX, posting, active taps | target-`*` probe + PostEvent preflight | AX probe live; preflight may be stale |
| Input Monitoring | listen-only takeover tap | `CGPreflightListenEventAccess` / `CGRequestListenEventAccess` | test |
| Microphone | voice | `AVCaptureDevice.requestAccess(for: .audio)` | no |
| Automation (per target) | AppleScript/JXA fast paths | on first use, only when needed | no |

### Inferences
- Order: microphone (easy) → control permission → Screen Recording with deliberate capture → offer relaunch once → Input Monitoring only if the tap fails without it. Let users try a voice-only or guide-only mode before any grant.
- Poll status at 1 Hz from a fresh process if values look stale. Show exact pane names per OS version and an honest explanation of "Choose Apps" versus "Bypass System Protections".
- Ship a "Permission doctor" screen with a live self-test: capture a frame, read our own fixture window, click our own button.

## 8. Distribution

### Takeaway
Pay for Developer ID ($99/yr) and notarise. An unsigned build is not a viable product for this app: Homebrew rejects it, Gatekeeper is painful, and grants reset on each update.

### Cited Findings
- Notarisation needs Developer ID (not ad-hoc), hardened runtime, secure timestamp and no `get-task-allow` — [Apple](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution) `[Apple]`
- Since macOS 15, Control-click no longer bypasses Gatekeeper; users must go to Privacy & Security — [Apple](https://developer.apple.com/news/?id=saqachfa) `[Apple]`
- Homebrew casks must pass Gatekeeper ([policy](https://docs.brew.sh/Acceptable-Casks)). The September 2026 cut-off **did happen**: e.g. `tomatobar` is `disabled: true`, date 2026-09-01, reason `fails_gatekeeper_check` ([API](https://formulae.brew.sh/api/cask/tomatobar.json)). Homebrew 6 also makes users explicitly trust third-party taps ([6.0.0](https://brew.sh/2026/06/11/homebrew-6.0.0/)).
- Entitlements that work for a non-sandboxed agent (Freefall): `com.apple.security.device.audio-input`, `com.apple.security.automation.apple-events`, sandbox off `[Source]`. An embedded Python/JIT runtime may need `disable-library-validation` or `allow-jit`.
- Sparkle: current 2.11.1; EdDSA plus Apple code signing ([README](https://github.com/sparkle-project/Sparkle), [changelog](https://github.com/sparkle-project/Sparkle/blob/2.x/CHANGELOG)). The `2.x` branch README says macOS 12+.
- Mac App Store: Accessibility-gated control of other apps is reported not sandbox-compatible (DTS, second-hand via [bogopali 32](https://github.com/jamestran1/bogopali/issues/32)); Freefall's entitlements file says the same.
- 27.x SDK hazard: `Date >=` compiled with the 27.3 SDK is weakly imported and missing on 27.2 — Freefall `Shortcuts.swift` `[Source]`. Peekaboo 4.6.0 also shipped a build that failed to start without the macOS 27 runtime. **Test the release binary on the oldest supported OS.**

### Inferences
- Channels: notarised DMG + Sparkle, a Homebrew cask, and source builds with the self-signed identity script. Use a separate dev bundle ID so dev and release grants never collide.
- Never re-sign or rename the bundle after 1.0.

## 9. Swift 6 concurrency, key storage, packages

### Cited Findings
- Swift 6 mode inserts runtime isolation checks: a closure written inside a `@MainActor` type inherits that isolation and traps (`dispatch_assert_queue`) when a framework calls it on another queue, with no compile warning — [Hacker Noon write-up](https://hackernoon.com/swift-6-gave-me-zero-warnings-but-two-objective-c-callbacks-still-crashed-at-runtime), [Swift forums](https://forums.swift.org/t/dispatchsource-crash-under-swift-6/75951)
- Freefall sidesteps this with tools 6.0 but Swift 5 language mode `[Source]`; Peekaboo uses strict concurrency.
- Keychain: the data-protection keychain needs entitlements authorised by a **provisioning profile** embedded in the app; the file-based keychain is "on the road to deprecation" and is the SecItem default on macOS — [TN3137](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains) `[Apple]`

| Package | Version | Licence | Min macOS | Linux | Use |
|---|---|---|---|---|---|
| [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) | 3.1.0 | MIT | 10.15 | no | hotkeys, **use** |
| [AXorcist](https://github.com/openclaw/AXorcist) | 0.2.7 | MIT | 14 | no | AX wrapper; borrow or depend |
| [Peekaboo](https://github.com/openclaw/Peekaboo) | 4.11.1 | MIT | 15 app, 14 libs | no | best Swift reference |
| [cua-driver](https://github.com/trycua/cua/tree/main/libs/cua-driver) | – | MIT (its perception add-on is **AGPL**) | 14 | own backend | optional background backend |
| [MCP swift-sdk](https://github.com/modelcontextprotocol/swift-sdk) | 1.0.0 | MIT → Apache-2.0 | 15 | **yes** | MCP |
| [SwiftAnthropic](https://github.com/jamesrochabrun/SwiftAnthropic) | 2.2.2 | MIT | 12 | **yes** (AsyncHTTPClient) | optional |
| [MacPaw/OpenAI](https://github.com/MacPaw/OpenAI) | 0.7.0 | MIT | 10.15 | not verified | optional |
| [AnyLanguageModel](https://github.com/huggingface/AnyLanguageModel) | 1.5.2 | Apache-2.0 | 14 | manifest lists it | multi-provider candidate |
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | 0.18.8 | Apache-2.0 | 14 | no evidence | on-device STT/VAD |
| [WhisperKit](https://github.com/argmaxinc/WhisperKit) | 1.2.0 | MIT | 13 | no evidence | on-device STT |
| [mlx-swift](https://github.com/ml-explore/mlx-swift) / [mlx-swift-lm](https://github.com/ml-explore/mlx-swift-lm) | 0.33.1 / 3.33.0 | MIT | 14 (lm) | yes, Linux branches | local VLM |
| [Sparkle](https://github.com/sparkle-project/Sparkle) | 2.11.1 | MIT-style | 12 | no | updates |
| [KeychainAccess](https://github.com/kishikawakatsumi/KeychainAccess) | 4.2.2 | MIT | 10.10 | no | skip; ~60 lines of SecItem suffice |

(Versions from jsDelivr, licences and platforms from each repo's files, 2026-12-24.)

### Inferences
- New code: Swift 6 mode in Core; in the Mac layer make callbacks `nonisolated`/`@Sendable` C trampolines that copy plain values into a lock-protected ring buffer or `AsyncStream` with `bufferingNewest`. No allocation, locks, actor hops or logging on the audio render thread.
- Beware `defaultIsolation(MainActor.self)` in any module that defines taps, SCK outputs or audio blocks.
- Keep keys in the data-protection keychain for signed releases, `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`; the file keychain for local builds. Never in UserDefaults, logs or crash reports.
- Provider clients: write a small SSE client in Core rather than three SDKs, because low-latency streaming needs control over parsing.

## 10. Paths faster than the GUI

### Takeaway
Order: known system API or URL → AppleScript for apps that support it → CDP in browsers → AX → pixels.

### Cited Findings
- **App Intents:** no unentitled API lets one app invoke another's intent; the workable route is a signed one-action Shortcut that the user must import once per intent. The maintainers rejected it for that friction — [PR 74](https://github.com/iFurySt/open-codex-computer-use/pull/74) `[Report]`. macOS 27's App Intents work targets Siri ([Apple](https://developer.apple.com/wwdc26/guides/macos/)).
- **AppleScript:** needs per-target Automation consent, which can hang unanswered; cua offers a no-prompt mode that fails at once, and bounds a scripted save to 30 s — MACOS.md `[Source]`
- **CDP:** since Chrome 136 `--remote-debugging-port` is ignored on the default profile; a separate `--user-data-dir` is required — [Chrome](https://developer.chrome.com/blog/remote-debugging-port). For the real profile the user must enable `chrome://inspect/#remote-debugging` and accept a prompt ([cua 2916](https://github.com/trycua/cua/issues/2916), [dev.to](https://dev.to/minatoplanb/chrome-146-finally-lets-ai-control-your-real-browser-google-oauth-included-28b7)); not confirmed in Chrome docs.
- **Launching without stealing focus:** `NSWorkspace.OpenConfiguration.activates = false` is honoured by LaunchServices, but Chrome, Electron, Safari and Calculator activate themselves anyway — [cua `focus_steal.rs`](https://github.com/trycua/cua/blob/main/libs/cua-driver/rust/crates/platform-macos/src/focus_steal.rs) `[Source]`

### Inferences
- v1 fast paths, no model round trip: open app/URL/file (`NSWorkspace`), scroll, key shortcuts, menu item by AX path, volume/media keys. Support **user-named Shortcuts** through `shortcuts run`.
- Treat CDP as an opt-in for a dedicated agent profile.

### Gaps
- Latency of `shortcuts run`, AppleScript and CDP versus GUI: not found.

## 11. Master table: job → API → permission → latency → failure → workaround

"est." = our estimate, to be measured.

| Job | API | Permission | Expected latency | Failure modes | Workaround |
|---|---|---|---|---|---|
| Watch screen | `SCStream`, one display | Screen Recording + direct-capture consent | ~17 ms/frame at 60 Hz; 81 ms open | consent alert mid-task; stalls; stream stops | prime in onboarding; watchdog restart; bounded calls |
| One-off window shot | `SCScreenshotManager` + cached content | same | 60-90 ms | hang with several SCK processes; slow enumeration | timeout; single owner; on-screen-only query |
| Know when UI settled | dirty rects / frame status | same | 1-2 frames est. | blinking carets, video | region of interest; cap 400 ms |
| Hide own overlay | `SCContentFilter` excluding self | same | none | `sharingType=.none` ignored | filter only |
| Read UI | batched `AXUIElement` | SAPO/Accessibility | 25-35 ms per ~400 nodes | busy app, cycles, empty tree, -25211 scoped | 0.25 s timeout; caps; screenshot fallback |
| Wake web tree | `AXManualAccessibility` | same | 0.5-4 s, sometimes >60 s | refusal, countdown restart | once per process; ≥3 s back-off |
| Press control | `AXPress` | same, scoped OK | few ms est. | reports success, no effect | verify; fall back to click |
| Click (drive) | `CGEventPost` HID | **full** SAPO + PostEvent | <0.1 ms post, 20-60 ms with pacing est. | silently dropped when scoped; other taps delay | scope probe; verify; doctor |
| Click (background) | AX, else `SLEventPostToPid` | AX: scoped OK; events: full | ~115 ms Chromium | OS updates, right-click, canvas, macOS 27 coordinates | optional; fall back to drive mode |
| Type text | AX set, or Unicode CGEvent chunks | full; keys to chosen app work scoped | ~7 events per 100 chars; 5-20 ms per char if paced per char | Electron echo, forwarders, secure input | screenshot verify; real key codes; refuse on secure fields |
| Shortcuts | key codes via current layout | full | few ms | layout/IME, off-main crash | TIS on main; cache layout |
| Scroll | pixel `CGEventCreateScrollWheelEvent2` | full | few ms | needs pointer over view; dropped scoped | move first; AX scroll bar |
| Drag | down, interpolated drags, up | full | 150-400 ms est. | Electron background drag; stuck button | drive mode; always release |
| User takeover | listen-only tap + event tag | Input Monitoring and/or full SAPO | <10 ms est. | tap disabled; **system lag when scoped**; secure input hides keys | re-enable; no tap when scoped; hotkey + button |
| Summon/stop hotkey | Carbon via KeyboardShortcuts | none | instant | conflicts | user-configurable |
| Overlay | non-activating `NSPanel` | none | 1 frame | hidden in fullscreen, steals focus | collection behaviour in §6 |
| Launch app/URL | `NSWorkspace` | none | app-dependent | app self-activates | expected in drive mode |
| Browser automation | CDP | user opt-in | not found | default profile blocked | dedicated profile |
| App commands | AppleScript | Automation per app | not found | consent hang | timeout; preflight |
| Shortcuts | `shortcuts run` | none/first-run | not found | needs user set-up | user-named only |
| Store keys | data-protection keychain | none | – | needs profile; ad-hoc prompts | file keychain in dev |
| Update | Sparkle 2 | none | – | team change resets grants | never change identity |

## 12. Ranked risks

1. **27.3 permission flow blocks adoption or half-works** (very likely, severe). Scope probe, per-version onboarding, scoped mode, permission doctor. Test on a clean 27.3.1 machine that has never had a grant.
2. **Silent input loss** (likely, severe). Dropped posts give no error. Verify every action from pixels or AX; never report success from a return code.
3. **Our own tap making the Mac laggy** under limited grants (likely if we get it wrong, severe for reputation). No tap when scoped.
4. **Private SkyLight breaking on an update** (likely, moderate). 27.0 already did. Keep optional, feature-detected, kill-switchable.
5. **Agent keeps acting after the user takes over, or leaves a key held** (moderate likelihood, severe). Tagging, release-all on every exit, watchdog, two independent stop methods.
6. **Wrong-target actions** when focus or windows move between frame and click (likely, moderate). Re-check frontmost pid, window ID and bounds just before posting.
7. **Screen consent alert mid-task**, unknown repeat cadence on 27.x (moderate). Prime it, detect, pause.
8. **Poor AX trees and false AX success** in Electron/Catalyst/canvas (certain, moderate). App-class policy plus screenshot truth.
9. **Swift 6 isolation traps, off-main TIS crashes** (moderate, moderate). Nonisolated trampolines, stress tests.
10. **Signing identity or SDK mistakes** resetting grants or failing to launch on older OSes (low, severe). Freeze identity; test the release artefact on macOS 15, 26 and 27.
11. **Apple's entitlement or "known apps" policy favouring others** (uncertain). Apply when the process is published; do not depend on it.
12. **No Mac in CI for TCC-gated tests** (certain, moderate). The TCC database is closed on 27. Use Linux Core tests, a fixture app on hosted macOS runners where grants exist, and a manual release checklist on a real Mac. Linux sandboxes (Daytona, E2B) cannot validate any macOS layer.

### First tests to run on a real Mac
1. The §0 partial-grant matrix on 27.3.1. 2. Capture latency for stream vs one-shot, M1 and newer. 3. Takeover alternatives without a tap. 4. AX walk times for Safari, Chrome, Slack, VS Code, Finder, Notes. 5. `CGEventPost` click-to-dirty-rect time. 6. IME typing. 7. Whether Input Monitoring is separately needed with a full SAPO grant.
