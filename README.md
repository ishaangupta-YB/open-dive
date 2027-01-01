# Open Dive

An open-source Mac agent that sees your screen, takes instructions by voice or text, and does the work. It aims to match what OpenAI's Skydive can do. The name is provisional.

**Status: phase 3B, a test version.** The source is public so that anyone can build it and try it. You can [download a test build](https://github.com/ishaangupta-YB/open-dive/releases/latest) or build the app yourself on a Mac. Neither is notarised by Apple. Expect rough edges, and read [What is not tested](#what-is-not-tested) before you rely on it.

<!-- The demo video goes here. -->

![The sign in each state, and what the agent says](docs/screens/voice.png)

## What it does

- Hold **fn** and say what you need, or press **⌃Space** and type. A small sign shows whether it listens, thinks or works, and what it says stands in a corner of the screen.
- It works with a pointer of its own, through the Mac's accessibility interface first and the mouse and keyboard second.
- It asks before what matters: sending, paying, deleting and the like. In **Settings → Control** you can have it ask more, or never; with "never", a page or email that fools the model could send or pay too.
- Press **Escape twice** to stop. The slowest of three stop tests on a Mac under full CPU load took 2.3 s; a stop is not guaranteed to be instant.
- The Mac itself turns speech into text, and the sound does not leave it unless you choose a service.
- You bring the model: a key of a provider, your ChatGPT plan, or a model that runs on your Mac.

## What leaves your Mac

While a task runs, pictures of your screen, the text of the window in front and what you asked for go to the model provider you chose, which passes them to the company that runs the model. The setup screen says this before you agree, and you can withdraw your consent in Settings. Use it only with a provider you trust with what is on your screen. Keys are kept in the macOS Keychain, never in a file.

## Try it

You need an Apple Silicon Mac with macOS 15 or later.

### Download

1. Download `Open-Dive-<version>.dmg` from the [latest release](https://github.com/ishaangupta-YB/open-dive/releases/latest).
2. Open it and drag **Open Dive** onto **Applications**.
3. Open **Open Dive** from Applications. The build is not notarised, so macOS refuses the first time: click **Done**, go to System Settings → Privacy & Security, scroll to **Open Anyway** next to "Open Dive", and confirm with your password.

The download is signed ad hoc. After you replace it with a newer download, a permission switch in System Settings can stay on and do nothing: remove Open Dive from the list with the minus and add it again.

### Build from source

This also needs Xcode 26.

```bash
git clone https://github.com/ishaangupta-YB/open-dive.git
cd open-dive
./scripts/make-app.sh
open "dist/Open Dive.app"
```

### First launch

1. Setup asks for **Accessibility** and **Screen Recording**, and for the **Microphone** if you want to speak. Grant them in System Settings → Privacy & Security.
2. macOS may ask once more about bypassing the private window picker. Allow it: the box covers the middle of the screen until it is answered.
3. In **Settings → AI** choose a provider and a model, and enter your key or sign in.

The build defaults to ad hoc signing if no signing identity is available. macOS ties permissions to the signature, so after an ad hoc rebuild a switch in System Settings can stay on and do nothing: remove Open Dive from the list with the minus and add it again. Optionally run `./scripts/make-identity.sh` once to use a persistent local signing identity and keep the app's permissions between builds.

### Models

OpenRouter, Vercel AI Gateway and Sandbase have been tested with live requests. Adapters for direct API keys from OpenAI, Anthropic, Google, DeepSeek, Groq and Vultr are available but not verified by us. Most models cost money for each task: check your provider's pricing before running tasks.

Local adapters for Ollama, LM Studio and llama.cpp are available. Ollama accepted the request format on the virtual Mac, but the model crashed on virtual graphics and timed out on CPU. Local tasks remain unverified; the offline benchmark is future work.

### Sign in with ChatGPT

Build 819 passed sign-in and a synthetic model connection test on the owner's Mac. Screen-driven tasks and the Chrome sign-in chooser in newer source builds still need testing.

Choose **Settings → AI → OpenAI, on your ChatGPT plan**, then **Continue with ChatGPT**. Requests count toward your plan. The app never falls back to a paid API key.

If Safari’s HTTPS-Only mode blocks the return to `127.0.0.1`, cancel the attempt in the app. Choose **Google Chrome** under **Sign-in browser** and try again. This leaves your default browser and Safari settings alone. The browser returns to a temporary listener on this Mac. Keep the return address private.

Use **Refresh models** to reload the [models listed for your account](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference). If the list cannot load, the app labels its built-in suggestions. To enter a model ID such as `gpt-6.3-astra`, choose **Another model…**. **Test this model** sends a short prompt and a generated test image and uses plan allowance.

### Package a disk image

Start with a clean working tree. The dirty-tree guard runs before the version check.

```bash
./scripts/make-dmg.sh
```

If `RELEASES` lists the version for a different commit, `make-dmg.sh` refuses it. Raise `VERSION` first for a build you plan to share, and add it to `RELEASES`. The same commit can be rebuilt, and `hdiutil -ov` overwrites an existing output image. The image is not notarised: on first opening, macOS needs **Open Anyway** in System Settings → Privacy & Security.

`./scripts/draft-release.sh` uploads the image as a draft release with the GitHub CLI. The owner publishes it; the download links point at the latest published release.

## Tests

The core (agent loop, safety policy, model adapters, session, voice logic) needs no Apple framework and is tested on Linux and macOS with Swift 6.2 or later:

```bash
scripts/test.sh            # Linux: the suites side by side, about 20 seconds after the first build
swift test --no-parallel   # macOS
```

In our last run on a Mac (macOS 26.6.2, Xcode 26.6, Swift 6.3.3), a plain parallel `swift test` had one failing test, and `swift test --no-parallel` passed: 813 passed, 197 skipped. The skipped ones are the live tests below.

### macOS live tests

These drive real windows and take over the mouse and keyboard. Run them from a Terminal window on the Mac desktop, not a background shell. In System Settings → Privacy & Security, grant Terminal Accessibility and Screen & System Audio Recording, then reopen Terminal.

```bash
./scripts/mac-tests.sh .
```

`.` selects the default enabled suites. Chrome, loopback audio and live model suites still require `OPENDIVE_CHROME`, `OPENDIVE_LOOPBACK` and `LIVE_MODELS`, respectively. Pass `full`, `mutate` or `package` explicitly for acceptance run counts, mutation tests or a packaged-app launch check.

**Expect failures on a first run.** On a fresh Mac our last whole run ended with failures. 31 of them came from the macOS prompt about the private window picker, which appears at the first screen capture and covers the middle of the screen: click **Allow** and run again. Three tests still failed when repeated alone, because they assume the test machine: one expects a 2x display and found 1x, one expects a display 1280 points wide and ran on 1600 × 1200, and one expects the password field in front to be Open Dive's own. These are limits of the tests, not yet repaired. Nobody may touch the mouse while the tests run.

## What is not tested

- **Voice with a real microphone, the fn key, a notch and a real loudspeaker.** Voice was tested with a pretended microphone on a rented virtual Mac.
- **Whole tasks with a model on a physical Mac.** The measured task runs are on a web page on a Linux desktop and on a virtual Mac; see [`eval/results/`](eval/results).
- **Direct API keys** of OpenAI, Anthropic, Google, DeepSeek, Groq and Vultr, and **local models**.
- **Screen-driven tasks on a ChatGPT plan**, and its Chrome sign-in chooser.
- **Safari with the newest code.** It was last tested with 0.3.2.
- Known faults are listed in [`plan/handoffs/DEVIN.md`](plan/handoffs/DEVIN.md), what each test build changed in [`docs/notes/`](docs/notes).

## Security

Open Dive can see the screen and control the mouse and keyboard. Please report a vulnerability privately: see [SECURITY.md](SECURITY.md).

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

The pages under `plan/`, `docs/notes/` and `eval/results/` are the working record of the build, kept as they were written. The history of this repository was rewritten before it became public, so the short commit ids they name (and those in `RELEASES`) are from the old history and cannot be looked up here.

## Contributing

Issues and pull requests are welcome. Read [`CLAUDE.md`](CLAUDE.md) for the rules the compiler does not enforce, and run the tests above before you open a pull request. Never put a key into a file, a log or a picture.

Apache-2.0. Not affiliated with OpenAI.
