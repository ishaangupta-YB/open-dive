# The theme, end to end

The user's words, 2026-12-26: "fix the entire/overall theme … no too much gradients, be elegant … implement both dark/light mode, user should get that option … use this theme and exact colours perfectly" (tweakcn's `t3-chat`) … "design a crazy perfect app logo" … "the cursor movement should be very soothing and satisfying, and not a janky movement. also when displaying text of what was done, display it in a beautiful proper Mac font perfectly and with proper sizing."

**The goal in one picture:** `docs/design/theme.png`, light and dark. It is drawn in a browser with the exact colours, so its font is Inter; on the Mac it is the system font. Follow it for colour, spacing and weight, not for wording.

## There already (branch `claude/beautiful-cray-9l26jd`, on top of a734a26)

| What | Where |
|---|---|
| The theme's own file, unchanged | `Resources/Theme/t3-chat.json` |
| All its colours, light and dark, and what each is for | `Sources/OpenDiveCore/Theme/Theme.swift` |
| The logo's shape in numbers | `Sources/OpenDiveCore/Theme/Logo.swift` |
| Logo files: SVG, 1024 px PNG, menu bar template, layers for Icon Composer | `Resources/Brand/`, written by `scripts/make-logo.py` |
| The new `.icns`, 16 to 1024 px | `Resources/AppIcon.icns` |
| `Preferences.appearance`: `system` (default), `light`, `dark` | `Sources/OpenDiveCore/Preferences.swift` |
| A calmer way for the pointer: 0.30 to 0.90 s instead of 0.24 to 0.75, with a longer coming to rest | `Sources/OpenDiveCore/Marks/Glide.swift` |
| Tests: every number equals the JSON, contrasts, logo, preference, glide | `Tests/OpenDiveCoreTests/Theme/`, `Marks/GlideTests.swift` |

563 Linux tests pass. **Nothing here has been compiled or seen on a Mac**, and no window uses the theme yet. That is the work below.

## Rules
1. Every colour comes from `Theme`. No `.blue`, `.pink`, `.orange`, `.green`, `.indigo`, `.gray`, `.red`, no `Color(red:…)`, no `windowBackgroundColor`. Exceptions: the six mark colours a person can name (`Mark.Color`), white around the pointer, black in shadows.
2. **No gradients at all.** `Look.brand`, `Look.button`, `.gradient` in `Face` and `SettingsView`, the wash at the top of `SetupView`, the light edge in `OnSheet` and the gradient inside the pointer all go. The one soft thing left is the pointer's halo.
3. Two traps of the theme in the dark: `primary` on a window reaches 2.1:1 and `destructive` 1.05:1. Both are grounds only. For links and signs use `Theme.Role` (`link`, `failed`).
4. Colour is never the only sign of a state. Shapes, symbols and names in `Face` stay as they are.

## Steps, each a commit of its own

**1. Look.swift.** One dynamic colour per token, `Color(nsColor: NSColor(name: nil) { … })`, picking `Theme.Mode` from `isDark`, and the same for `Theme.Role`. `Paint.agent.fill` becomes `Theme.color(.agent, .light)` and `glow` goes. `AppMark` draws `Logo` (sky, sea, then the pointer in white and, clipped to the water, in `below`; let the white reach a little under the water or a seam shows).

| Part | Ground | Words | Line and corner |
|---|---|---|---|
| Bar and approval sheet | `popover`, opaque, no blur | `popoverForeground`, second line `mutedForeground` | `border` 1 pt, 12 pt |
| Windows | `background` | `foreground` | |
| Cards, grouped rows | `card` | `cardForeground` | `border` 1 pt, 8 pt |
| Sidebar, chosen row | `sidebar`, `sidebarAccent` | `sidebarForeground`, `sidebarAccentForeground` | `sidebarBorder`, 6 pt |
| Main button | `primary`, 90% when hovered | `primaryForeground` | 6 pt, 28 pt high |
| Other button | `secondary`, 80% when hovered | `secondaryForeground` | 6 pt |
| Icon button | none, `accent` when hovered | `mutedForeground`, stop: role `failed` | 6 pt, 28 × 28 |
| Field | `background` | `foreground`, prompt `mutedForeground` | `input` 1 pt, focus: `ring` 2 pt at 45%, 8 pt |
| Key hint | `muted` | `mutedForeground` | `border`, 4 pt |

**2. States** (`Face`, `Badge`, `HearingViews`, `MenuBar`): flat fills from the roles `done`, `listening`, `paused`, `review`, `failed`, each with its `…Ink`. The working ring: `muted` with an arc in `ring`. "Done" is `primary` with a check, because the theme has no green. The menu bar at rest shows the logo in one colour (`Resources/Brand/menu-bar.svg`, or drawn from `Logo` with a gap at the water), as a template image.

**3. Bar, approval, setup, settings, history** by the table. Setup is a plain `background` with the logo; the coloured tiles behind its symbols become `accent` with `accentForeground`. The signs in the settings sidebar lose their coloured squares. Grouped forms: `.scrollContentBackground(.hidden)` and our own ground. Check native pickers, switches and text selection in both modes; `.tint` is `primary`.

**4. Light and dark.** A picker "Appearance: System, Light, Dark" as the first row of Settings > General. Apply it with `NSApp.appearance = nil | .aqua | .darkAqua` at launch, before the first window, and whenever the preference changes. Everything has to follow at once, also open windows, CALayers (they keep a `cgColor`: resolve again on `viewDidChangeEffectiveAppearance`) and the ring.

**5. Words.** The system font only (SF Pro; `.system(size:)`, `NSFont.systemFont`), never a named font. Whole sizes, one scale in `Look`, used everywhere, overlay included:

| Use | Size / line | Weight |
|---|---|---|
| Setup title | 22 / 28 | semibold |
| Heading, question | 17 / 22 | semibold |
| The result of a task, bubbles | 14 / 20 | regular |
| Body, state title | 13 / 18 | regular, semibold |
| Second line, steps that were done | 12 / 16 | regular, medium |
| Footer, key hints | 11 / 14, `monospacedDigit` | regular |

Nothing below 11. The ending shows the result at 14 pt and, under a line, the steps that were done, newest last, from `ActionHistory` (already in words for a person), at most five and then "and 3 more". In the overlay a bubble or label whose colour nobody chose uses `popover` or `primary` and their inks; a colour the person asked for still wins, so "nobody chose" has to be told apart from `.blue`.

**6. The pointer.** Flat `ring` fill, white rim, soft shadow, same in both modes. Three snaps to take out of `AgentCursor`, found by reading it:
- `breathe(false)` removes the running animation, so the halo jumps from wherever it is to 0.35. Fade from `presentation()?.opacity`.
- `play` removes a running press, so the arrow's size jumps back to 1 when the next step comes early. Start from the presentation's scale.
- Waiting dims the whole layer to 0.45 while the halo stops in the same moment. Let both take the same 0.2 s.

Then look at it: a recording of a long way, a short hop, a redirect halfway and three presses in a row. If the last bit of the way feels slow, change `settling` or the numbers in `Glide.duration`, not the overlay alone: the driver waits for the same time. Reduce Motion keeps working as it does.

**7. Icon.** `make-app.sh` already copies the new `.icns`. Delete `scripts/make-icon.sh` and the stage's `icon` command: they would write the old way over it. Look at the icon in Finder, in the permission lists of System Settings and in the About box, in light and dark. Optional, only if Xcode 26 is on that Mac: an Icon Composer icon from `Resources/Brand/layers/`.

**8. Finish.** Replace the pictures in `docs/screens/`, update `README.md`, `plan/handoffs/UI.md` and this file.

## Accepted when
- `grep -rnE 'Gradient|\.gradient|Color\.(blue|pink|orange|green|indigo|gray|red)|systemBlue' Sources/OpenDiveApp` finds only the halo. Look by eye for the short forms (`.pink`, `.red`) as well.
- Pictures of every state of the bar and every window, light and dark, lie beside `docs/design/theme.png` and look like its family. A pixel in the middle of a flat area equals the theme's hex (±2, sRGB).
- Changing Appearance while the bar, a question and settings are open changes all three at once, and it is still so after a restart.
- No dropped frame in the way of the pointer, and no jump of halo, size or lean between two frames.
- Linux and Mac tests pass, and the gate is no worse: the calmer pointer costs up to 0.16 s a step, so measure the median.

## "Always allow"
The user asked again to give the app full "always allow" permission. Read together with their earlier go-ahead for their Daytona Mac, this means: on **that** Mac the app may have every macOS permission, and "Always Allow" may be used in the app's own questions during tests. It is **not** a reason to take the question before sending, paying or erasing out of the app that people install (ADR-0006), nor to change its limits. The user has since asked for a setting that never asks: ADR-0006, amendment, and board #94 and #95. It is off until a person turns it on.

## Keeping the context small
This file is the memory of this work: tick a step here, with its commit, as soon as it is done, so that nothing is lost when the conversation is compacted.
- Read only the files a step names, and only the parts needed. Pipe long output into a file and read its end.
- Look at one contact sheet instead of twenty pictures.
- One step, its tests, one commit, one push. Then the next.

## Progress
- [x] Foundation: colours, logo, preference, glide
- [x] 1 Look, 2 States, 3 Windows: acae5f4, 9f5b79d · [x] 4 Light and dark, 5 Words, 6 Pointer: 9f5b79d · [x] tests for the exact colours and for jumps of the pointer: 57aa7d5
- [x] 7 Icon: seen in Finder, and as the logo in the bar's menu. Not looked at: the permission lists of System Settings, the About box, an Icon Composer icon
- [x] 8 Finish: full Mac run 735 of 739. Two tests asked for the wrong thing and were corrected, two that measure time passed when run again. With "Never ask me" (46fa4e1, clean build) 744 of 747: two measure time and passed when run again, one was covered by a folder an earlier test had opened (`mac-tests.sh` now clears the screen in between). Board #96 and #97 are what stays unexplained. Real tasks with DeepSeek V4.1 Flash (Vercel) 6 of 6 (Calculator 11 to 24 s, form 9 to 17 s). The gate's median step was not measured again

## Notes from the session that does it
- The Daytona Mac is the user's `mac-max`; its id is with the user and in the lead's conversation, not here. Its password is not known. `scripts/make-identity.sh` has run there. Our app can be started as a child of `~/od/OpenDiveTests.app`, and then has all permissions.
- Look at the screen before believing a red test: a person at the Mac, windows from an earlier run and a notification have each cost hours.
- Pictures: `scripts/pictures.sh <folder>` for the bar, `WindowPictures` and `OverlayPictures` for the rest, `aFilmOfThePointer` for the pointer.
- Open besides the theme: sorting in Finder 5 of 7 (`plan/README.md`), no real microphone yet (`plan/handoffs/P3-A.md`), nobody has reviewed this phase.
- Grouped forms, menus, switches and steppers are our own (`Settings/Rows.swift`), because macOS draws its own in greys that cannot be changed. The six numbers of `Font` in `Look.swift` are the whole scale.
- A mark or bubble whose colour nobody chose has `color == nil` since then (`Mark`, `SessionState`, `MarkTracker`).
- Compare colours as drawn. Converting a screenshot out of the profile of the virtual display adds up to 13 of 255.
- Seen in the real app: Dark applies at once to open windows and is still there after a restart.
