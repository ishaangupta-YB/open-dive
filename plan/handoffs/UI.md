# The new look, handoff

**The colours, sizes and controls described in `plan/THEME.md` replaced those of the first version on the same day.** What is said here about movement, windows and tests still holds.

**Built**
- `Sources/OpenDiveApp/Look.swift`: our colour, the app's sign, buttons, cards, key hints. Every window takes them from there. `Paint.agent` in Core is the colour itself.
- `Overlay/AgentCursor.swift`: the agent's cursor is a pointer with a white rim, a little larger than the system's. It sets off from the person's own pointer, leans into its way, dips and sends out a ripple on a press, and carries a small sign while it types, scrolls or drags. While the model thinks its glow breathes.
- `Sources/OpenDiveCore/Marks/Glide.swift`: the way from one place to the next, for the overlay and the driver alike. Starts and ends with no speed and bends when it is sent elsewhere halfway.
- `DesktopDriver.approach` and `RunnerEvent.approaching`: the pointer sets off, the runner waits until it has arrived (0.30 to 0.90 s at the balanced pace, nothing at the fast one), and only then takes its last look at the target, asks and acts. The ripple comes with the real press. A first version waited inside the driver, after the runner's check: a list that sorted itself anew in that time could put another file under the pointer.
- `Bar/`: one headline a state, a send button, key hints, and a window that grows and shrinks softly. It still steps aside at once. The question before a risky step never moves by itself: a button that slides under the pointer catches a click.
- `Onboarding/SetupView.swift`: one thing at a time, with a picture of the switch to look for in System Settings.
- `Bar/HearingViews.swift`: what the microphone hears.
- `Resources/AppIcon.icns` and `Resources/Brand/`, written by `scripts/make-logo.py` from the numbers in `Logo.swift`, which `AppMark` draws from too.

**To look at it:** `scripts/pictures.sh <folder>` on a Mac photographs the bar in every state, `WindowPictures` and `OverlayPictures` the rest.

**Surprises**
- Two tests spoiled whole runs on the Mac. `LogTests` ended the process with an Objective-C exception, so everything after it never ran; `ConsentTests` left the bar on the screen, over what later tests click. If many tests fail with "never happened: the press", look at the screen first: `scripts/mac.py <id> screen shot.png`.
- `scripts/mac.py` refuses to copy while there are untracked files, also those of agents in `.claude/worktrees`. Put that folder into `.git/info/exclude`.
- About 100 ms after the password box of macOS has answered, macOS brings up the app that was in front before ours, and refuses our `NSApp.activate()`. `SettingsModel.comeBack` waits for that moment, and the window then orders itself to the front. The other app raises its own window later still (Finder more than Safari), so it does that four times within 0.8 s.
- After a new field in `Preferences`, the Mac kept an old object file of `RulesTests`, and the test process died in `swift_retain`. `swift test` then waits for a dead process, which looks like a hang. A new crash report in `~/Library/Logs/DiagnosticReports` gives it away; `rm -rf .build` cures it. Since then `Package.swift` prevents it.

**Next agent**
- Shape layers know nothing of Retina. `sharpen` in `OverlayScene` tells them.
- A view in the bar must not animate its size: the window follows the content, and does that itself (`FloatingPanel.go`).
