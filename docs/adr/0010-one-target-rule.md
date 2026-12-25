# ADR-0010: One rule for "is this still the same control?"

**Status:** Accepted, 2026-12-25 · **Evidence:** the wrong-target bugs of Phase 1 (`plan/handoffs/P1-B.md`, `P1-E.md`), `ProofTests`, `DaytonaTests`

## Context
Between a look and an action the screen changes. Three modules decided separately whether the target was still the one meant: the runner, the Mac driver and the Linux helper. They differed in small ways, and most wrong-target bugs of Phase 1 came from that. Two were still open in the Linux helper: it pressed a button whose row had come to say something else, and sent keys to whatever field had the focus by then.

## Decision
- **`Proof` in `OpenDiveCore` is the only rule.** It lists what must still be true of a target: role, label, enabled, not a password field, for a coordinate also the place, and for a look-alike or a coordinate also what stands in the same row.
- **The runner and the drivers build it from the same snapshot.** A driver only looks and reports; it decides nothing. The Linux helper is sent the facts and compares them.
- **Keys and typing without a target carry the element that had the focus.**
- **A refusal names its cause**: which app and window covers the spot, and where. "macOS did not answer" is a different message from "covered".

## Consequences
- A new driver supplies what it sees now and gets the rule for free.
- An element may move and still be the same. A coordinate may not.
- What macOS does between our last look and the event stays outside the rule (0.15 to 0.22 ms plus delivery).
