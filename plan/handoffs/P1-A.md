# P1-A handoff

**Built** (`Sources/OpenDiveMac/Perception/`): `Perception` (observe, fingerprint, `front()`, `release()`, `exclude(windows:)`), `AXTree` (batched reads, `live(_:)`, `live(at:)`), `ScreenStream` (one persistent capture, idle stop, back-off), `Picture` (masks, blank check, JPEG), `WindowServer`, `WebAccess` (wakes Chromium), `Exclusions`.

**State: not green on macOS.** Last run cb9750d, 22 tests, 20 pass. The two failures are the first two rows. Everything after cb9750d is documents.

| Acceptance | Result (`[full]` in the commit message runs the 20 apps and Electron) |
|---|---|
| `.elements` ≤ 40 ms, `.full` ≤ 60 ms, 391 nodes | **Not reliably.** Table below. Last run: 38.7 passes, **71.6 fails** |
| Text and picture show one moment (F-16) | **1 mismatch in 40** in the last run, 0 in each of the 6 before it with the present check (1 of 280) |
| No capture while idle | Stops 3.1-3.4 s after the last look, at once on `release()` and on the lock notification. The system's recording sign goes too |
| Canary password | Native, moving (12 looks), behind another window, Safari, Chrome, Electron 45: never in text or pixels. Perception logs nothing |
| Web elements | Chrome 4-10 s after launch, Electron 6 s, Safari 6-8 s (launch included) |
| 90% of controls in 20 stock apps | 165 of 172 (96%), before that 123 of 124 and 167 of 173. Chess 44 of 50; several apps show only 0-3 controls on first launch, and Preview, Automator, Voice Memos gave no window |
| Displays within 1 point | 2x at negative x: 0.59. Portrait, and above the main display: 0.0 |
| Exclusions | Keychain Access, Passwords, Calculator (as a chosen app), a real administrator prompt, our own window, a single window |

p50 in ms, every run of the 391-node window, oldest first. The code changed between runs, and the runner is noisy:

| | 126f5b3 | ceed4bb | 4500780 | 5bc27ee | 070a4c5 | f5b5b74 | cb9750d |
|---|---|---|---|---|---|---|---|
| elements | 49.8 | 55.2 | 43.8 | 31.7 | 35.7 | 41.0 | 38.7 |
| full | 84.5 | 88.7 | 69.2 | 65.5 | 51.1 | 52.2 | 71.6 |

`.full` cannot go below the read plus 17-33 ms, because it waits for the next refresh to prove that nothing changed. 070a4c5 and f5b5b74 asked for enabled, help and identifier of every control during that wait. cb9750d does so only for controls without a value, which helps `.elements` and costs `.full`.

**Faults planted** (070a4c5, reverted in ab6a872): no masks, no exclusions, no idle stop: red. No check for covering windows: **stayed green**, so the test now also checks a reading without a picture; that version was not mutated again. Real bugs the tests caught: masks for an old display size, a picture older than its text, one-pixel slivers from Chromium.

**Not proven**
- Slack and VS Code (not on the runner); password managers and wallets other than Apple's (matched by bundle ID only).
- Refused permission, back-off and the one-shot fallback: written, never exercised. Real sleep, lock and display-change events: only the lock notification was posted by hand.
- macOS 27.3 scoped access, the capture consent alert, real Retina hardware.
- F-39's target-display setting is not built. The display showing the window is used.

**Surprises**
- `NSWorkspace.frontmostApplication` stays stale without a main run loop. `AXFocusedApplication` is right within 100 ms.
- A capture filter that *includes* apps puts a sharing badge over their window buttons. We exclude instead, and check for private windows after each frame.
- A display can change size under a running stream, so the viewport comes from each frame's `screenRect`.
- Scroll lag, asked by the lead: the reverse of Linux. Positions in Safari and Chrome were right 9-49 ms after the scroll, up to 32 ms *before* the picture. So nothing waits for positions, but web windows wait 40 ms for the picture.
- Chrome refuses `AXManualAccessibility` and answers "not implemented" to `AXEnhancedUserInterface`, yet builds its tree after the second.

**Next agent**
- To close F-16, accept a second look only if it matches too, or wait longer than 17 ms. Both cost `.full` time.
- With a password field on a moving screen, `.full` takes up to 0.6 s. Until Chromium's tree exists, unfocused password fields are not masked (they show bullets).
- Any opaque-looking window in front hides what it covers, even if it is really transparent (probably Chess).
- Only a flat area proves text invisible, and only in `.full`. `.elements` reuses the last answer.
- `VirtualDisplay` changes the main display's size while it lives. Wait after dropping it.
