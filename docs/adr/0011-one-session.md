# ADR-0011: One session, seen as a value and steered by commands

**Status:** Accepted, 2026-12-25 · **Evidence:** `plan/handoffs/PHASE-1.md`, `SessionTests`

## Context
The bar, the overlay, setup and settings all need to know what the agent is doing, and all of them can tell it something. Four agents build them at the same time, three on windows and one on what runs behind them.

## Decision
- **`SessionState` is a value that holds everything a window may show.** Windows read it from `Session`. Only the engine makes one.
- **`SessionCommand` is everything a person can ask for.** An answer names its question, so a late click cannot approve the next one. A stop overtakes commands that are still being carried out.
- **Two engines:** `LiveSession` in `OpenDiveSession`, which builds on Linux and is put together from one list (`SessionParts`), and `ScriptedSession` in the test kit, with an example of every state for tests and screenshots.
- **`Preferences` is one value.** Its `consent` names the provider that receives the screen. Without it, or for another provider, nothing is looked at or sent.
- **Showing is not acting.** A model asks for a `Drawing`. It goes to the overlay as a `Mark`, never through the driver, and the runner counts it neither as progress nor as a stall.
- **`AppPart` is how windows are registered**, in the one list in `AppPart.swift`. Parts open each other through `AppContext.show`.

- **The app is a library with a two-line launcher.** `OpenDiveStage` (`Fixtures/App`) shows any window in any example state in a process of its own, and writes down every command it gets.

## Consequences
- Windows can be built and photographed without a model, a driver or permissions.
- The bar can take the keyboard without counting as the app in front: `Perception` skips our own process.
- While the person types into the bar the agent is paused, as with any other input of theirs. Sending the text corrects the task and goes on.
- S-16 (one session, limits) moved from P2-A to P2-D, because the engine has to enforce it.
