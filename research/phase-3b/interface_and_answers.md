# Interface and answers: how Open Dive should look and present what it says

Researched 2026-12-27. "Repo" findings come from reading the working tree (commit b24482f) on Linux; nothing was run on a Mac. Repo files are cited by path. Anything labelled *Design value* is a recommendation of this note, not a sourced number.

Limits of the evidence: Apple's Developer Forums and a few pages were read through a summarising fetch tool, so forum wording is paraphrased. Apple's HIG, AppKit and SwiftUI documentation were read as original text from Apple's documentation data. Library facts come from cloned source.

## 1. Why the text is unreadable today, and streaming Markdown on macOS

### Takeaway
The rewriting is a data-model fault, not a font or animation fault. Every token of every progress sentence becomes the one visible line, is cross-faded as if it were a new text, and resizes the window. Fix the model first (activity separate from answer, append only). Then render the answer with a native streaming renderer. Lakr233/MarkdownView 4.9.4 is the best fit to spike first; Textual 0.5.0 is the fallback.

### Cited Findings

**What the app does now**
- All model text goes into one string: `.text(let text)` does `reply += text`, and each new observation adds a newline. Progress notes and the final result are joined in the same `reply` — [LiveSession.swift, lines 283 and 858-868](../../Sources/OpenDiveSession/LiveSession.swift)
- While a task runs, the card shows only the last line of that string, so each new sentence replaces the one before — [OverlayPart.swift, `tell`](../../Sources/OpenDiveApp/Overlay/OverlayPart.swift)
- The card's text view has `.id(model.text).transition(.opacity)` with a 0.38 s spring on `model.text`. A changed string is therefore a new view that cross-fades. The card then sets its window frame to the new size — [ReplyCard.swift](../../Sources/OpenDiveApp/Overlay/ReplyCard.swift)
- The window itself animates for 0.34 s with an overshooting curve — [BarPanel.swift](../../Sources/OpenDiveApp/Bar/BarPanel.swift)
- The bar shows the same last line as its second line at the same time, so two places rewrite themselves at once — [BarView.swift, `detail`](../../Sources/OpenDiveApp/Bar/BarView.swift)
- The final answer in the card also times out: 4 s plus 80 ms per character, at most 45 s. It is cut at 12 lines with no way to expand — [MarkTracker.swift, `readingTime`](../../Sources/OpenDiveCore/Marks/MarkTracker.swift), [ReplyCard.swift](../../Sources/OpenDiveApp/Overlay/ReplyCard.swift)
- Text is shown with `Text(verbatim:)`, so `**` and `#` appear as characters. No Markdown rendering exists in the app — [ReplyCard.swift](../../Sources/OpenDiveApp/Overlay/ReplyCard.swift)
- Before display, `Face.lines` drops blank lines and runs `ScreenText.clean` on each line. `clean` collapses runs of spaces and turns `"` into `'`. That destroys nested lists, code indentation, code quotes and paragraph breaks. **A Markdown renderer alone will not work until answers bypass this cleaner** — [Face.swift](../../Sources/OpenDiveApp/Bar/Face.swift), [Snapshot.swift, `ScreenText.clean`](../../Sources/OpenDiveCore/Snapshot.swift)
- The system prompt never tells the model how to format an answer — [Prompt.swift](../../Sources/OpenDiveModels/Prompt.swift)

**Libraries** (all MIT)

| | [Lakr233/MarkdownView](https://github.com/Lakr233/MarkdownView) | [Textual](https://github.com/gonzalezreal/textual) | [Microsoft SwiftStreamingMarkdown](https://github.com/microsoft/SwiftStreamingMarkdown) | [MarkdownUI](https://github.com/gonzalezreal/swift-markdown-ui) |
|---|---|---|---|---|
| Newest version seen | 4.9.4 | 0.5.0 | 0.7.0 | 2.4.1 |
| Last commit seen | 2026-12-16 | 2026-06-15 | 2026-08-21 | maintenance mode |
| Technology | AppKit/UIKit, own text engine (Litext) | SwiftUI `Text` pipeline | SwiftUI plus AppKit paragraphs | SwiftUI |
| Oldest macOS | 13 | 15 | 14 | not checked |
| Built for streaming | yes: throttle, block reuse, fade of new text, repair of the open end | nothing in README or library code | yes: full-text snapshots, animation | no |
| Selection on macOS | yes | yes, opt-in | selectable text view in source; README silent | not checked |
| Tables, code | both, with highlighting | both, with highlighting | both, with highlighting | both |
| Links | `linkHandler` callback | SwiftUI `openURL` | listener and environment | not checked |
| Accessibility code in source | only button labels and symbol descriptions | none of its own beyond an image helper | explicit in lists, tables, code, paragraphs | not checked |
| Dependencies | Litext, SwiftMath, swift-collections, swift-cmark, LRUCache | concurrency-extras, swiftui-math | six, two pinned to a git revision | not checked |

- MarkdownView throttles rebuilds to 20 per second by default, "so calling it on every token is fine". With streaming on, only appended text fades in — [README](https://github.com/Lakr233/MarkdownView), and `throttleInterval` in its source
- MarkdownView's streaming parse closes an unfinished end: `**bo` already shows as bold, a lone `-` or a partial fence is held back, and earlier blocks parse to the same bytes and are reused. The last update must be parsed without streaming mode — [README](https://github.com/Lakr233/MarkdownView)
- MarkdownView is deliberately not a full CommonMark renderer: raw HTML is simplified, images become links, and tables and code are lifted out of lists — [README](https://github.com/Lakr233/MarkdownView)
- Its `MarkdownParser` target imports only Foundation and cmark — [Package.swift](https://github.com/Lakr233/MarkdownView/blob/main/Package.swift)
- Textual calls itself the successor of MarkdownUI. It uses Foundation's Markdown parser and accepts a custom parser — [README](https://github.com/gonzalezreal/textual)
- MarkdownUI is in maintenance mode and points to Textual — [repository](https://github.com/gonzalezreal/swift-markdown-ui)
- SwiftStreamingMarkdown's AppKit layer is young: it arrived on 2026-06-30, then a link crash (07-07) and paragraph jank (07-08) were fixed on macOS — [commit log](https://github.com/microsoft/SwiftStreamingMarkdown/commits/main).
- Apple's own update lists for SwiftUI and AppKit for June and September 2026 name no Markdown block view and no streaming text view — [SwiftUI updates](https://developer.apple.com/documentation/updates/swiftui), [AppKit updates](https://developer.apple.com/documentation/updates/appkit)

**How good products stream**
- Shopify's Sidekick names the same fault, raw Markdown flashing until a construct is complete, and holds back sequences that could be syntax until they are resolved — [Shopify Engineering](https://shopify.engineering/sidekicks-improved-streaming)
- The Vercel AI SDK's `smoothStream` releases whole words by default, not tokens — [AI SDK](https://ai-sdk.dev/v5/docs/reference/ai-sdk-core/smooth-stream)
- Rules from a 2026 article on stable streaming interfaces: do not rebuild the message on each update; write into the current paragraph; flush once per display frame; follow the end only while the reader is within 60 px of it; clear the buffer on stop; with reduced motion show text at once — [Smashing Magazine](https://smashingmagazine.com/2026/05/designing-stable-interfaces-streaming-content/)
- Raycast's autumn 2026 releases confirm where users feel this: smoother rendering of long streaming responses (2.9), faster streaming and sticky table headers (2.10), no empty header on code without a language (2.13), "softer body text, lighter bold text and a tighter heading scale" (2.15) — [Raycast changelog](https://www.raycast.com/changelog/macos)

### Inferences
- **Cause of "rewrites many times".** Because the `.id` is the whole text, each streamed token recreates the view and starts another cross-fade and possibly another window resize. This follows from the code; confirm once with a screen recording.
- **Recommendation: spike MarkdownView 4.9.4, pinned exactly, behind one view of ours** (`AnswerText(source:isStreaming:)`), so it can be replaced. Accept it only if VoiceOver can read headings, lists, code and table cells, and it builds with the project's Swift 6 settings. If VoiceOver fails, use Textual for finished blocks and drive it with our own stable-block splitter.
- SwiftStreamingMarkdown has the best accessibility code but is a weaker dependency: revision-pinned dependencies usually prevent a normal versioned SwiftPM requirement, and its macOS layer is new.
- **Pipeline to build** (first three parts have no Apple framework, so they belong in a Linux-tested target):
  1. `AnswerText.clean`: a second cleaner for model text. It removes the same invisible, private-use and control characters but keeps newlines, tabs, leading spaces, double quotes and blank lines. Never use it for screen text.
  2. `RevealBuffer`: takes deltas, releases whole words. *Design value:* at most 20 updates per second; empty any backlog within 300 ms; flush at once at the end; drop on stop.
  3. `StableBlocks`: every block before the last is frozen with a stable identity; only the last may change. MarkdownView does this inside; keep the test for it anyway.
  4. The renderer. New text may fade for about 120 ms; nothing already shown moves or fades.
- **Do not simulate typing.** The final result comes through the `finish` tool. If it arrives whole, show it whole with one fade. Streaming matters for long answers only.
- **Untrusted text.** Render no remote images (a URL can carry private data out) and no HTML. Links are plain-looking until the task is over, then open only `https`/`http`, on a click, with the real host shown. This replaces today's "never a link" rule in a controlled way; it needs a safety review because the model may have read a hostile page. No link may look like a system or approval button.
- **Prompt.** Ask for Markdown only in the `finish` text: result in the first sentence, short paragraphs, a list from three items, a table only for comparisons, code in fences with a language, no top-level heading for short answers.

### Gaps
- No library was compiled or timed; no Swift toolchain or Mac was available here. MarkdownView building under the project's Swift 6.4 settings, and its parser on Linux, are unverified.
- VoiceOver behaviour of Litext (MarkdownView's text engine) was not checked; the MarkdownView source itself shows almost no accessibility code.
- A search summary said that a Swift Package Index build of SwiftStreamingMarkdown 0.6.0 showed 30 Swift 6 data-race errors. The page could not be opened, so treat this as unconfirmed.
- No WWDC 2026 session on rich text was found by search. The absence of a system Markdown view rests on Apple's update lists.

## 2. Showing an agent that works for a while and then answers

### Takeaway
One card with two zones: one line of activity that may be replaced, and an answer area that is only ever appended to. The answer stays until the person dismisses it or starts the next task. Good evidence exists for specific activity text and for keeping the card out of the way; there is no solid public study on collapsed versus open step lists.

### Cited Findings
- Apple: specific messages about what is happening help more than a vague status; design for the waiting time; offer Edit, Undo or Retry near the result — [HIG, Generative AI](https://developer.apple.com/design/human-interface-guidelines/generative-ai)
- Skydive shows a bar along the upper edge labelled "Control computer", with a microphone — [TechRepublic](https://www.techrepublic.com/article/news-openai-skydive-chatgpt-mac-voice-control/). It appears on screen as a floating blue orb and draws text and overlays over apps — [MacStories](https://www.macstories.net/stories/openais-skydive-redefines-computer-use-again/). OpenAI says it "can show text, add annotations, and draw directly on your screen" — [OpenAI docs](https://learn.chatgpt.com/docs/features/skydive)
- Skydive's settings are few: shortcut, custom instructions, model speed, mouse speed, keep focus, reset memory. No history view is described — [OpenAI docs](https://learn.chatgpt.com/docs/features/skydive)
- Wispr Flow asked its critics; more than 700 answered. One main complaint was that the fixed bar covered controls such as Gmail's send button. It can now be dragged to either side and remembers its place — [Digital Trends](https://www.digitaltrends.com/computing/wispr-flow-asked-its-haters-what-was-wrong-and-more-than-700-people-answered/)
- Wispr also removed default extra bubbles from the bar — [Wispr docs](https://docs.wisprflow.ai/articles/1613138227-changes-to-flow-bar-bubbles-polish-fetch-links-and-scratchpad)
- Raycast fixed a "Thinking" and tool-activity shimmer that was hard to see in light mode — [Raycast changelog 2.16](https://www.raycast.com/changelog/macos)
- Alter is praised for floating windows that do not take over the screen and for persistent workspaces; the complaint is a learning curve from too many features. The reviews are mostly from deal sites and are weak evidence — [review](https://sumoscout.lovable.app/post/alter-appsumo-review-2026)
- ChatGPT and Claude keep the streaming body out of live announcements and announce only start and end — [azukiazusa.dev](https://azukiazusa.dev/en/blog/accessible-streaming-chat-ui)
- The bar already has a result row with a Copy button, selectable text, scrolling and the last five steps. The corner card has none of these — [BarView.swift, `EndingRow`](../../Sources/OpenDiveApp/Bar/BarView.swift)

### Inferences
**State.** Replace `reply: String` for display with:
```swift
struct Answer { var id: UUID; var markdown: String; var isComplete: Bool }   // append only
var activity: String?      // one line, replaceable: "Reading the invoice in Preview"
var notes: [Note]          // progress sentences, kept for the step list, never in the answer
```

| Event | Activity line | Answer area |
|---|---|---|
| Next tool step | replace, but let each text stand for at least 1.2 s; skip those in between | untouched |
| Model writes a sentence before a tool call | becomes the activity line and one entry in the step list | untouched |
| Text of `finish` | "Writing the answer", then hidden | append |
| Question to the person | "Needs you" | the question, whole |
| Correction during a task | "Changed: …" | untouched |
| New task | new activity | old answer goes to history |

(1.2 s is a *Design value*.)

- **One place at a time.** With the bar open, the bar has it all and there is no card. With the bar small or hidden, the card has it. Never the same sentence in two places, which is what happens now while working.
- **Layout of the card.** Header: glyph, state, elapsed time only after 10 s, close. Activity line, 12 pt, one line, truncated at the end. Answer at 14 pt. Footer after the end: Copy, Expand, "6 steps" (closed by default). *Design values:* width fixed at 380 pt (now 320); height grows downward or upward in whole steps to 360 pt, then scrolls; expanded about 560 by 60 % of the screen height.
- **Resize rule.** Grow only, in steps of about three lines, never shrink while streaming, anchored to the corner. Do not animate the window for text growth.
- **How long.** Progress-only card: leaves 3 s after the task. An answer stays until closed, or until the next task. If a time-out is kept for short confirmations ("Done, sent."), use it only below about 120 characters, and pause it while the pointer is over the card. History keeps every answer with its Markdown source.
- **Copy** gives plain text plus rich text, and Markdown with Option. Code blocks have their own copy button.
- **Clicks.** Today the card lets clicks through during a task, which protects the agent's work. Keep that, and say it plainly: scrolling and copying work once the task ends or is paused.
- **Voice.** The spoken version is one or two sentences written for the ear, not the Markdown read aloud.
- **Placement.** Keep lower right as default and moving out of the cursor's way, but move at most once per task and remember a dragged position (the Wispr lesson).

### Gaps
- No independent review describes how Skydive lays out longer written answers. This needs a hands-on look.
- Nothing usable was found on Dia's or Claude's quick-entry answer panels, nor user research on step lists in agents.

## 3. The menu bar icon

### Takeaway
There are two likely causes on this user's Mac: no room beside the notch, or macOS blocking the item. The second can happen even when the app's own switch is on, because a record of *another* app can block it. On macOS 27 there is no reliable way for an app to know, so the app needs three answers (shown, hidden, unknown), a guided repair, and other ways in.

### Cited Findings
**Why it can be missing**
- macOS hides menu bar extras when space is short, and an app must not rely on them — [HIG, The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)
- macOS 26 added a per-app switch in System Settings, Menu Bar. In one Maccy case the item was off there without the user having done it; switching it on fixed it — [Maccy issue 1224](https://github.com/p0deje/Maccy/issues/1224)
- **A foreign record can block an app.** Control Center keeps `trackedApplications` in `group.com.apple.controlcenter`. Two developers (macOS 26.3 and 26.6.2) found their app allowed in its own record but also listed inside another app's disallowed record, and the item was removed. In the second case the other app was `com.openai.codex`. The log says "Moving host to blocked list". How the entry arises is unknown, and Apple has given no supported reset — [Apple Developer Forums 827337](https://developer.apple.com/forums/thread/827337)
- Claude's own desktop app was reported blocked the same way, with `isAllowed: false`. The reporter's repair edits a protected system file; it is unofficial — [claude-code issue 42019](https://github.com/anthropics/claude-code/issues/42019)
- macOS 27 has an arrow button that opens items which do not fit beside the notch — [Six Colors, quoted by Michael Tsai](https://mjtsai.com/blog/2026/09/25/golden-gate-and-the-notch/); third-party description in [Badgeify](https://badgeify.app/macos-27-golden-gate-menu-bar-changes/)
- The item must be made by the app's main process; items made in a subprocess did not appear — [Apple Developer Forums 806691](https://developer.apple.com/forums/thread/806691), reported in search results only

**What the APIs tell you**
- `isVisible` "returns true even if the status item is temporarily hidden due to insufficient space". It is saved under `autosaveName`, and can be watched with key-value observation — [Apple, isVisible](https://developer.apple.com/documentation/appkit/nsstatusitem/isvisible)
- `isVisible` also stays true when the System Settings switch is off (FB20384263). Apple's engineer confirmed there is no API for the switch and advised telling the user about it in the app — [Apple Developer Forums 801489](https://developer.apple.com/forums/thread/801489)
- Up to macOS 26: on a 14-inch MacBook Pro with 26.6.2, hidden items lost `.visible` in their window's `occlusionState` and their frames lay in the notch gap or off the left edge — [Snapzy pull request 674](https://github.com/duongductrong/Snapzy/pull/674). Tailscale uses the same signal with `NSWindow.didChangeOcclusionStateNotification` and warns of false alarms on lid and display changes — [Tailscale](https://tailscale.com/blog/macos-notch-escape)
- **macOS 27: `occlusionState` no longer reflects this** (FB23349447, unresolved in the thread) — [Apple Developer Forums 836113](https://developer.apple.com/forums/thread/836113)
- `expandedInterfaceDelegate` is only for items with a custom window. An item with an `NSMenu` gets no such callbacks — [Apple](https://developer.apple.com/documentation/appkit/nsstatusitem/expandedinterfacedelegate). Open Dive uses a menu and does not need it.
- The macOS 27 release notes hide menu item images by default; use `preferredImageVisibility` if one is needed — [macOS 27 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27-release-notes)

**What the app does now** — [MenuBar.swift](../../Sources/OpenDiveApp/Bar/MenuBar.swift), [make-app.sh](../../scripts/make-app.sh)
- It uses AppKit's `NSStatusItem`, square length, a template image, an autosave name, in the main process. That is sound. It is not a SwiftUI `MenuBarExtra`, so those bugs do not apply.
- There is no `LSUIElement`, and the activation policy is `.regular`. This does not prevent a status item.
- It writes the undocumented key `NSStatusItem Preferred Position status` = 0, and only after creating the item.
- `isShown` depends on `occlusionState`, so on macOS 27 its answer cannot be trusted either way. It also picks the first window whose class name contains "StatusBar" instead of `item.button?.window`.
- It never sets `isVisible = true`.
- The Home page offers a hint for both notch and settings, but cannot say which one applies — [HomePage.swift](../../Sources/OpenDiveApp/Settings/HomePage.swift)

**Drawing it**
- Black and clear only, the system colours it; the menu bar is 24 pt high; show a menu, not a popover; let people choose whether it is there; offer a Dock menu too — [HIG, The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)

### Inferences
- **Ranking for this user:** (1) no room beside the notch; (2) blocked by the switch or by a foreign record. The second deserves a real check: a pattern where one of the reported "owners" is an AI coding app suggests that an app started from inside another app may be booked under it. That is a guess, but this app is built and started by agents, and the docs screenshot shows several copies on the test Mac. Ad hoc signing as a cause of a missing icon has no evidence either way.
- **Ten-minute diagnosis on the user's Mac**, in this order:
  1. macOS version. On 27, click the arrow at the edge of the icons.
  2. System Settings, Menu Bar: is Open Dive listed, once, and on?
  3. Quit three other menu bar apps and restart Open Dive. If it appears, it was room.
  4. `log stream --predicate 'eventMessage CONTAINS "blocked"' --process ControlCenter` while starting the app; look for "Moving host to blocked list" with our bundle ID. (Command not tested here.)
  5. Read only: `defaults read group.com.apple.controlcenter trackedApplications`; look for our bundle ID inside another app's record. (May be refused.)
  6. Keep one copy in /Applications, start it from Finder, and test again.
- **Never patch Control Center's file from the app.** If the foreign record is confirmed, let the user switch on *the other app* too in System Settings, Menu Bar, and see whether the icon comes back (untested idea), then file the report Apple asked for.
- **Detection to build:**
```swift
enum IconPresence { case shown, hiddenByNotch, removed, unknown }

func presence(_ item: NSStatusItem) -> IconPresence {
    guard item.isVisible else { return .removed }                       // ⌘-dragged out, or we hid it
    guard let w = item.button?.window, let s = w.screen else { return .unknown }
    if let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea,
       w.frame.midX > l.maxX, w.frame.midX < r.minX { return .hiddenByNotch }
    if #available(macOS 27, *) { return .unknown }                      // occlusion says nothing there
    return w.occlusionState.contains(.visible) ? .shown : .unknown      // full screen and auto-hide also end here
}
```
  Check 2 s after start, on `didChangeOcclusionState` (26 and older) and on `didChangeScreenParameters`. Say something only after two equal answers 5 s apart.
- **Because `unknown` is common, ask the person once.** Setup's last page shows the glyph at real size: "Do you see this at the top right?" Yes / No. "No" opens a page with two pictures: the arrow or notch, and the switch in System Settings, with a button that opens it.
- **Creation order:** create, set `autosaveName`, set `isVisible = true` only when our own "Show in menu bar" setting is on, set image, set menu. Add that setting; it is what the HIG asks for and gives one clear repair.
- **Preferred position:** keep the seed only if a test on 26 and 27 shows that it works; it is undocumented. Set it before the item exists. Do not overwrite a stored value.
- **Do not add a second status item** as a detector.
- **Other ways in must be complete:** Dock menu (exists), reopening from Finder (exists), ⌃Space, and the bar.

### Gaps
- The user's macOS version and the actual cause are not known.
- No public source shows a working detection method on macOS 27, or whether the preferred-position key still counts.
- Forum thread 794920 could not be read again (rate limit); a search summary says one such case was fixed by a later macOS 26 beta.

## 4. One identity

### Takeaway
The app now has two different arrows, and four different menu bar pictures exist or are drawn. Use one silhouette from one set of numbers in three clearly separated roles: tile, glyph and cursor. Add an Icon Composer file next to the existing `.icns`.

### Cited Findings
**Inventory in the repo**

| Place | What it shows now |
|---|---|
| Dock, Finder, About, setup, corner card | the tile with the diving pointer, tip to the lower left (`Logo`, direction 124°) — [Logo.swift](../../Sources/OpenDiveCore/Theme/Logo.swift) |
| Bar, small sign, Home, marks on the screen, the agent's cursor | another arrow, tip to the upper left, with other proportions (`Pointer.path`) — [AgentCursor.swift](../../Sources/OpenDiveApp/Overlay/AgentCursor.swift) |
| Menu bar at rest | a filled tile with the diving pointer as a hole — [MenuBar.swift](../../Sources/OpenDiveApp/Bar/MenuBar.swift) |
| Menu bar while working | Apple's `cursorarrow.motionlines` symbol, a third arrow — same file |
| `Resources/Brand/menu-bar.svg` | a pointer split by a wave, a fourth form, made by the logo script; no reference to it found in `Sources` — [make-logo.py](../../scripts/make-logo.py) |

- The split is deliberate: a comment says the logo "has a pointer of its own, which dives" — [AgentCursor.swift](../../Sources/OpenDiveApp/Overlay/AgentCursor.swift)

**Rules**
- A consistent design stops people from taking one app for several; keep the core features the same in default, dark, clear and tinted appearances — [HIG, App icons](https://developer.apple.com/design/human-interface-guidelines/app-icons)
- Give square, unmasked, preferably vector layers with clear edges; no shadows, glows or highlights of your own; the system adds them — same source
- With a bitmap, macOS tries to split the icon into layers itself; an Icon Composer file gives control — same source
- `.icon` is compiled by `actool` to `Assets.car`. Tauri uses `--app-icon Icon --include-all-app-icons --platform macosx --target-device mac --minimum-deployment-target 26.0 --output-partial-info-plist …`, and skips it below actool 26 — [tauri-bundler source](https://docs.rs/crate/tauri-bundler/2.9.2/source/src/bundle/macos/icon.rs)
- Chromium also ships vectors for macOS 26 and later and bitmaps for older systems — [Chromium docs](https://chromium.googlesource.com/chromium/src.git/+show/fafff21/docs/mac/icons.md)
- Developers put `Assets.car` and an `.icns` of the same name in Resources, and set `CFBundleIconName` next to `CFBundleIconFile` — [Apple Developer Forums 794485](https://developer.apple.com/forums/thread/794485), [electron-builder 9254](https://github.com/electron-userland/electron-builder/issues/9254), both via search results

### Inferences
- **One silhouette.** Make `Logo.pointer` the only arrow geometry. Roles:
  1. **Tile**: app identity at 18 pt and larger: Dock, About, setup, history header, notifications. Never recoloured.
  2. **Glyph**: the same pointer without a tile, one colour, *same diving direction*: bar, card header, small sign, Home, menu bar.
  3. **Cursor**: the same silhouette turned so that its tip is at the upper left, white rim. Only on the screen, only as a pointer, because there the tip must point at the target.
- **Menu bar.** Use the glyph, not a tile with a hole; most menu bar extras are free-standing shapes, and at 18 pt the hole is small. *Design values:* 18 × 18 pt canvas, about 15 to 16 pt of ink, optically centred, vector or drawn, `isTemplate = true`.
- **State in the menu bar:** keep the silhouette always and add a small mark: a dot for working, two bars for paused, an exclamation mark for "needs you". Do not swap the whole picture. No constant animation there.
- **Generate everything** from `make-logo.py` or from `LogoShape`, and delete the unused fourth form.
- **Icon Composer:** the three layers already exist in `Resources/Brand/layers`. Import them, set default, dark and mono, commit the `.icon`, compile on the rented Mac with Xcode 26 or later, commit the resulting `Assets.car` so that builds need no Xcode, and keep the `.icns` for macOS 15.
- Check at 16, 18, 32, 128 and 1024 px, in light, dark, tinted and clear, over a light and a dark wallpaper.

### Gaps
- `actool` was not run here. The plist key and same-name fallback come from developers, not from Apple documentation.
- Apple's HIG gives no exact pixel size for a menu bar glyph beyond the 24 pt bar height.

## 5. The settings window

### Takeaway
It looks wrong for three reasons: every control has the same pink chip, so nothing stands out; hints sit on almost every row; and history, old builds and diagnostics live among settings. Use the system's sidebar and grouped form, go from nine pages to six, and keep the theme for the window, the selection and one main action per page.

### Cited Findings
**Apple's guidance** — [HIG, Settings](https://developer.apple.com/design/human-interface-guidelines/settings)
- Minimise the number of settings; choose defaults so that most people change nothing.
- Settings are for general, rarely changed things. Options for a task belong where the task is.
- Do not repeat system-wide settings.
- Dim minimise and maximise; the window title names the visible pane; reopen the last pane; keep navigation stable and always showing where you are.
- Apple still describes a toolbar with panes as typical.

**Sidebars and materials**
- Sidebar row height, text and symbols follow the user's chosen sidebar size, and people who set their own accent colour expect sidebar icons in it. Do not put critical things at the bottom — [HIG, Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars)
- Liquid Glass is for controls and navigation, not for content, and to be used sparingly; standard components get it by themselves — [HIG, Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
- `NavigationSplitView` gets the floating glass sidebar on macOS 26; custom backgrounds behind bars and sheets should go; tint only for meaning — [WWDC25 session 323](https://developer.apple.com/videos/play/wwdc2025/323/)
- With a colourful background, prefer monochrome control labels; too much colour makes labels harder to read. Colour the background of a main action, not its text — [HIG, Color](https://developer.apple.com/design/human-interface-guidelines/color)

**Now** — [SettingsView.swift](../../Sources/OpenDiveApp/Settings/SettingsView.swift), [SettingsPart.swift](../../Sources/OpenDiveApp/Settings/SettingsPart.swift), [Rows.swift](../../Sources/OpenDiveApp/Settings/Rows.swift), [screens](../../docs/screens/setup-and-settings.png)
- Nine pages: Home, General, Model, Voice, Permissions, Privacy, Approvals, History, About.
- Sidebar, form, toggle, picker, segments and stepper are all custom.
- Minimise is enabled; the title is always "Open Dive Settings" and hidden.
- About shows a list of old builds with "Move to Trash". Model shows long legal text about the provider.

**Measured contrast of the theme** (WCAG formula on [t3-chat.json](../../Resources/Theme/t3-chat.json))

| Pair | Light | Dark |
|---|---|---|
| foreground on background | 12.2 | 10.0 |
| muted text on card | 6.2 | 7.6 |
| white-ish on primary | 5.7 | 5.0 |
| sidebar text on sidebar | 5.6 | 12.0 |
| **primary on card** (switch on, chosen radio) | 5.3 | **1.9** |
| **border on card** | **1.5** | **1.2** |
| secondary chip on card | 1.4 | 1.1 |
| chosen sidebar row on sidebar | 1.2 | 1.1 |

- Apple uses 4.5:1 for text up to 17 pt, and asks for a higher-contrast scheme with Increase Contrast when the default falls short — [HIG, Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility). WCAG asks 3:1 for parts needed to recognise a control — [WCAG 1.4.11](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html)

### Inferences
**Text contrast is fine. These parts of the theme hurt:**
1. *Pink `secondary` chip on every popup, button and key.* No hierarchy. Keep it for real buttons; make pickers borderless or system style.
2. *Magenta text on every unselected sidebar item in light mode.* Reads as nine links. Use `foreground` for text; keep magenta for the chosen row.
3. *Dark mode: `primary` on dark card at 1.9:1.* The "on" switch and chosen radio are hard to see. Use `ring` (3.6:1 on the background) or a lighter primary there, and always show a second sign (thumb position, tick).
4. *Dark borders at 1.2:1.* Groups melt together. Separate by fill first; raise the border with Increase Contrast.
5. *All neutrals tinted.* Keep the page tint, but let the card be pure white in light mode; today card and background have the same colour (1.00:1).

**Pages, from nine to six**

| Page | Contents |
|---|---|
| General | Open at login, show in menu bar, appearance, shortcut, bar place, where answers appear, updates |
| AI | Account or key (also Codex and Claude plans), model, stronger model, instructions |
| Voice | Key, microphone, language, speech engine, spoken answers |
| Control | When it asks, limits, speed, what happens when you take over |
| Privacy & Permissions | macOS switches with live state, hidden apps and sites, provider facts behind "Learn more" |
| Advanced | Diagnostics, display choice, debugging record, other copies |

- **Home and History leave Settings** and form the app's main window, opened from the Dock. ⌘, opens only Settings. About becomes the standard About panel with icon, version, licence and links. Old builds appear only as a warning when there is a problem.
- **Structure:** `NavigationSplitView`, `List(selection:)` with `.listStyle(.sidebar)`, `Form` with `.formStyle(.grouped)`, native `Toggle`, `Picker`, `Stepper`, `.tint(primary)`. Custom only: shortcut recorder and the three-way approval choice. Test early that the grouped form accepts the theme's page colour with `.scrollContentBackground(.hidden)`; developers report that some row styling is ignored on macOS 26 (search summary of forum threads).
- **Density:** *Design values:* window 760 × 560, sidebar 200, content column at most 560 wide, 13 pt labels, 11 pt hints, title 20 pt semibold. At most one hint for each group; a row gets one only when the consequence is not obvious. No page over two screens long.
- **Search:** not needed at six short pages. Add `.searchable` only above about 40 settings.
- **Writing:** name by result ("Ask before sending or paying"), not by mechanism.

### Gaps
- No trustworthy source ranks Mac apps by their settings window, so none is named as "praised".
- Which settings this user changes is unknown.

## 6. Motion and smoothness

### Takeaway
Animate state changes, not text. The jerky feel comes mainly from animating window size on each text change. Measure with Instruments before tuning springs.

### Cited Findings
- Avoid motion on frequent interactions; keep feedback brief and precise; do not make people wait for it; never let motion be the only signal — [HIG, Motion](https://developer.apple.com/design/human-interface-guidelines/motion)
- With Reduce Motion: less bounce, fades instead of movement, no blur animations — [HIG, Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)
- Views must finish updating before the next frame or there is a hitch. Instruments marks view bodies orange above 500 µs and red above 1000 µs, and shows cause and effect of updates — [Apple, SwiftUI performance](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance)
- Move heavy work out of `body` and cache it. Before `onGeometryChange` triggers a layout, test that the change is larger than a threshold — same source
- Nearby glass elements belong in one `GlassEffectContainer`; `glassEffectID` morphs between them — [WWDC25 session 323](https://developer.apple.com/videos/play/wwdc2025/323/)
- `NSView.displayLink(target:selector:)` runs in step with the view's display and stops when the view is hidden — [Apple](https://developer.apple.com/documentation/appkit/nsview/displaylink(target:selector:))
- Present values: 0.22 s snappy, 0.38 s spring with 0.18 bounce, 0.34 s window growth with overshoot — [Look.swift](../../Sources/OpenDiveApp/Look.swift), [BarPanel.swift](../../Sources/OpenDiveApp/Bar/BarPanel.swift)

### Inferences
- At 120 Hz a frame is 8.3 ms. Aim for less than 4 ms of main-thread work for each update of the card while the agent also works.
- *Design values:*

| What | How |
|---|---|
| Hover, press | 0.1 to 0.15 s, ease out |
| Card or bar appears | 0.25 s, no bounce, 8 to 12 pt travel plus fade |
| Small sign turns into the bar | 0.3 s spring, bounce at most 0.1, one shared shape |
| Leaves | 0.15 s, ease in |
| Activity line changes | 0.12 s cross-fade, no movement |
| New answer text | fade of the new words only, about 0.12 s |
| Window grows for text | none |
| Settings page changes | none (now an 8 pt slide on each click) |

- Keep the panel's window at a fixed maximum size with a transparent rest, and animate only the layer inside, where click-through permits. Otherwise change the frame in whole steps without animation. Moving the layer and not the window is already done for appearing.
- Liquid Glass: let the system sidebar and toolbar have it. Do not put answers on glass: they lie over any window, and an opaque card reads better. This agrees with the present design and the user's wish for few effects.
- Avoid: `.id(text)`, animating height from `onGeometryChange`, blur over the full screen, shimmer that runs for minutes, matched geometry between two windows.
- **Measure:** Instruments templates SwiftUI and Animation Hitches, release build, on the user's MacBook and on an external 60 Hz display. Replay a recorded stream of 1,500 words with a table and three code blocks, not a live model.

### Gaps
- No Mac measurements exist yet; the claim about window resizing follows from code and needs one trace.
- Apple publishes no official hitch limit for macOS that was found here.

## 7. Accessibility

### Takeaway
Do not read streaming text out. Announce the start and the end, leave focus alone, and make the finished answer a proper readable structure.

### Cited Findings
- ChatGPT and Claude keep the streaming body out of live regions and announce start and completion separately; focus stays in the input field. Announce start, completion, cancellation and failure, politely — [azukiazusa.dev](https://azukiazusa.dev/en/blog/accessible-streaming-chat-ui)
- `AccessibilityNotification.Announcement` takes a priority through `accessibilitySpeechAnnouncementPriority`; high priority interrupts other speech and cannot be interrupted — [Apple](https://developer.apple.com/documentation/accessibility/accessibilitynotification/announcement)
- Open Dive announces each state change with high priority, and at the end reads the whole result text — [BarPart.swift, `announce`](../../Sources/OpenDiveApp/Bar/BarPart.swift)
- No code reads the Increase Contrast setting (no match for it in `Sources`). Reduce Motion is respected in many places — [Sources](../../Sources/OpenDiveApp)
- macOS default text is 13 pt, minimum 10 pt; macOS has no Dynamic Type; support for enlarging text by 200 % is asked for ideally — [HIG, Typography](https://developer.apple.com/design/human-interface-guidelines/typography), [HIG, Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)

### Inferences
- Use high priority only for "needs your OK" and failures; medium for "Done" plus the first sentence. The rest is read on demand. Do not let VoiceOver and the app's own voice speak at once: with VoiceOver on, mute spoken answers by default.
- Give the answer a label ("Answer"), headings the header trait, tables row and column order, code blocks one element with a Copy action.
- Add an answer text size setting (13, 14, 16, 20) with ⌘+ and ⌘−, since the system has none.
- With Increase Contrast (`accessibilityDisplayShouldIncreaseContrast`, `colorSchemeContrast`): borders at 3:1 or more, no muted text on tinted fills.
- With Reduce Motion: no word fade; text appears block by block.

### Gaps
- None of this was tried with VoiceOver on a Mac.

## 8. Prioritised changes with acceptance criteria

### Takeaway
Do items 1 to 4 first: they answer the user's complaint about unreadable text and the missing icon. Items 5 to 8 make it look like one product. Priorities and values are this note's judgement based on the findings above.

### Cited Findings
- Sources for each item are in the sections named in the table — [section list in this file](interface_and_answers.md)

### Inferences

| # | Change | Accepted when |
|---|---|---|
| **P0-1** | Separate activity, notes and answer in the session state (§2) | Linux test: replay a recorded 20-step task; the answer string only ever grows by appending, and holds no progress sentence. The activity line changes at most once in 1.2 s. The same sentence is never in bar and card at once |
| **P0-2** | Remove `.id(text)`, text springs and window animation on text (§1, §6) | Screen recording at 60 fps of a 1,500-word replay: no pixel of a finished line changes. The window only grows, in steps |
| **P0-3** | Markdown answers: own cleaner, reveal buffer, renderer behind `AnswerText` (§1) | Fixture with headings, nested lists, a 6 × 10 table, three code blocks, links, quotes and emoji: correct in light and dark. Cut at every character position, raw `**`, backticks or half a fence never show (up to a listed set of exceptions). Indentation and `"` survive. No remote image is loaded (checked with a network log). Links: only http/https, on a click, host visible |
| **P0-4** | Answer stays; Copy, Expand, steps, history (§2) | A 300-word answer is still there after 10 minutes. Everything can be reached by scrolling. Copy gives valid Markdown and rich text. It is in the history after a restart |
| **P0-5** | Menu bar: diagnosis on the user's Mac, then three-state detection, "Show in menu bar" setting, question in setup (§3) | The cause on the user's Mac is written down. On 15, 26 and 27: with room the icon shows in light, dark and on a coloured wallpaper; with the system switch off or a full bar the app never claims that it is visible, and the help page opens the right pane. Every function can be reached without the icon |
| **P1-6** | One silhouette, three roles; `.icon` plus `.icns` (§4) | One geometry in the code; a test compares the paths of tile, glyph and cursor after rotation. A sheet with all places side by side is checked by the user. Dock icon right on 15, 26 and 27, in dark, tinted and clear |
| **P1-7** | Settings: native structure, six pages, Home and History out, About panel (§5) | Six pages, none longer than two screens. Title follows the page; minimise and zoom are off; the last page returns. Full keyboard use. At most one filled button for each page. A new person finds "change the shortcut", "stop asking about X" and "change the model" in under 15 s each |
| **P1-8** | Theme repair (§5) | Text at least 4.5:1, control shapes and states at least 3:1 in both modes; a unit test computes this from the theme file, as it already does for some pairs |
| **P1-9** | Motion budget (§6) | In the replay: no hitch over 16 ms that our process causes, no view body over 1 ms, and main-thread work under 4 ms for each update, on the user's MacBook |
| **P1-10** | VoiceOver, contrast, text size (§7) | With VoiceOver: one message at the start and one at the end, nothing in between; the answer can be read by heading. Increase Contrast changes borders visibly. ⌘+ enlarges the answer to 20 pt without clipping |
| **P2-11** | Remembered card position; moves away at most once per task (§2) | Drag, restart: same place, also after a display was unplugged |

**Order and risk.** 1 and 2 need no library and remove most of the pain; ship them alone first. Give the library spike in 3 a fixed limit of one day with the VoiceOver and Swift 6 checks as its exit test. 5 needs the user at the Mac for ten minutes; nobody else can find the cause.

### Gaps
- Time targets for finding settings and frame budgets are design targets, not published standards.
- The user should see the glyph and the settings page as pictures before both are built; taste cannot be settled by sources.
