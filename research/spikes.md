# What we measured ourselves

All on 2026-12-24. Speeds from hosted runners are pessimistic: they are virtual machines without a Neural Engine.

## Real macOS in CI (GitHub `macos-26`: macOS 26.7.3, M2 Pro VM, 1024×768 at 1x)

Accessibility, Screen Recording, event posting and microphone access are already granted to jobs.

| Question | Result |
|---|---|
| Screenshot, repeated | 12 ms median, first one 190–260 ms |
| Accessibility tree, 334 nodes | 34–39 ms batched, 120–128 ms one attribute at a time |
| Type `Héllo ✈️` and read it back | Exact |
| Tell our events from others | Yes, 26 of 26 tagged |
| Press a button in a **background** app through accessibility | Works, front app unchanged |
| Send a key to a background app | Works |
| Send a **click** to a background app with public API | **Does not work** |
| Keep our overlay out of screenshots | Works |
| Apple speech or language models | Not available on the runner |
| Create a second virtual display | Works; 2x scale not confirmed |

Code: `spikes/macos-runner/`. The live tests in `Tests/OpenDiveMacTests` now cover most of it.

## The product's own driver, same machine

| | Median |
|---|---|
| `observe(.elements)`, TextEdit window | 3–5 ms |
| `observe(.full)`, with screenshot | 25–32 ms |

**Bug found this way:** 20,000 typed characters were queued faster than the app could show them, and all arrived after a stop. Typing is now paced: 113 characters on screen when stopped, 113 a second and a half later.

## Speech: Parakeet Unified EN 0.6B, streaming, int8

100 files of LibriSpeech test-other, the harder set. FluidAudio `7e73ea3`:
`fluidaudiocli unified-benchmark --subset test-other --max-files 100 --mode streaming --context <c>`

| Latency setting | Word error rate | Speed without Neural Engine |
|---|---|---|
| 320 ms (`70,2,2`) | 3.85% | 1.8× real time |
| 640 ms (`70,7,1`) | 3.48% | 5.8× real time |

Limits: read audiobook speech from a few speakers, not spoken commands with app names, noise or accents. P3-D covers those.

## Agent loop

6,000 stops at random moments, 5,775 of them mid-task: nothing was posted after `stop()` returned. Removing the cancel makes the same test fail in 197 of 200 runs.

## Sandboxes

| | Daytona Linux | E2B Desktop |
|---|---|---|
| Create | 1.4 s, plus 2.4 s to start the desktop | 5.9 s |
| Screenshot, from our container | 93 ms median | 370 ms median |
| Mouse move | 79 ms | 112 ms |
| Accessibility tree, press and set value | Yes | Not in the SDK we used |

- Daytona's GPU sandbox needs credits this account does not have.
- Daytona Macs exist through API v2. The cheapest is $32.39 per prepaid day (M4, 16 GB); the region we checked had none free. None was bought.
