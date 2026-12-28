# Open Dive

An open-source Mac agent that sees your screen, takes instructions by voice or text, and does the work. Use it with your ChatGPT plan, your own API key or a local model. It aims to match what OpenAI's Skydive can do. The name is provisional.

**Status: phase 3 of 5, for testing.** Hold **fn** and say what you need, or press ⌃Space and type. A small sign shows whether it listens, thinks or works, and what it says stands in a corner of the screen. It works with a pointer of its own, asks before what matters (sending, paying, deleting and the like) and stops at once. In Settings > Control you can have it ask more, or never; a page or email that fools the model could then send or pay too. The Mac itself turns speech into text, and the sound does not leave it unless you choose a service. Voice is tested with a pretended microphone and not yet with a real one. The app is not signed by Apple. See the [build plan](plan/README.md).

![The small sign while somebody speaks, and the bar](docs/screens/voice.gif)

![The sign in each state, and what the agent says](docs/screens/voice.png)

![The command bar in light and dark](docs/screens/bar.png)

![Home, History, the six pages of Settings and setup, in light and dark](docs/screens/setup-and-settings.png)

## Try it

Core tests run on Linux or macOS with Swift 6.2 or later:

```bash
swift test
```

It works with a key for OpenRouter, Vercel AI Gateway, Sandbase, OpenAI, Anthropic, Google, DeepSeek, Groq or Vultr, or with Ollama, LM Studio or llama.cpp on the same Mac. Settings says which of them we have tried. Vercel gives every account a few dollars a month, which is enough to begin with DeepSeek V4.1 Flash for nothing.

### Sign in with ChatGPT

Choose **Settings → AI → OpenAI, on your ChatGPT plan**, then **Continue with ChatGPT**. Requests count toward your plan. The app never falls back to a paid API key.

If Safari’s HTTPS-Only mode blocks the return to `127.0.0.1`, cancel the attempt in the app. Choose **Google Chrome** under **Sign-in browser** and try again. This leaves your default browser and Safari settings alone. The browser returns to a temporary listener on this Mac. Keep the return address private.

Use **Refresh models** to reload the [models listed for your account](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference). If the list cannot load, the app labels its built-in suggestions. To enter a model ID such as `gpt-6.3-astra`, choose **Another model…**. **Test this model** sends a short prompt and a generated test image and uses plan allowance.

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

Every build has a number that only grows, and `make-dmg.sh` refuses a version that another commit already has. Before a new `.dmg` raise `VERSION`; after giving it to somebody add its line to `RELEASES`.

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
| `Sources/OpenDiveVoice` | When a spoken sentence is over and what it causes, and the voice service. The microphone and Apple's transcription are in `OpenDiveMac/Voice` |
| `Sources/OpenDiveTestKit` | In-memory desktop and scripted model |
| [`research/`](research/README.md) | What Skydive does, the alternatives, models, voice, macOS, safety |
| [`docs/adr/`](docs/adr) | Decisions and why |
| [`plan/`](plan/README.md) | Phases, tasks, message board, handoffs |

Apache-2.0. Not affiliated with OpenAI.
