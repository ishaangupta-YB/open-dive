# Open Dive

An open-source Mac agent that sees your screen, takes instructions by voice or text, and does the work. Use it with your own API key or a local model. It aims to match what OpenAI's Skydive can do. The name is provisional.

**Status: Phase 3 of 5, for testing.** There is a command bar, a pointer of the agent's own, setup and settings. It carries out typed instructions on a Mac, asks before risky steps and stops at once. You can switch the questions off in Settings > Limits; a page or email that fools the model could then send or pay too. Voice has begun: speech becomes text on the Mac itself, tried so far with recorded speech and not with a microphone. It is not signed by Apple. See the [build plan](plan/README.md).

![The command bar in light and dark](docs/screens/bar.png)

## Try it

Core tests run on Linux or macOS with Swift 6.2 or later:

```bash
swift test
```

It works with a key for OpenRouter, Vercel AI Gateway, Sandbase, OpenAI, Anthropic, Google, DeepSeek, Groq or Vultr, or with Ollama, LM Studio or llama.cpp on the same Mac. Settings says which of them we have tried. Vercel gives every account a few dollars a month, which is enough to begin with DeepSeek V4.1 Flash for nothing.

On a Mac with Xcode 26, build the app, or a disk image with it. Run the first line once, or macOS forgets the app's permissions with every new build:

```bash
./scripts/make-identity.sh
```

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
| `Sources/OpenDiveVoice` | When a spoken sentence is over and what follows from it. No Apple frameworks |
| `Sources/OpenDiveApp` | Menu bar app: bar, approvals, overlay, setup, settings |
| `Sources/OpenDiveSession` | One session behind all windows: tasks, history, instant commands |
| `Sources/OpenDiveVoice` | When a spoken sentence is over and what it causes. The microphone and Apple's transcription are in `OpenDiveMac/Voice` |
| `Sources/OpenDiveTestKit` | In-memory desktop and scripted model |
| [`research/`](research/README.md) | What Skydive does, the alternatives, models, voice, macOS, safety |
| [`docs/adr/`](docs/adr) | Decisions and why |
| [`plan/`](plan/README.md) | Phases, tasks, message board, handoffs |

Apache-2.0. Not affiliated with OpenAI.
