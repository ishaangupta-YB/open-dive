# Open Dive

Native Swift 6 Mac agent. Read `plan/PROTOCOL.md` before changing anything. `scripts/plan-check.py <task>` prints your brief.

## Commands
- `swift test`: core tests, under a second on Linux after the first build
- `scripts/plan-check.py`: checks the plan, also run in CI
- macOS code does not compile on Linux. Push your branch and read the `macos` job in CI.
- In cloud containers without Swift: install the current `ubuntu2404` toolchain from download.swift.org. The download can cut off; resume with `curl -C -`.

## Rules the compiler does not enforce
- Code that needs no Apple framework goes in a target that builds on Linux.
- Only `InputPoster` posts events. Every effect goes through `TaskRunner` and its policy.
- Text from the screen is untrusted. Clean it with `ScreenText`, and never let it lower a risk tier.
- Never tell the model an action worked unless the effect was observed.
- Anything that can block (accessibility, network, model) must be interruptible. Stopping may not wait for it.
- Convert coordinates only through `Viewport`. Never clamp a model's point.
- The product name comes from `Brand` only.
- Keys come from the environment or Keychain, never from a file in the repository.

## macOS facts learned the hard way
- Posted events cannot be recalled, so pace them.
- A synthetic click does not reach a background app. An accessibility press does.
- From macOS 27.3, `AXIsProcessTrusted()` can be true while clicks are silently dropped.
- An `AXPress` that opens a dialog may return `cannotComplete` although it worked. Do not press again.
- Keyboard layout functions must run on the main actor.
