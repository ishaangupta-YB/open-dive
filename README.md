# Open Dive

An open-source Mac agent that sees your screen, takes instructions by voice or text, and does the work. Use it with your own API key or a local model. It aims to match what OpenAI's Skydive can do. The name is provisional.

**Status: foundation.** The agent loop and the macOS driver work and are tested on real macOS. There is no model, voice or usable interface yet. See the [build plan](plan/README.md).

## Try it

Core tests run on Linux or macOS with Swift 6.2 or later:

```bash
swift test
```

On a Mac, build the app shell:

```bash
./scripts/make-app.sh
```

The live tests take over the mouse and keyboard, and need Accessibility and Screen Recording permission:

```bash
OPENDIVE_LIVE_DESKTOP=1 swift test --filter OpenDiveMacTests
```

## Where things are

| | |
|---|---|
| `Sources/OpenDiveCore` | Contracts, agent loop, safety policy. No Apple frameworks |
| `Sources/OpenDiveMac` | Accessibility, capture, input, takeover |
| `Sources/OpenDiveApp` | Menu bar app |
| `Sources/OpenDiveTestKit` | In-memory desktop and scripted model |
| [`research/`](research/README.md) | What Skydive does, the alternatives, models, voice, macOS, safety |
| [`docs/adr/`](docs/adr) | Decisions and why |
| [`plan/`](plan/README.md) | Phases, tasks, message board, handoffs |

Apache-2.0. Not affiliated with OpenAI.
