# Open Dive

An open-source Mac agent that sees your screen, takes instructions by voice or text, and does the work. It aims to match what OpenAI's Skydive can do. The name is provisional.

**Status: phase 3B, for testing.** Hold **fn** and say what you need, or press ⌃Space and type. A small sign shows whether it listens, thinks or works, and what it says stands in a corner of the screen. It works with a pointer of its own and asks before what matters (sending, paying, deleting and the like). The slowest of three stop tests on a Mac under full CPU load took 2.3 s; a stop is not guaranteed to be instant. In Settings > Control you can have it ask more, or never; a page or email that fools the model could then send or pay too. The Mac itself turns speech into text, and the sound does not leave it unless you choose a service. Voice is tested with a pretended microphone and not yet with a real one. Test builds are not notarised. See the [build plan](plan/README.md).

![The small sign while somebody speaks, and the bar](docs/screens/voice.gif)

![The sign in each state, and what the agent says](docs/screens/voice.png)

![The command bar in light and dark](docs/screens/bar.png)

![Home, History, the six pages of Settings and setup, in light and dark](docs/screens/setup-and-settings.png)

## Try it

Core tests run on Linux or macOS with Swift 6.2 or later:

```bash
swift test
```

OpenRouter, Vercel AI Gateway and Sandbase have been tested with live requests. Adapters for direct API keys from OpenAI, Anthropic, Google, DeepSeek, Groq and Vultr are available but not verified by us. Check your provider's pricing before running tasks.

Local adapters for Ollama, LM Studio and llama.cpp are available. Ollama accepted the request format on the virtual Mac, but the model crashed on virtual graphics and timed out on CPU. Local tasks remain unverified; the offline benchmark is future work.

### Sign in with ChatGPT

Build 819 passed sign-in and a synthetic model connection test on the owner's Mac. Screen-driven tasks and the Chrome sign-in chooser in newer source builds still need testing.

Choose **Settings → AI → OpenAI, on your ChatGPT plan**, then **Continue with ChatGPT**. Requests count toward your plan. The app never falls back to a paid API key.

If Safari’s HTTPS-Only mode blocks the return to `127.0.0.1`, cancel the attempt in the app. Choose **Google Chrome** under **Sign-in browser** and try again. This leaves your default browser and Safari settings alone. The browser returns to a temporary listener on this Mac. Keep the return address private.

Use **Refresh models** to reload the [models listed for your account](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference). If the list cannot load, the app labels its built-in suggestions. To enter a model ID such as `gpt-6.3-astra`, choose **Another model…**. **Test this model** sends a short prompt and a generated test image and uses plan allowance.

### Build and package on macOS

Use an Apple Silicon Mac with macOS 15 or later and Xcode 26. The build defaults to ad hoc signing if no signing identity is available. Optionally run `./scripts/make-identity.sh` once to use a persistent local signing identity and keep the app's permissions between builds.

```bash
./scripts/make-app.sh
open "dist/Open Dive.app"
```

The app bundle is `dist/Open Dive.app`. To make a disk image, start with a clean working tree. Live tests can leave an untracked `pictures/` directory; move it outside the checkout before packaging. The dirty-tree guard runs before the version check.

```bash
./scripts/make-dmg.sh
```

If `RELEASES` lists the version for a different commit, `make-dmg.sh` refuses it. Raise `VERSION` for a new build you plan to share and add it to `RELEASES` after sharing. The same commit can be rebuilt, and `hdiutil -ov` overwrites an existing output image.

### Run macOS live tests

Run from a Terminal window on the Mac desktop, not a background shell. In System Settings → Privacy & Security, grant Terminal Accessibility and Screen & System Audio Recording, then reopen Terminal. Click **Allow** on the first prompt to bypass the private window picker. The tests take over the mouse and keyboard.

```bash
./scripts/mac-tests.sh .
```

`.` selects the default enabled suites. Chrome, loopback audio and live model suites still require `OPENDIVE_CHROME`, `OPENDIVE_LOOPBACK` and `LIVE_MODELS`, respectively. Pass `full`, `mutate` or `package` explicitly for acceptance run counts, mutation tests or a packaged-app launch check.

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
