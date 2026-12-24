# ADR-0009: Deeper contracts before five agents build on them

**Status:** Accepted, 2026-12-24 · **Evidence:** a review of `OpenDiveCore` against the Phase 1 requirements

## Context
The foundation worked, but its interfaces would have forced Phase 1 tasks to reach around them:

| Gap | What would have gone wrong |
|---|---|
| History held only our view of a reply | Claude 5.6 rejects a conversation whose signed reasoning was altered, and call IDs were lost |
| No way for a model to ask for another look, or for an adapter to refuse a bad request | Both looked like a model doing nothing |
| The policy saw only the screen | It could not tell a recipient the user named from one a page injected |
| Approval was yes or no | Voice could have approved a payment |
| One Mac file both saw and acted | Two agents editing the same file |

## Decision
- **Adapters are pure functions from history to a request.** `ModelEvent.turn` stores the provider's own reply, opaque to everything else, so a task survives reconnects and can change model midway.
- **`TaskContext` carries the person's words to the policy.** Nothing else grants authority.
- **Approval is bound to `RiskAssessment.details`** and says how it was given. Only a click or Touch ID counts for the physical tier.
- **`Perception` sees and `MacDesktop` acts**, on separate queues, so a slow read cannot delay a stop.
- **`Fingerprint` proves effects that accessibility misses.** Changes on the clicked control itself, or where something was already moving, do not count.
- **`DriverConformance` is one suite** for the fake, the Mac and remote desktops. Two real drivers make it a real seam.

## Consequences
- An interrupted action is reported as `interrupted`, because some of it may have happened.
- A spending cap treats an unknown price as over the cap.
- Every driver needs the conformance window: `Fixtures/Mac/Conformance.swift` on the Mac, a web page elsewhere.
