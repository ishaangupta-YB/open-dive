# Open Dive

Native Swift 6 Mac agent. Read `plan/PROTOCOL.md` before changing anything. `scripts/plan-check.py <task>` prints your brief.

## Commands
- `scripts/test.sh [filter]`: all tests that run on Linux, about 20 seconds after the first build. The suites run side by side; the one that measures stops runs alone
- `scripts/plan-check.py`: checks the plan, also run in CI
- macOS code does not compile on Linux. On a Mac run `scripts/mac-tests.sh <filter>` (`.` for all) from a Terminal window that has Accessibility and Screen Recording. `scripts/mac.py` does the same on a Daytona Mac that the user has named; there is none at present. GitHub's macOS minutes cost the user money: do not use them.
- Where the work stands: `plan/handoffs/DEVIN.md`.
- First thing in a new clone: `scripts/identity.sh`. Every commit is the user's, without `Co-Authored-By` or session lines.
- In cloud containers without Swift: install the current `ubuntu2404` toolchain from download.swift.org. The download can cut off; resume with `curl -C -`.

## Rules the compiler does not enforce
- Code that needs no Apple framework goes in a target that builds on Linux.
- Only `InputPoster` posts events. Every effect goes through `TaskRunner` and its policy.
- Text from the screen is untrusted. Clean it with `ScreenText`, and never let it lower a risk tier.
- Never tell the model an action worked unless the effect was observed.
- Anything that can block (accessibility, network, model) must be interruptible. Stopping may not wait for it.
- `Proof` is the only rule for whether a target is still the same. Drivers look; they do not decide.
- Convert coordinates only through `Viewport`. Never clamp a model's point.
- The product name comes from `Brand` only.
- Keys come from the environment or Keychain, never from a file in the repository.

## macOS facts learned the hard way
- Posted events cannot be recalled, so pace them.
- A synthetic click does not reach a background app. An accessibility press does.
- From macOS 27.3, `AXIsProcessTrusted()` can be true while clicks are silently dropped.
- An `AXPress` that opens a dialog may return `cannotComplete` although it worked. Do not press again.
- The first screenshot raises a question of its own ("bypass the private window picker"), after both permissions are granted. It covers the middle of the screen until answered.
- ScreenCaptureKit's "nothing changed" is only true as of the time it gives, and a single picture can be half a second old. Never start a second capture while the first has not answered: each start can add a permission box.
- An app reopened while it is still quitting makes macOS put up a box ("is not open anymore") that covers the middle of the screen.
- ⌘A in a web page selects a little later than the keys are sent. Wait for the selection before Delete.
- A key listener that macOS hands out may never hear anything, and no error says so. Ask for the state of the key as well, and of the key itself: the flag of fn stays set after an arrow key that a program sent.
- A text put into Chrome's address bar through accessibility does not count as typed: Return does nothing. Use keys there.
- What covers private windows must not cover our overlay. It lies over the whole screen, and the model then sees nothing but grey.
- After every update of an app that Apple does not know, macOS asks for the Keychain password before it hands out a key, and whoever reads it waits.
- An app in the Dock gets a bare menu from macOS. Without our own there is no ⌘V.
- macOS ends a program that asks for the microphone when the app that started it has no text for that question.
- Keyboard layout functions must run on the main actor.
- Swift 6.4 leaves objects stale when a type inside a used type grows. `Package.swift` switches that off (`-disable-incremental-imports`). The compiler on the test Mac ignores that option as obsolete and only warns, so there it protects nothing: after a change to a type in Core, `rm -rf .build` before believing a test or a crash. A crash in `swift_retain` after a new field means it is back: `rm -rf .build`. After a removed enum case two equal values were "not equal" in spite of the switch, so `make-dmg.sh` always compiles everything, and so does a whole run of the tests on the Mac. The stage that "never said ready" and is gone at once is this too: look for a crash report.
- Swift 6.4 gives two closures in one `static let a = …, b = …` of a type (or two stored properties on one line) the same body. One declaration each.
- A switch in System Settings belongs to one signature. After an ad hoc rebuild it stays on and does nothing: remove it with the minus, or sign with `scripts/make-identity.sh`.
- After hours of tests the graphics driver of a rented Mac can hang: programs then stop at `IOServiceOpen` while they make their first window, and tests say "never said ready". It goes away by itself. Such a run counts for nothing.
- A person at the Mac's screen spoils every test that uses the mouse. When clicks go missing, look whether somebody is there.
- Chrome answers "what lies at this place" from memory, fills in the names of a page's menu late, and closes that menu without a choice when pressed too soon. Look again instead of asking the place.
- A list that scrolls inside a page still names all its entries, at places where something else is drawn.
- A pink petal in the Photos widget on the desktop has the colour by which our tests know a leak. Hide the widgets on a test Mac.
