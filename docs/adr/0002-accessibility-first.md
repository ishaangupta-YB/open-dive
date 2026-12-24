# ADR-0002: Accessibility tree first, screenshot always available, pixels last

**Status:** Accepted, 2026-12-24 · **Evidence:** research/notes/02, 03, 05, 07; research/spikes.md

## Context
Freefall guesses pixels by default. Opensky presses through accessibility. Reported full accessibility support exists in only about a third of Mac apps, so neither source is enough alone.

## Decision
1. Every model turn gets the element list **and** a screenshot. Actions name an element when one exists.
2. Clicks use the accessibility press. Synthetic clicks are the fallback. Measured on macOS 26: a press and keystrokes reach a background app; a synthetic click does not.
3. A small grounding model is added only for targets with no element, and only if it proves its worth (P4-B).
4. Coordinate spaces are separate Swift types, converted in one place. A model point outside the image is an error and is never clamped.

## Two modes, because of macOS 27.3
27.3 lets people allow control of chosen apps only. `AXIsProcessTrusted()` still says yes, while clicks elsewhere vanish silently.
- **Full:** real cursor, all input, takeover monitor.
- **Scoped:** chosen apps, accessibility actions and per-process text only. No event tap, which can slow the whole Mac under a limited grant.

## Consequences
- Element reads run several times per action, so their speed is a tracked metric. Batching measured 3x faster.
- The private SkyLight route to background clicks is not used. macOS 27 already broke it once.
- The scoped-mode behaviour comes from third-party tests on a beta. It must be confirmed on a 27.3 Mac.
