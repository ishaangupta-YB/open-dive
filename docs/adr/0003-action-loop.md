# ADR-0003: One gate, a re-check before every action, and no unproven success

**Status:** Accepted, implemented in `TaskRunner.swift` · **Evidence:** research/notes/02, 03, 09

## Context
The audited apps click on screens up to 1.5 s old, report success once an event is posted, and cannot always stop at once. In a cited study, swapping windows between screenshot and click succeeded every time without a re-check, and never with one.

## Decision
For every action, including each one in a batch: observe again, find the same target or give up, ask the policy, ask the person if needed, re-check, act, then wait for a visible effect.

- An outcome is `verified`, `unverified`, `refused` or `failed`. The model is never told an unverified action worked, and cannot finish on one.
- A turn runs in its own cancellable task. Stop, takeover and spoken corrections all cancel it. (ADR-0012: words that only add something no longer do.) The history is kept.
- Approval covers the exact content shown. If the screen changes while waiting, the action is dropped. No answer means no.
- The model sees an append-only history, which keeps provider caches warm.

## Consequences
- Two or more extra element reads per action (about 35 ms each on CI). P1-A reduces this with change notifications.
- Apps that change nothing visible to accessibility report `unverified`. P1-B adds a pixel comparison around the target.
