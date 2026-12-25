# ADR-0007: Test macOS on a real Mac, everything else on Linux

**Status:** Accepted; since 2026-12-25 the Mac tests run on a Daytona Mac · **Evidence:** research/spikes.md, research/notes/08

| Where | What | Cost |
|---|---|---|
| Linux container | Core logic, policy, adapters against recordings, property tests | free |
| Daytona Linux desktop | Whole loop with live models through its accessibility API, in parallel | credits |
| E2B (key: `SANDBOX_KEY`) | Not used so far. Extra parallel runs. No accessibility API used so far, 4x slower screenshots | credits |
| Daytona Mac, `scripts/mac.py` | Accessibility, capture, input, takeover, packaging, the permission questions, on a live desktop. Later the soak | from $32.39 per prepaid day, the user sets it up |
| GitHub `macos-26` | The same without the permission questions. Only when the user asks | $0.062/min, or free if the repository is public |
| Physical Mac | What nothing else can show | the user |

**Only a physical Mac can verify:** 27.3 per-app access, microphone and echo, Bluetooth, Touch ID, notch, mixed displays, sleep, on-device Apple speech, and honest latency.

## What "no bugs" means here
It cannot be proven, so we state what we can: a release needs zero failures in at least 299 trials of each safety property, which bounds the failure rate below 1% with 95% confidence.
