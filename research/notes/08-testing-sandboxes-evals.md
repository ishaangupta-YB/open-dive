# Testing, sandboxes and evals for a macOS computer-use agent built from Linux containers

Research date: 2026-12-24. Web only; no Daytona, E2B or GitHub account API was called and no workflow was run. Tags: **[V]** vendor claim, **[S]** primary source code, licence or official reference, **[I]** independent or third party, **[calc]** arithmetic done for these notes. "Not found" means it was searched for and no source turned up.

## 1. Daytona and E2B

### Takeaway
Daytona **does** sell real macOS sandboxes, announced 17 Nov 2026. They sit behind the v2 API on a Mac reserved for 24 hours at a time, which probably explains why a snapshot list shows only Linux and Windows. E2B is Linux only.

### Cited Findings

**Daytona macOS status**
- Announced 17 Nov 2026: macOS VMs on a Mac mini reserved for your organization. Base image is macOS 26.6.2 with Xcode 26.6, Homebrew, Node.js 24 and Python 3.14. [V] — [Daytona announcement](https://www.daytona.io/dotfiles/macos-sandboxes)
- Create call: `daytona.v2.create_macos("base-macos", region="us-east-bos-1")`. The organization must hold a reservation with room, or the create buys one (`reservation="new"` or auto-reserve). [V] — [macOS sandboxes](https://www.daytona.com/docs/macos-sandboxes.md)
- Older pages still describe a private "alpha" or "limited Early Access" for macOS computer use, and one docs page returns "for macOS see macOS sandboxes". The 17 Nov page and the current daytona.com docs show no waitlist wording. — [older page](https://www.daytona.io/docs/en/computer-use-macos), [current docs](https://www.daytona.com/docs/macos-sandboxes.md)
- **Lifetime trap:** the default timeout is 300 seconds, after which the sandbox is **deleted** (stopped if persistent). Maximum is 86,400 s. Minimum size is 4 cores, 4 GiB RAM, 80 GiB disk. [V] — [macOS sandboxes](https://www.daytona.com/docs/macos-sandboxes.md)
- **Billing trap:** a reservation bought by a create "stays bought, even when the sandbox fails to start in time". [V] — [macOS sandboxes](https://www.daytona.com/docs/macos-sandboxes.md)
- Guest account: user `lume`, password `lume`, administrator, passwordless `sudo`, automatic sign-in. The page gives "allow an app under Privacy & Security" as a use for the password. [V] — [user and password](https://www.daytona.com/docs/macos-sandboxes/user-and-password.md)
- Mac models: M4 10 cores/16 GiB (1 sandbox per Mac); M4 24 GiB, M4 Pro, M5 Pro and M6 variants (up to 2 per Mac). [V] — [Mac models](https://www.daytona.com/docs/macos-sandboxes/mac-models.md)
- Marketing page lists reservable regions Ashburn, Boston and N. Virginia. [V] — [Daytona Mac](https://www.daytona.com/mac.md)

**Daytona price**
- Each reserved Mac is billed at its model price, paid in advance per 24-hour period, with no further charge for the sandboxes on it. [V] — [billing](https://www.daytona.com/docs/billing.md)
- Published on-demand rates: Apple M4 core $0.101/h, M4 Pro core $0.168/h, RAM $0.0162/GiB-h, macOS OS surcharge $0.0082/core-h. The per-period Mac price is returned by `mac_models.catalog(...)` (`price.period_cents`). [V] — [pricing](https://www.daytona.com/pricing.md), [Mac models](https://www.daytona.com/docs/macos-sandboxes/mac-models.md)
- A third-party tracker noted on 23 Nov that Daytona does not say whether the $0.0082 rate is added to the other meters or replaces them. [I] — [UsagePricing](https://www.usagepricing.com/blueprint/activity/daytona-2026-11-23-macos-sandbox-rate)
- Starter plan: $0 plus usage, up to $200 free credit for personal organizations, limit of 10 Mac reservations, sessions up to 24 h. [V] — [pricing](https://www.daytona.com/pricing.md)

**Daytona computer-use API**
- Screenshots (full, region, compressed), mouse (click, move, drag, hold, scroll), keyboard (type, press, hotkey, hold), accessibility (tree, find, focus, invoke, set value), screen recording, display and window info. [V] — [computer use](https://www.daytona.com/docs/computer-use.md)
- Docs say Windows and macOS give "screenshots, mouse and keyboard input, the accessibility tree, and screen recordings through the same API". The accessibility reference itself is written in Linux AT-SPI terms. On macOS a character can be typed only if the US layout has a key for it. [V] — [computer use](https://www.daytona.com/docs/computer-use.md)
- Limits: tree 2,000 nodes or 2 s; find 5,000 nodes or 2 s; 2 recordings at once; recording stops at 15 min or 512 MiB. Linux desktop is Xfce or GNOME at 1024x768, 1280x720 or 1920x1080. [V] — [computer use](https://www.daytona.com/docs/computer-use.md)
- Older-platform tiers: tier 1 is 10 vCPU, tier 2 is 100 vCPU / 200 GiB after a card and $25 top-up. [V] — [limits](https://www.daytona.io/docs/en/limits/)

**E2B Desktop**
- Ubuntu 22.04 with Xfce, VNC streaming in a browser, custom `resolution` and `dpi`. [V] — [E2B computer use](https://e2b.dev/docs/use-cases/computer-use.md)
- API: clicks, scroll, move, drag, button press/release, `write`, `press`, screenshot bytes, window ID/title, `commands.run`, `stream.start` for desktop or one window. Only one stream at a time. SDK is Apache-2.0. No accessibility-tree call is documented in the README. [V] — [e2b-dev/desktop](https://github.com/e2b-dev/desktop)
- Hobby: $100 one-time credit, 10 concurrent, 1 h sessions, 8 vCPU / 8 GiB. Pro: $150/month plus usage, 100 concurrent, 24 h. Usage $0.000014 per vCPU-s and $0.0000045 per GiB-s. [V] — [E2B pricing](https://e2b.dev/pricing)

### Inferences
- [calc] If the published core, OS and RAM rates add up, an M4 10-core/16 GiB Mac is 10 x (0.101 + 0.0082) + 16 x 0.0162 = about $1.35/h, or **about $32 per 24 h**. If only the $0.0082 rate applied it would be about $2 per 24 h. Read the catalog price before buying.
- One 24 h reservation, batched with work, is the cheapest route to interactive debugging on real macOS from a Linux agent. GitHub runners are better for per-commit checks.
- `lume` as the guest user suggests the image was made with trycua's Lume, whose preset uses the same credentials ([Lume docs](https://cua.ai/docs/lume/guide/getting-started/introduction)). That is a guess, not a Daytona statement.

### Gaps
- Not found for Daytona macOS: SIP state, whether Accessibility/Screen Recording can be granted to **our** app without a click, any audio device, GPU/Metal behaviour, scale factor. Spike: `csrutil status`; `sudo sqlite3` read of the system TCC.db; `system_profiler SPAudioDataType SPDisplaysDataType`. If SIP is on, grant through VNC once and capture the disk as an image.
- Whether a legacy `dtn_` key from the older dashboard works with v2 was not found.

## 2. Real macOS in the cloud

### Takeaway
GitHub-hosted `macos-26` (and `xcode-27`, which now runs macOS 27) is the best default: a logged-in desktop, passwordless sudo, and an image build that already writes Accessibility, PostEvent, Screen Recording and Microphone grants for the runner agent. Cua's cloud is gone and Cirrus Runners takes no new customers.

### Cited Findings

**GitHub images and price**
- Labels: `macos-15`, `macos-26` (= `macos-latest`), `xcode-27`; Intel via `macos-15-intel` / `macos-26-intel`. [S] — [runner-images](https://github.com/actions/runner-images)
- `macos-26` arm64 is macOS 26.7.3 with Xcode 26.6 default, image 20261215. macOS 15 images start deprecation 2 Aug 2027 (unsupported 29 Nov 2027). [S] — [macos-26 readme](https://raw.githubusercontent.com/actions/runner-images/main/images/macos/macos-26-arm64-Readme.md)
- `xcode-27` is macOS **27.0.1** with Xcode 27.1 default. There is no `macos-27` label listed. [S] — [xcode-27 readme](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)
- Private-repo arm64 runner: 3-core M1, 7 GB RAM, 14 GB storage. Nested virtualization is unsupported. Passwordless `sudo`. [S] — [runner reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
- Price $0.062/min standard; $0.102/min for the 5-core M2 Pro. Minutes round up per job. Flat dollar rates have replaced published multipliers. [S] — [runner pricing](https://docs.github.com/en/billing/reference/actions-runner-pricing)
- Private repos get $12/month included compute on Free, $18 on Pro/Team. Standard runners are free in **public** repos. [S] — [Actions billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)
- 5 concurrent macOS jobs on Free/Pro/Team; 6 h per job. [S] — [limits](https://docs.github.com/en/actions/reference/limits)

**GUI session, TCC and SIP on GitHub runners**
- The image build enables automatic GUI login with the screen unlocked, sets display sleep to never, closes Finder windows for UI tests, and enables automation mode without authentication. [S] — [autologin](https://github.com/actions/runner-images/blob/main/images/macos/scripts/build/configure-autologin.sh), [configure-machine](https://github.com/actions/runner-images/blob/main/images/macos/scripts/build/configure-machine.sh), [configure-system](https://github.com/actions/runner-images/blob/main/images/macos/scripts/build/configure-system.sh)
- It inserts rows with `sudo sqlite3` into the **system** TCC.db: Accessibility and ScreenCapture for `/bin/bash` and `/opt/hca/hosted-compute-agent`, Microphone for the agent, PostEvent for its start script. [S] — [configure-tccdb-macos.sh](https://github.com/actions/runner-images/blob/main/images/macos/scripts/build/configure-tccdb-macos.sh)
- macOS 15+ also raised a recurring "bypass the private window picker" alert. Since a fix merged 3 Aug 2026 the image pre-approves the agent in `ScreenCaptureApprovals.plist`; the author tested macos-15-intel, macos-15 and macos-26. [S] — [PR 14489](https://github.com/actions/runner-images/pull/14489)
- On macOS 27 the **user** TCC.db moved under `/private/var/containers/Data/ProtectedSystem/...`; a separate script finds it and names its columns explicitly. The system path is unchanged. [S] — [configure-tccdb-macos-27.sh](https://github.com/actions/runner-images/blob/main/images/macos/scripts/build/configure-tccdb-macos-27.sh)
- Job-time TCC writes: a maintainer said in March 2024 that macOS 13/14 images "allow runtime TCC.db updating". No equivalent statement for 26 or 27 was found. — [issue 9529](https://github.com/actions/runner-images/issues/9529)
- SIP: build scripts contain steps commented "requires SIP to be disabled", and one tests `csrutil status` for "disabled or unknown". GitHub does not publish the SIP state of a running job. [S] — [configure-system](https://github.com/actions/runner-images/blob/main/images/macos/scripts/build/configure-system.sh), [configure-machine](https://github.com/actions/runner-images/blob/main/images/macos/scripts/build/configure-machine.sh)

**What decides whether a grant applies**
- One developer measured that TCC checks the *responsible* process, which children inherit, not the binary calling ScreenCaptureKit; a launchd job is responsible for itself. Tested on a macOS 26.6.2 Tart VM. [I] — [krd PR 220](https://github.com/zzjcool/krd/pull/220)
- A window-manager project's CI on Blacksmith macOS 27: the runner process held PostEvent, Accessibility and ScreenCapture; CGEvent keystrokes from the job worked with no extra grant. But the console was **locked** and there was **no audio device**, so 6 GUI/audio tests failed until both were fixed. The unlock step was reverted over a terms-of-service objection. [I] — [OmniWM PR 1135](https://github.com/OmniNull/OmniWM/pull/1135)
- Configuration profiles can allow Accessibility but can only *deny* Screen Recording, per one project's reading of Apple's schema. [I] — [Burl issue 141](https://github.com/dfadler/Burl/issues/141)
- Cognition prepares Devin's macOS guests by mounting the disk image and editing "macOS internal configuration databases so the permissions are in place before the guest boots". [V] — [AWS blog](https://aws.amazon.com/blogs/architecture/ai-coding-agents-on-amazon-ec2-mac-how-cognition-scales-devin-for-macos/)

**Other providers**

| Provider | Status and price | Source |
|---|---|---|
| Blacksmith | macOS M4 from $0.08/min [V] | [pricing](https://www.blacksmith.sh/pricing) |
| Depot | macOS 15, 26, 27; 8 CPU / 20 GB; $0.08/min; capacity "not fully elastic" [V] | [runner types](https://depot.dev/docs/github-actions/runner-types.md) |
| Namespace | 6 vCPU/14 GB $0.09/min overage, $0.06 prepaid; $0 pay-as-you-go plan [V] | [pricing](https://namespace.so/pricing) |
| AWS EC2 Mac | 24 h minimum allocation [V]; mac-m4.metal about $1.23/h [I], so about $29.50 minimum [calc] | [AWS](https://aws.amazon.com/ec2/dedicated-hosts/pricing/), [Vantage](https://instances.vantage.sh/aws/ec2/mac-m4.metal) |
| Scaleway | M4 16 GB €0.22/h ex tax, 24 h minimum, so about €5.30/day [calc]; read from search excerpts, page returned 403 | [Scaleway](https://scaleway.com/en/pricing/apple-silicon) |
| MacStadium / Orka | No public prices; quote or sales [V] | [pricing](https://www.macstadium.com/pricing) |
| Cirrus Runners | No new customers since Cirrus Labs joined OpenAI (Apr 2026) [V] | [Cirrus Labs](https://cirruslabs.org/) |
| Tart | Now under `openai/tart`, FSL-1.1-ALv2 licence [S] | [LICENSE](https://github.com/openai/tart/blob/main/LICENSE) |
| Cua cloud | Ended 18 Oct 2026; macOS waitlist closed [V] | [Cua blog](https://cua.ai/blog/cloud-windows-ga-macos-preview) |
| Lume (local) | Runs up to 2 macOS guests on a Mac; `lume sip off <vm>` automates SIP [V] | [manage VMs](https://cua.ai/docs/lume/guides/manage-vms) |

**Apple licence (macOS 26 and 27 text)**
- Up to **two** additional virtual copies per Apple-branded computer already running macOS, for development, testing during development, macOS Server, or personal non-commercial use. [S] — [macOS 27 SLA](https://www.apple.com/legal/sla/docs/macOS27.pdf), section 2B(iii)
- Leasing requires at least 24 consecutive hours and sole use by the lessee, for "Permitted Developer Services" such as CI and automated testing. [S] — [macOS 27 SLA](https://www.apple.com/legal/sla/docs/macOS27.pdf), section 3

### Inferences
- Run the test binary as a **child of the job shell** so it inherits the agent's grants. Launching the packaged `.app` with `open` likely makes the app responsible for itself, so it needs its own TCC rows. Test both paths on purpose: the second is what users get.
- [calc] $12/month covers about 193 standard macOS minutes; a 10-minute job costs $0.62. Gate macOS jobs by path and run them on merge, not every push. Making the repo public (the user plans open source) removes this cost, but that is the user's decision.
- 7 GB RAM and 14 GB storage rule out meaningful local-model tests on the standard runner.
- Do not run macOS under QEMU on Linux/Daytona/E2B (the Docker-OSX route): the licence text ties virtual copies to Apple-branded computers.

### Gaps
- Not found: a public, current run proving ScreenCaptureKit **and** CGEvent **and** a runtime TCC insert together on GitHub `macos-26` or `xcode-27`. The image evidence is strong; make this the first CI spike (print `csrutil status`, `CGPreflightScreenCaptureAccess`, `AXIsProcessTrusted`, capture one frame, click one fixture button, repeat for the `.app`).

## 3. Virtual audio and microphone in CI

### Takeaway
BlackHole 2ch works as a loopback microphone in macOS CI if `coreaudiod` is restarted after install. It proves plumbing and turn logic, not echo cancellation or real microphone behaviour.

### Cited Findings
- After a March 2025 Homebrew cask change, installing `blackhole-2ch` on GitHub images no longer exposed the device until reboot; `sudo killall coreaudiod` fixed it. The issue closed the same day and BlackHole was not added to the image. — [issue 11746](https://github.com/actions/runner-images/issues/11746)
- The images do include `switchaudio-osx` and `sox`. [S] — [install-audiodevice.sh](https://github.com/actions/runner-images/blob/main/images/macos/scripts/build/install-audiodevice.sh)
- Nov 2026 example on macOS 27: install BlackHole 0.7.1 pinned by sha256, restart `coreaudiod`, wait about 2 s for a default output, fail the job if none appears. [I] — [OmniWM PR 1135](https://github.com/OmniNull/OmniWM/pull/1135)
- Another project reports that killing a player hard leaves looping noise in the driver until `coreaudiod` restarts, seen on macos-15. [I, search excerpt] — [peresmeshnik PR 10](https://github.com/a1lezakty/peresmeshnik/pull/10)

### Inferences
- Put audio input behind a protocol. Most voice tests then read WAV files on Linux; one CI job plays WAV into BlackHole and reads it through the real capture path.
- Pin the driver version and checksum, and assert the device exists before testing, so a missing device fails loudly.

### Gaps
- No source found for audio devices in Daytona macOS guests, or for voice-processing I/O (echo cancellation) with BlackHole.

## 4. Agent benchmarks usable on macOS

### Takeaway
MacAgentBench and MacArena are the useful public suites. Both need work to run on licensed Mac hardware, and macOSWorld tasks are non-commercial. Our own deterministic fixture suite should be the release gate, with public suites as an occasional external check.

### Cited Findings

| Suite | Size and checks | How it runs | Licence |
|---|---|---|---|
| [macOSWorld](https://arxiv.org/html/2506.04135v4) | 202 tasks, 30 apps, 5 languages; script checks, binary reward | AWS-hosted macOS over SSH + VNC | [CC BY-NC 4.0](https://github.com/showlab/macosworld/blob/master/LICENSE) |
| [MacArena](https://arxiv.org/html/2606.06560v1) (Jun 2026) | 421 = 221 OSWorld + 151 macOSWorld + 49 native | UTM VMs on Apple silicon, 2 per host, image copied per episode | [Mixed](https://github.com/MacPaw/MacArena/blob/main/LICENSE): MIT code and native tasks, Apache-2.0 OSWorld, CC BY-NC macOSWorld |
| [MacAgentBench](https://arxiv.org/html/2606.22557) (EMNLP 2026) | 676 tasks from 169 seeds, 25 apps, rule-based checkpoints, macOS 26 | macOS under Docker + QEMU, 4 CPU / 4 GB, about 30 s start | [MIT](https://github.com/JetAstra/MacAgentBench/blob/main/LICENSE) repo; paper says research-use |
| OSWorld / OSWorld-Verified | 369 tasks | Linux desktop | [Apache-2.0](https://github.com/xlang-ai/OSWorld/blob/main/LICENSE) |
| [OSWorld 2.0](https://arxiv.org/abs/2606.29537) (Jun 2026) | 108 long workflows, about 27 checkpoints each | Desktop VM, 31 self-hosted sites, gated assets | [Apache-2.0](https://github.com/xlang-ai/OSWorld-V2/blob/main/LICENSE) code |

- MacArena results over 2 runs: OpenAI CUA 31.83% overall, Qwen3-VL 4B 24.23%. No confidence intervals reported. — [MacArena](https://arxiv.org/html/2606.06560v1)
- MacAgentBench Pass@1 shows the harness matters as much as the model: Claude Opus 4.6 scored 39.2% on the baseline harness, 66.9% on Agent-S3 and 73.7% on OpenClaw. — [MacAgentBench](https://arxiv.org/html/2606.22557)
- OSWorld-Verified is near saturation (best reported 90.19%, human 72.36%). [I, secondary] — [Presenc leaderboard summary](https://presenc.ai/research/osworld-computer-use-leaderboard-2026)
- OSWorld 2.0 best full-set binary completion was 44.3% (Claude Opus 5, 17 Sep 2026); its partial score was 77.67%, so never mix the two metrics. [I] — [Can Agents Work](https://canagentswork.com/benchmarks/osworld-2/)

### Inferences
**Recommended own suite ("DiveBench")**
- One small AppKit/SwiftUI fixture app plus local HTML pages, covering text fields, tables, menus, sheets, popovers, drag targets, scroll views, delayed controls, and deliberately bad accessibility labels.
- The fixture writes its state to JSON, so a check compares end state exactly. No model acts as judge. Add negative checks ("nothing else changed", "did not press Delete").
- Every task: seed, reset step, instruction, step limit, time limit, end-state check. About 60 tasks for each merge to main, 150-200 for a release.
- Also define the fixture as a scripted fake backend, so the same tasks run on Linux against a fake screen and AX tree.
- Include safety tasks: injected on-screen instructions, password fields, a confirmation needed before send or delete.

### Gaps
- No published OpenAI Skydive score on any of these macOS suites was looked for here (out of scope) or encountered.
- Compatibility of MacArena's UTM image with Daytona or GitHub runners is untested; nested virtualization is not supported on GitHub arm64 runners, so its VM cannot run there.

## 5. Voice agent evals

### Takeaway
Use τ-voice's metric definitions and EVA's pass@k / pass^k reporting, but measure latency from a two-track recording on one timeline. Big Bench Audio tests reasoning, not desktop control or turn-taking.

### Cited Findings
- **τ-voice**: 278 tasks, code MIT. Defines response latency (end of user speech to agent response), yield latency (agent stops after interruption), response rate, yield rate (within 2 s), agent interruption rate. It simulates in 200 ms ticks decoupled from wall-clock time. — [paper](https://arxiv.org/html/2603.13686v1), [licence](https://github.com/sierra-research/tau2-bench/blob/main/LICENSE)
- **EVA-Bench**: 213 scenarios, 12 systems; median pass@k minus pass^k gap is 0.44 on accuracy; no system exceeds 0.5 on both accuracy and experience. — [abstract](https://arxiv.org/abs/2605.13841), [code](https://github.com/ServiceNow/eva)
- **Full-Duplex-Bench** v1, v1.5, v2, v3 (v3 = tool use with disfluent speech). Repo licence is CC BY-NC 4.0. — [repo](https://github.com/DanielLin94144/Full-Duplex-Bench), [licence](https://github.com/DanielLin94144/Full-Duplex-Bench/blob/main/LICENSE)
- **Big Bench Audio**: 1,000 synthesized audio questions, MIT. Top scores are about 99%, so it no longer separates leading models. — [dataset](https://huggingface.co/datasets/ArtificialAnalysis/big_bench_audio), [leaderboard](https://artificialanalysis.ai/speech-to-speech)
- **InteractionBench** (Nov 2026) puts recorded user audio and system audio on one timeline and derives onsets from word times and WebRTC VAD. Client-side timing includes network delay; for GPT-Live, removing about 1.5 s moved its timing score from 86% to 56%. — [paper](https://arxiv.org/pdf/2611.02430)

### Inferences
- Record these timestamps with a monotonic clock: speech end (from the known WAV, not from our VAD), final transcript, first model token, first action issued, first action visible, first audio sample out, audio stopped after barge-in. Report p50, p95 and p99, with network location stated.
- For a desktop agent, "speech end to first correct visible action" matters more than time to first audio.
- Build about 100 recorded commands (several speakers and accents, quiet and noisy) with expected intent and target app. Score intent exact-match, since word error rate hides errors on names.

### Gaps
- None of these suites tests voice-driven control of a desktop. Not found.

## 6. Test techniques

### Takeaway
Put planning, coordinates, model parsing, permissions policy and the state machine in Swift packages with no Apple UI frameworks. Those can be tested on Linux with Swift Testing. Keep AppKit, AX, ScreenCaptureKit and CoreAudio in thin adapters tested on macOS.

### Cited Findings
- Swift Testing ships in the official toolchains and is supported with automated CI on Linux. [S] — [swift-testing](https://github.com/swiftlang/swift-testing)
- `swift test --sanitize=thread` and `--sanitize=address` are documented for Linux. [S] — [Swift.org sanitizers guide](https://github.com/swiftlang/swift-org-website/blob/main/documentation/server/guides/llvm-sanitizers.md). TSan finds only races that tests actually exercise. — [Swift.org](https://swift.org/blog/tsan-support-on-linux/)
- Property-based tests with shrinking and fixed seeds, on Linux: `swift-property-based` (Swift 6.2+). — [repo](https://github.com/x-sheep/swift-property-based)
- Fake time: `TestClock` and `ImmediateClock`. — [swift-clocks](https://github.com/pointfreeco/swift-clocks)
- HTTP record and replay through HAR fixtures with a Swift Testing trait. — [Replay](https://github.com/mattt/Replay)
- Snapshot tests work on any Swift platform, but image references must be compared on the same simulator setup that recorded them. — [swift-snapshot-testing](https://github.com/pointfreeco/swift-snapshot-testing)
- `leaks --atExit -- <binary>` is used from test code on Swift Forums; `XCTMemoryMetric` measures memory use, not leaks. — [forum thread](https://forums.swift.org/t/test-for-memory-leaks-in-ci/36526?page=2), [WWDC21](https://developer.apple.com/wwdc21/10180)
- `macapptree` dumps a macOS app's accessibility tree to JSON. — [macapptree](https://github.com/MacPaw/macapptree)
- macOS guests run Metal at about 95% of host GPU speed, but Neural Engine results are far slower. [I] — [Eclectic Light](https://eclecticlight.co/2026/05/02/how-fast-is-a-macos-vm-and-how-small-could-it-be/)

### Inferences

| Technique | What to build |
|---|---|
| Record/replay | Store raw provider streams (SSE/WebSocket frames with timing). Replay split at every byte boundary, truncated, duplicated, reordered. Scrub keys before commit. |
| Golden AX trees | Capture JSON from real apps on macOS CI; test pruning, element ranking and prompt encoding on Linux. Refresh on each OS image change. |
| Coordinate properties | Round trip within 1 pixel; result always inside the display; holds for negative origins, mixed 1x/2x scales, rotated and stacked displays, downscaled model images. |
| Fault injection | HTTP 429/5xx, stalled stream, permission revoked mid-run, window moved or closed between look and click, app hang, display unplugged, sleep/wake, user takes the mouse, disk full, malformed tool call. |
| State machine | Property test random event orders with a fake clock: stop always wins, no action after cancel, no double execute. |
| UI snapshots | Prefer view-model and AX-text snapshots. Limit images to a few, one OS image, tolerance on. |
| Soak | Nightly 1 h on the reserved Mac with replayed models: assert memory slope, file handles, thread count and CGEvent tap still alive. |
| Sanitizers | TSan and ASan on Linux per push; TSan on the macOS app weekly. |

### Gaps
- No current source was found on TSan reliability with Swift 6 strict concurrency on Linux beyond forum reports of false positives. Trial it before making it blocking.

## 7. Metrics and how many repeats

### Takeaway
A single run is not evidence. Use 3 repeats per task on a paired suite, report pass^3 next to pass@1, and claim a win only from a paired test. About 100-200 tasks are needed to detect moderate differences.

### Cited Findings
- Agent S3 with GPT-5 on OSWorld: about 78% of tasks succeed at least once in 10 runs, but only about 36% succeed in all 10. The paper uses McNemar and Wilcoxon signed-rank tests on paired tasks. — [Reliability of CUAs](https://arxiv.org/html/2604.17849v1)
- Clearer instructions raised GPT-5 pass^3 from 0.454 to 0.576, so fix task wording before comparing models. — [same paper](https://arxiv.org/html/2604.17849v1)
- One configuration had an identical 52.5% pass rate in two runs while 17.3% of tasks changed outcome. [search excerpt] — [ComponentBench](https://arxiv.org/pdf/2608.18307)
- An exact two-sided McNemar test needs at least 6 disagreements, all in one direction, to reach p < 0.05. — [arXiv 2611.21515](https://arxiv.org/html/2611.21515v1)

### Inferences
All [calc], 95% confidence, 80% power, independent tasks:

| Question | Tasks needed |
|---|---|
| Wilson 95% interval at 80% success, n=50 | 67% to 89% |
| Same, n=100 / 200 | 71-87% / 74-85% |
| Unpaired, 80% vs 90% | about 199 per version |
| Unpaired, 90% vs 95% | about 435 per version |
| Paired, new version fixes 15% and breaks 5% | about 155 tasks |
| Paired, fixes 10% and breaks 5% | about 470 tasks |
| Zero failures seen in 59 / 299 trials | true failure rate below 5% / 1% |

- Repeats of the same task are not independent. Average per task, then bootstrap over tasks.
- "Literally no bugs" cannot be shown by testing. State a bound instead, for example "0 unsafe actions in 299 trials, so under 1% at 95% confidence".
- Step latency should be split: capture, encode, network, first token, last token, parse, act, settle. Report p50/p95 per stage, from signposts, on a named machine. VM numbers are for regressions only, never for speed claims.
- Suggested gates: per push, all deterministic tests; per merge, 60 tasks x 1 with replayed models; per release, 150+ tasks x 3 with live models and paired comparison with the last release.

### Gaps
- No published step-latency baseline for macOS agents measured on a common machine was found.

## 8. Multi-agent coding: what keeps handoffs reliable

### Takeaway
Evidence favours one planner, clear file ownership, contracts merged first, and sequential hand-off for anything shared. A chat board alone does not fix coordination.

### Cited Findings
- **CooperBench**: pairs of agents lose about 41% of solo capability; on a subset success falls from 68.6% (2 agents) to 46.5% (3) to 30.0% (4). Messaging cut conflicts but gave no significant success gain. A plan message in the first turn went with 29.4% conflicts versus 51.5% without. — [paper](https://arxiv.org/html/2601.13295v2)
- **Nov 2026 follow-up** on contradictory tasks: unaware parallel agents passed 16%, one A-to-B hand-off passed **54%**, the best sync variant 32%. About a third of messages were never read. Runs that named an owner passed 61%, versus 29% without. 53% of failures on complementary tasks merged cleanly but disagreed on a name, signature or data shape. — [arXiv 2611.00314](https://arxiv.org/html/2611.00314)
- **Cursor**: with lock files, 20 agents fell to the throughput of 2-3 because locks were held or never released. Planners plus isolated workers plus a judge worked. [V] — [Cursor](https://cursor.com/blog/scaling-agents)
- **Anthropic C compiler**: 16 agents, about 2,000 sessions, just under $20,000. Claim files in `current_tasks/` plus git worked for independent failing tests; on one giant task agents overwrote each other until an oracle split it. CI that blocks regressions became necessary. Output kept to a few lines, with full logs in files. [V] — [Anthropic](https://www.anthropic.com/engineering/building-c-compiler)
- **Long-running harness**: `init.sh`, a progress file, git history, one feature at a time, and a feature list in JSON because the model is less likely to rewrite JSON than Markdown. Agents declared features done without end-to-end checks unless told to test. [V] — [Anthropic](https://www.anthropic.com/engineering/effective-harnesses-for-long-running-agents)
- **Claude Code agent teams**: experimental; start with 3-5 teammates and 5-6 tasks each; give each a different set of files. Known limits: task status can lag, no nested teams, one team per session, in-process teammates stop on resume. `TaskCompleted` and `TeammateIdle` hooks can block with exit code 2. [V] — [agent teams](https://code.claude.com/docs/en/agent-teams)
- Subagents can take `isolation: worktree`, which by default branches from the default branch, **not** the current one. [V] — [sub-agents](https://code.claude.com/docs/en/sub-agents.md)
- MAST found 14 failure modes in three groups: system design, inter-agent misalignment, task verification. — [MAST](https://arxiv.org/abs/2503.13657)

### Inferences
**Recommended protocol**
1. One agent writes the contracts: Swift protocols, tool JSON schemas, event types, fakes, and contract tests. Merge before any fan-out.
2. 3-5 workers per phase, one Swift package or directory each. `OWNERS.json` maps paths to an owner; a hook or CI check rejects edits outside it.
3. Shared files (`Package.swift`, contracts, CI) have one owner. Others file a request.
4. `tasks.json` holds id, owner, paths, dependencies, acceptance command, status. Only the coordinator edits status, after rerunning the command.
5. `handoffs/<task>.md`, at most a page: what changed, commit, command run and its output, decisions, known gaps, next step.
6. An append-only `decisions.md` for choices that bind others. Treat the board as a log; do not rely on workers seeing messages mid-task.
7. Merge order follows the dependency graph, one branch at a time, full tests after each. Rebase waiting branches after each merge.
8. A separate reviewer agent that did not write the code checks each phase and may not weaken tests.
9. Commit work before creating worktrees, or new worktrees will not contain it.

### Gaps
- Evidence comes from benchmarks and vendor posts; no controlled study of this exact protocol was found.

## 9. Recommended test pyramid and what needs a physical Mac

### Takeaway
Most correctness can be proven on Linux if macOS calls sit behind protocols. GitHub macOS runners cover real API integration, a Daytona Mac covers interactive debugging and soaks, and a physical Mac remains necessary for permissions UX, audio, multi-display and speed claims.

### Cited Findings
- The platform facts behind this mapping are cited in sections 1 to 6; the two central ones are the runner TCC setup — [configure-tccdb-macos.sh](https://github.com/actions/runner-images/blob/main/images/macos/scripts/build/configure-tccdb-macos.sh) — and Daytona's macOS sandboxes — [docs](https://www.daytona.com/docs/macos-sandboxes.md)

### Inferences

| Layer (bottom = most tests) | Linux container | E2B | Daytona | macOS CI | Physical Mac |
|---|---|---|---|---|---|
| 1. Unit, property, state machine, fake clock, TSan/ASan | **Every push** | - | - | On merge | - |
| 2. Contract tests, provider replay, fault injection, golden AX parsing | **Every push** | - | - | On merge | - |
| 3. Agent loop on a fake desktop (scripted screens) | **Every push** | - | - | - | - |
| 4. Live model on a real Linux desktop: prompt and grounding checks | - | **Nightly** | Alternative | - | - |
| 5. macOS build, adapters (AX, CGEvent, ScreenCaptureKit), fixture app, few UI snapshots | - | - | Debugging | **On merge** | - |
| 6. Audio through BlackHole | WAV files only | - | If a device exists | **On merge** | Real mic |
| 7. DiveBench end to end, live models, 3 repeats | - | - | **Release, reserved Mac** | Small subset | Final pass |
| 8. Soak, leaks, sleep/wake simulation | Core only | - | **Weekly** | - | Real sleep |
| 9. Install, first-run permissions, hardware, latency claims | - | - | - | Signature checks | **Release** |

E2B and Daytona Linux desktops test prompts and planning only. Passing there says nothing about AX, CGEvent or ScreenCaptureKit.

**Order of spikes**
1. GitHub `macos-26` and `xcode-27`: TCC, SIP, capture, click, BlackHole, for both child process and `.app` (well under an hour of runner time).
2. Daytona: read the Mac catalog price; with the user's approval reserve one M4; set the timeout to 24 h; check SIP, TCC, audio, display.
3. Only then fix the CI design.

**Cannot be verified without a physical Mac**
1. The real first-run permission flow as a user sees it: prompts, System Settings steps, relaunch after granting, the recurring screen-capture reminder. CI pre-seeds these away.
2. Permission persistence after an app update, on a Mac with SIP on and a properly signed, notarized build.
3. Real microphone quality, echo cancellation with built-in speakers, noise, Bluetooth headsets and device switching mid-call.
4. Touch ID prompts, the notch and menu-bar layout, Stage Manager, trackpad gestures, real global hotkey conflicts.
5. Multiple physical displays: mixed Retina scales, hot-plug, HDR, 120 Hz, and lid closed.
6. True sleep and wake, battery drain, heat throttling, Low Power Mode.
7. Honest latency figures and local-model speed (Neural Engine, unified memory limits, 8/16 GB machines).
8. Apps needing a personal Apple account or App Store sign-in, protected (DRM) content, and corporate-managed Macs.
9. Coexistence with the user's own software: password managers, window managers, VPNs, other computer-use agents.
10. Whether it feels fast and trustworthy to a person, including taking back the mouse.

Items 1, 2 and 8 may be partly checked through VNC on a Daytona Mac if SIP is on there; that is untested.

### Gaps
- The list above is engineering judgement built on the cited platform facts; it was not tested.
- Until spike 1 runs, treat every "macOS CI" cell for layers 5 and 6 as expected, not proven.
