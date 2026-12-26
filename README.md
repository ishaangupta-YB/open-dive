# Open Dive

An open-source Mac agent that sees your screen, takes instructions by voice or text, and does the work. Use it with your own API key or a local model. It aims to match what OpenAI's Skydive can do. The name is provisional.

**Status: Phase 2 of 5, for testing.** There is a command bar, an agent cursor, setup and settings. It carries out typed instructions on a Mac, asks before risky steps and stops at once. It is not signed by Apple, there is no voice yet, and the last measurements of Phase 2 are open. See the [build plan](plan/README.md).

## Try it

Core tests run on Linux or macOS with Swift 6.2 or later:

```bash
swift test
```

On a Mac with Xcode 26, build the app, or a disk image with it:

```bash
./scripts/make-app.sh
```

```bash
./scripts/make-dmg.sh
```

The live tests take over the mouse and keyboard, and need Accessibility and Screen Recording permission. `.` stands for all of them:

```bash
./scripts/mac-tests.sh .
```

`scripts/mac.py` runs the same on a rented Mac.

## Where things are

| | |
|---|---|
| `Sources/OpenDiveCore` | Contracts, agent loop, safety policy. No Apple frameworks |
| `Sources/OpenDiveModels` | OpenAI, Anthropic, Gemini and OpenAI-compatible adapters, keys, prices |
| `Sources/OpenDiveEval`, `OpenDiveRemote` | 63 tasks checked by code, run on Daytona desktops: [`eval/`](eval/README.md) |
| `Sources/OpenDiveMac` | Accessibility, capture, input, takeover |
| `Sources/OpenDiveApp` | Menu bar app: bar, approvals, overlay, setup, settings |
| `Sources/OpenDiveSession` | One session behind all windows: tasks, history, instant commands |
| `Sources/OpenDiveVoice` | When a spoken sentence is over and what it causes. The microphone and Apple's transcription are in `OpenDiveMac/Voice` |
| `Sources/OpenDiveTestKit` | In-memory desktop and scripted model |
| [`research/`](research/README.md) | What Skydive does, the alternatives, models, voice, macOS, safety |
| [`docs/adr/`](docs/adr) | Decisions and why |
| [`plan/`](plan/README.md) | Phases, tasks, message board, handoffs |

Apache-2.0. Not affiliated with OpenAI.
