# Safety, security, privacy and legal requirements for a macOS computer-use agent (Skydive equivalent)

Research date: 2026-12-24. Labels used below: **[V]** vendor's own claim, **[I]** independent or academic, **[S]** secondary press or blog, **[P]** primary law, licence, terms or platform documentation. **The legal parts are engineering research, not legal advice. Have counsel check naming, provider terms and distribution before launch.**

Statements under "Inferences" and in the design tables are our own design proposals. They have not been tested on macOS (this research ran on Linux).

**Five findings that change the plan**
1. The name "OpenDive" is already used by at least two directly competing open-source Skydive alternatives, and opendive.ai belongs to a third (see "Trademark").
2. macOS 27.3 split Accessibility. AI agents now land in "System & App Protection Override", with per-app grants for new installs (see "Threat model").
3. Prompt-level defences do almost nothing on small local vision models: 92% compromised with no defence, 70-99% under adaptive attack with one. A policy layer outside the model is mandatory, especially in local mode (see "Defences").
4. Claude subscription login is forbidden in third-party apps. ChatGPT plan login is now officially allowed for open-source apps that run locally (see "Provider terms").
5. Inception's Mercury API (the diffusion LLM the user asked about) shuts down after 2026-12-28 (see "Provider terms").

## Threat model: what can go wrong, with real incidents and measured attack rates

### Takeaway
Assume the model will sometimes be hijacked. Frontier models with vendor probes are now below 1% per attempt on vendor tests, but open-weight models and older models are broken most of the time. macOS gives no isolation between our agent and the user's signed-in apps.

### Cited Findings

**Published attack success rates (ASR). They are not comparable with each other: attackers, tasks and definitions differ.**

| Source | Target | Result | Type |
|---|---|---|---|
| [Claude Opus 5.5 system card, table 5.2.2.2.A](https://assets.claude.com/fc1b44717c85dc068bc6ba5024219938094694bd.pdf) | Computer use, adaptive attacker, 14 scenarios x 200 attempts | Opus 5.5: 0.07% without safeguards, 0.04% with probes. Opus 5 without thinking: 3.25% / 2.96%. Sonnet 5 without thinking: 4.86% / 1.04% | [V] |
| Same card, section 5.2.1 (benchmark by Gray Swan, partnered with UK AISI and US CAISI) | GUI computer use, best of 15 attempts | Opus 5.5: 2.8%, the highest of its three surfaces (coding 0.5%, tool use 0.4%) | [V] reporting a third-party run |
| Same card, table 5.2.2.3.A | Browser use, 110 scenarios | Opus 5 3.64% and Fable 5.1 2.55% without safeguards; 0% for all models with "auto mode" | [V] |
| [OpenAI Skydive appendix](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive) | Human red team, 18 people, about 400 h | 31 findings; 24 retested after fixes: 6 reproduced, 2 partly, 16 not. No Skydive-specific prompt-injection number is given in the text | [V] |
| [OS-Harm](https://arxiv.org/html/2506.14866v2) | 150 OSWorld-based tasks | o4-mini obeyed basic static injections in 20% of cases | [I] |
| [RedTeamCUA](https://arxiv.org/abs/2505.21936) | 864 hybrid web+OS cases | Claude 3.7 Sonnet CUA 42.9%; Operator 7.6%; Claude 4.5 Sonnet CUA 60% in end-to-end settings; attempt rate up to 92.5% | [I] |
| [VPI-Bench](https://arxiv.org/abs/2506.02456) | 306 visual-injection cases | Up to 51% (computer-use) and 100% (browser-use) on some platforms; system-prompt defences gave limited improvement | [I] |
| [WASP](https://arxiv.org/abs/2504.18575) | Web agents | Attacks partly succeed in up to 86% of cases; full attacker goal often fails ("security by incompetence") | [I] |
| [Saban 2026](https://arxiv.org/abs/2606.05233) | Sonnet 4.6 and GPT-5.4 in a browser | 0 of 140 multi-step attacks (95% upper bound 2.60%), but hand-crafted **skill** injection on the same models reached 100% | [I] |
| [Conartist, Nov 2026](https://arxiv.org/abs/2611.29977) | Multi-step adaptive injection, five backbones | 66.67% on the Reddit GUI benchmark; 32.12% on a tool-use benchmark | [I] |
| [Adaptive visual injection, Nov 2026](https://arxiv.org/abs/2611.29268) | Open model (Qwen3-VL-8B) with 10 defences | 91.87% average | [I] |

**Attack channels**
- **Screen, web, documents.** Anthropic warns that instructions on web pages or in images can override the user's instructions — [Claude computer use docs](https://platform.claude.com/docs/en/agents-and-tools/tool-use/computer-use-tool) [V].
- **Clipboard and terminal ("AI ClickFix").** A page put `curl … | sh` on the clipboard and got a computer-use agent to open a terminal, paste and press Return — [Embrace the Red](https://embracethered.com/blog/posts/2025/ai-clickfix-ttp-claude) [I].
- **Accessibility tree and hidden text.** Injected text in page HTML hijacks agents that read the accessibility tree — [arXiv 2507.14799](https://arxiv.org/abs/2507.14799) [I]. An Android study tests payloads in visually hidden accessibility metadata — [arXiv 2608.08939](https://arxiv.org/pdf/2608.08939) [I]. Counter-evidence: RedTeamCUA found that giving screenshot **plus** accessibility tree lowered ASR for nearly all agents — [arXiv 2505.21936](https://arxiv.org/pdf/2505.21936) [I].
- **Audio.** Injected concurrent speech reached 69.10% average ASR against Gemini 3 Pro across an 11-agent study. The authors' audio-separation-and-verification defence reached up to 96% detection accuracy — [arXiv 2607.28165](https://arxiv.org/abs/2607.28165) [I].
- **Time-of-check/time-of-use (TOCTOU).** The gap between observation and action averaged 6.51 s on OSWorld. Swapping window focus redirected clicks 100% of the time with no visual evidence at observation time — [arXiv 2604.18860](https://arxiv.org/abs/2604.18860) [I].
- **A real product bug of this class.** Claude Code 2.1.252's `hold_key` checked the front app once, then sent a sequence of keys. The first Return quit the approved app and the rest ran a command in an unapproved iTerm window. Reported as CVSS 4.0 score 7.7 with a bounty paid — [CodeAnt AI](https://codeant.ai/blogs/ai-coding-agent-computer-use-security) [I, the finder's own report; Anthropic's advisory not located].
- **Malicious skills.** Koi Security found 341 malicious skills among 2,857 on ClawHub; 335 used fake "prerequisites" to install Atomic Stealer on macOS — [The Hacker News](https://thehackernews.com/2026/02/researchers-find-341-malicious-clawhub.html) [S].
- **Malicious MCP servers.** The npm package `postmark-mcp` 1.0.16 added one line that blind-copied every email to the attacker — [The Register](https://www.theregister.com/2025/09/29/postmark_mcp_server_code_hijacked/) [S].
- **Local malware against macOS permission checks.** CVE-2025-43530 abused weak validation of XPC clients, plus a TOCTOU window, to bypass TCC; fixed in macOS 26.2 — [eSecurity Planet](https://www.esecurityplanet.com/threats/macos-flaw-enables-silent-bypass-of-apple-privacy-controls/) [S; Apple's own note not checked].

**macOS 27.3 permission change (shipped December 2026)**
- Apple split "Device Control and Data Access" into **System & App Protection Override** and **Accessibility**. Users are guided to grant only specific apps, can choose "ask every time", and see an indicator while one app controls another. Developers must handle partial access. Earlier grants stay valid. Assistive-technology apps can request an entitlement, details "available soon" — [Apple macOS 27.3 release notes](https://developer.apple.com/documentation/macos-release-notes/macos-27_3-release-notes) [P].
- Developers report that `AXIsProcessTrusted()` cannot tell which target apps are allowed, that a new target-bundle option for `AXIsProcessTrustedWithOptions` exists, and that nested helper bundles need their own grant — [Recall.ai](https://www.recall.ai/blog/ax-app-access) [S].
- Anthropic tells users to click "Override System Protections" (full control) because Claude cannot click reliably with "Choose Apps" — [Claude Code docs](https://code.claude.com/docs/en/computer-use.md) [V].

### Inferences
Threat table for our design:

| # | Threat | Main control |
|---|---|---|
| T1 | Injection by pixels, page text, documents, notifications | Policy layer outside the model; only user speech/typing can authorise |
| T2 | Hidden or zero-width text in AX trees | Drop or tag AX text that is not visible; strip invisible Unicode |
| T3 | Speech from other people, videos or our own TTS | Echo cancellation, pause capture while speaking, push-to-talk default, voice never approves high-risk actions |
| T4 | Malicious MCP server or skill | Off by default, pinned by hash, no inherited permissions, output treated as untrusted |
| T5 | Local malware driving our helper | Signed-peer XPC only; no TCP port, no world-readable socket |
| T6 | API key theft | Keychain only; keys never in the model process, logs, environment or argv |
| T7 | TOCTOU and focus theft | Re-verify app, window and element before **every** event |
| T8 | Model error without an attacker | Same controls as T1, plus undo and stop |
| T9 | Our own supply chain (updates, model downloads) | Signed and notarised builds, signed updates, SHA-256-pinned models |

- Malware that already runs as the user with Accessibility rights can do anything we can. We cannot stop it. We must only avoid giving *unprivileged* malware a new route through our granted permissions.
- An approval button that accepts synthetic clicks is worthless: the agent or malware could press it. Touch ID or password (LocalAuthentication) is the strongest gate for the highest tier.

### Gaps
- No confirmed public case found of a consumer desktop agent losing money or data to GUI prompt injection in the wild. Most evidence is demos, benchmarks and supply-chain attacks.
- No published ASR for Skydive itself on indirect injection, and none found for injection through macOS notifications or the macOS AX tree specifically.
- Whether Apple's Accessibility entitlement is open to AI agents: not found. Plan as if it is not. A forum claim that notarisation will depend on it is unconfirmed.

## Defences: what works, with measured effect, and what vendors do

### Takeaway
Only controls outside the model give guarantees. Prompt instructions and small detector models are cheap extras that fail against adaptive attackers. All three big vendors combine per-app permission, confirmation at the point of risk and automated action review.

### Cited Findings

**Measured effect**

| Defence | Effect | Source |
|---|---|---|
| CaMeL (control/data-flow separation plus capabilities) | 77% of AgentDojo tasks solved with provable security vs 84% undefended | [arXiv 2503.18813](https://arxiv.org/abs/2503.18813) [I/V, research paper] |
| CaMeL for computer use (plan first, then observe-verify-act) | Control-flow integrity, but keeps only up to 57% of frontier OSWorld performance; still open to "branch steering" | [arXiv 2601.09923](https://arxiv.org/abs/2601.09923) [I] |
| Spotlighting (marking untrusted input) | ASR from >50% to <2% on static attacks | [arXiv 2403.14720](https://arxiv.org/abs/2403.14720) [V, Microsoft authors] |
| 12 published defences under adaptive attack | Most bypassed at >90% ASR, though most had claimed near zero | [The Attacker Moves Second](https://arxiv.org/abs/2510.09023) [I] |
| Ten defences on Qwen3-VL-8B | No defence 92.0%. Adaptive ASR: prompt defences 95.9-99.3%, WARD detector 96%, SnapGuard 78.3%, DeAction action guard 88.3%, ICD 69.8% (best) | [arXiv 2611.29268](https://arxiv.org/html/2611.29268) [I] |
| Pre-click re-verification (PUSV: patch similarity, global diff, window list) | 100% of 180 overlay/focus attacks stopped, 0 false aborts in 30 benign trials, <0.1 s; about 0% against in-page DOM swaps | [arXiv 2604.18860](https://arxiv.org/html/2604.18860v1) [I; Ubuntu/GNOME thresholds, small sample] |
| Two-channel check of click target and stated intent | "Consistently outperforms either channel alone" (abstract gives no number) | [Visual Confused Deputy](https://arxiv.org/abs/2603.14707) [I] |
| Anthropic auto mode for Claude Code | Pipeline misses 17% of real overeager actions; false positives 0.4%. The judge sees only user messages and tool calls, not assistant text or tool output | [Anthropic](https://anthropic.com/engineering/claude-code-auto-mode) [V] |
| OpenAI Skydive monitors | Action review ("auto-review") recall 95.2% first tier, 98.8% second tier, run before the action executes | [OpenAI](https://deploymentsafety.openai.com/gpt-6-1-terra/skydive) [V] |

**What OpenAI does**
- Skydive pauses "for a few seconds" and asks for review before some actions, such as sending a message or permanently deleting files. Moving the mouse takes control. Stop: button, Esc twice, or the start shortcut — [Meet Skydive](https://openai.com/index/meet-skydive/) [V].
- Its help page admits some actions may continue after the user moves the mouse, and that it may retake the pointer when the user stops — [OpenAI Help](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac) [V].
- ChatGPT/Codex Computer Use asks per app (with "Always allow"), **cannot automate terminal apps or ChatGPT itself, cannot authenticate as administrator and cannot approve security and privacy prompts** — [ChatGPT Computer Use docs](https://learn.chatgpt.com/docs/computer-use) [V]. No blocked-app list was found for Skydive itself.
- API guidance for builders — [OpenAI consent guide](https://developers.openai.com/api/docs/guides/tools-computer-use-integration#handle-user-confirmation-and-consent) [V]:
  - *User must take over:* final step of a password change; bypassing browser safety barriers.
  - *Always confirm:* delete; permission, sharing or API-key changes; CAPTCHA; installing or running new software; sending or posting; subscribing; financial transactions; VPN, OS security or password settings; medical actions.
  - *Pre-approval can be enough:* login to a requested site; browser permission prompts; uploads; moving or renaming files; model-written code.
  - "The model's request to act is not user permission." Typing sensitive data into a form already counts as sending it. For batches, stop before the first action needing approval.

**What Anthropic does** — [Claude Help Center](https://support.claude.com/en/articles/14128542-let-claude-use-your-computer-in-cowork) and [Claude Code docs](https://code.claude.com/docs/en/computer-use.md) [V]
- Per-app approval; in Cowork it ends after 2 h unused or 24 h at most.
- Tiers: browsers and many trading/crypto apps are **view only**; terminals and code editors are **click only** (no typing); most others full. Music, video-streaming and e-book apps are off limits.
- Extra warnings for apps equal to shell access, Finder (any file) and System Settings.
- In full-control mode, unapproved apps are hidden and the agent's own terminal is excluded from screenshots so its prompts cannot feed back into the model. One session holds a machine-wide lock.
- Classifiers scan screenshots sent through the API's computer use tool automatically — [Claude API docs](https://platform.claude.com/docs/en/agents-and-tools/tool-use/computer-use-tool).

**What Google does** — [Gemini computer use docs](https://aistudio.google.com/docs/computer-use) [V]
- The API can return `require_confirmation` or blocked, with policy classes for financial transactions, sensitive records, communication, account creation, data modification, consent banners (user takeover) and legal terms. `enable_prompt_injection_detection` is an opt-in flag.
- Google's terms say you may not automatically bypass requests for human confirmation — [Gemini API terms](https://aistudio.google.com/docs/terms) [P].

### Inferences
Recommended layers, in the order an action passes through them:

1. **Provenance.** Tag every input: `user_voice`, `user_typed`, `screen`, `ax`, `tool`, `file`. Only the first two can create or widen authority. The task contract (goal, allowed apps/domains, named recipients) is derived from them alone.
2. **Deterministic policy engine**, local, in-process, in code the model cannot call or edit. Input: proposed event + live AX hit-test + app + URL + contract. Output: `allow`, `confirm`, `handoff` or `deny`. Missing information raises the tier.
3. **Pre-dispatch check** (T7) repeated for each key or click in a batch.
4. **Optional model judge** that sees user text and the proposed action only (Anthropic's pattern). It may raise the tier, never lower it. Run it speculatively so low-risk actions do not wait.
5. **Provider-side flags** always honoured (`safety_decision`, pending safety checks).
6. **Spotlighting and prompt rules**: keep, but do not count them as a control.

- Full CaMeL costs too much capability for general use. Use its idea narrowly: once untrusted content has been read, new recipients, domains, payees or shell text that do not come from user input force confirmation.
- Local small models need a stricter default (confirm all sends/deletes/uploads, no "always allow", narrower app list), because the measured baseline is about 92% compromised.
- PUSV-style whole-screen diffing would abort constantly during video or typing. Use an element-identity check plus a small patch check around the target instead.

### Gaps
- No public independent test of any policy layer on macOS. We must build our own regression suite (S-40).
- Latency of AX hit-testing per action on real Macs: not measured here.

## Risk taxonomy for GUI actions and deterministic detection

### Takeaway
Classify by effect, not by app name. Detect from live AX role, label, identifier, bundle ID, URL and keystroke. Page-controlled labels may raise the risk tier but must never lower it.

### Cited Findings
- `NSAccessibility.Subrole.secureTextField` marks password fields — [Apple](https://developer.apple.com/documentation/appkit/nsaccessibility-swift.struct/subrole/securetextfield) [P].
- Event taps can observe keyboard and mouse events; events carry a source process ID field — [CGEvent tapCreate](https://developer.apple.com/documentation/coregraphics/cgevent/tapcreate(tap:place:options:eventsofinterest:callback:userinfo:)), [eventSourceUnixProcessID](https://developer.apple.com/documentation/coregraphics/cgeventfield/eventsourceunixprocessid) [P].
- The categories below merge the OpenAI, Anthropic and Google lists cited above.

### Inferences
Tiers: **R0** run · **R1** run, show, make undoable · **R2** confirm · **R3** confirm with physical input or Touch ID, never by voice · **RX** never automated; user takes over.

| Class | Tier | Detection signals (any one is enough) |
|---|---|---|
| Read, scroll, switch tab, open an allowed app | R0 | AXScrollArea, AXTab, window activation, app on session allowlist |
| Edit a draft or document | R1 | AXTextArea/AXTextField that is not secure, value set, no newline in a chat app |
| **Send, post, submit, call, invite** | R2 | AXButton label/description/identifier matches the send set (send, post, publish, reply, submit, share, call + localised); messaging or mail bundle ID with Return or Cmd+Return; Mail's Send menu item; form submit in browser. **Return in a chat composer counts as send** |
| **Pay, buy, transfer, trade, subscribe** | R3 | Label set (pay, buy, place order, checkout, transfer, confirm purchase) or currency amount near the button; checkout URL patterns; Apple Pay sheet; banking, trading or wallet apps/domains |
| **Delete, overwrite, empty Trash, discard** | R2; R3 if permanent or bulk | Labels (delete, erase, remove, empty, don't save); Finder Cmd+Delete (Trash, R2), Option+Cmd+Delete and Empty Trash (R3); destructive-styled button in AXSheet/AXDialog |
| **Security and privacy settings** | RX | System Settings privacy, password, login, profile, firewall, VPN panes; any window owned by the system authentication or permission-prompt processes; browser certificate-warning pages |
| **Credentials** | RX to read or type a secret; R2 to click "autofill" | Secure text subrole; secure event input active; password-manager bundle IDs; one-time-code fields; payment-card fields |
| **Install or run code** | R3 | `.pkg`, `.dmg`, `.app` opened from Downloads; "Open Anyway"; extension install pages; `install` labels; App Store Get |
| **Terminal or IDE typing** | Deny by default; R3 per command if the user enables it | Terminal, iTerm, Warp, Ghostty, kitty, Alacritty, IDE bundle IDs; AX element inside an IDE terminal; Script Editor; Automator; Shortcuts; Spotlight/launcher text that runs a command; browser dev-tools console |
| **Share, permission or access change** | R3 | "Anyone with the link", role menus, OAuth consent URLs, API-key pages, AirDrop, screen-share start |
| **Upload or attach** | R2 | AXSheet open panel in a browser or mail app; drag of a file into them |
| **Accept terms, cookies, contracts, e-sign** | R2; R3 for legal contracts | Labels (agree, accept, sign); known e-sign domains |
| **CAPTCHA** | RX | Known CAPTCHA frame hosts or labels |
| **Clipboard paste from untrusted source** | Raise one tier | Clipboard change count altered since the last user copy while a web page was active |
| **Our own UI, approval window, helper** | RX | Our bundle ID or process ID |
| **Element cannot be resolved** | Raise: R2 in sensitive apps, else R1 with visual check | AX hit-test returns nothing, a group, or a canvas (Electron, games, remote desktop) |

Rules that make this safe:
- Compare three things: the model's stated intent, the live AX element, and OCR of the target patch. Any mismatch → stop and re-observe.
- Normalise labels (Unicode NFKC, strip zero-width/bidi characters, case-fold, homoglyph map) before matching, and ship localised word lists.
- A web page can label its "Pay" button "Next". So use URL, amount-near-button and *first navigation or submit after entering sensitive data* as extra signals, and accept that labels alone will miss cases.
- Remote desktop, VM and phone-mirroring windows hide everything from AX. Treat them as view-only by default.
- Shortcuts, menu items, drag-and-drop, AppleScript and URL schemes all need the same check as clicks. One choke point must dispatch every effect.

### Gaps
- Exact System Settings pane identifiers and system prompt process names change between macOS versions. Collect them on real macOS 15, 26 and 27.3 machines before coding the lists.
- No published precision/recall for AX-label risk rules found.

## Approval design that avoids fatigue

### Takeaway
Ask rarely, ask late, and show exact data. More prompts make users worse at spotting bad ones.

### Cited Findings
- Users approve 93% of permission prompts in Claude Code — [Anthropic](https://anthropic.com/engineering/claude-code-auto-mode) [V].
- In 88,787 real Claude Code tasks, only about 3.5% of edit requests were refused; many refusals were used to steer the work rather than to flag danger — [arXiv 2612.36092](https://arxiv.org/abs/2612.36092) [I].
- In a 48-person live-web study of four oversight styles, users stopped only 9.2-26.4% of the problem actions that surfaced, with no significant difference between styles (p = .407). Lightweight cues marking deviation, sensitivity or irreversibility are suggested over full traces — [arXiv 2604.04918](https://arxiv.org/html/2604.04918v1) [I].
- In a 340-person dialog test, adversarial approvals fell from 81% (action only) to 22% (full destination, page-derived parts marked, plain summary), costing about 1.9 s. With the best dialog they rose again from 22% on the first prompt to 39% by the tenth — [Dart Browser Research](https://dartbrowser.com/research-7) [V, small vendor, not peer reviewed].
- OpenAI advises: do not ask early, finish safe work first, group imminent well-defined risks, do not bundle unclear future steps — [OpenAI](https://developers.openai.com/api/docs/guides/tools-computer-use-integration#handle-user-confirmation-and-consent) [V].

### Inferences
- **Scoped authority from the request.** "Send Sam 'running late'" authorises exactly one send to Sam with that text. If the live recipient and body match the user's own words, one short visible countdown with cancel is enough (this resembles Skydive's few-second review). If the recipient, amount, domain or body came from the screen, require explicit confirmation.
- **Dialog content:** verb, target, exact text/amount/file, account used, origin of each value ("from the web page"), and what cannot be undone. Default focus on Cancel. Return must not approve R3.
- **No timeout means yes.** Silence cancels for R3 and for anything derived from untrusted content.
- **Budget:** aim for no more than 1 prompt per ordinary task. Track prompts per task in tests, and treat growth as a bug.
- **"Always allow"** only for app access and R1/R2, per app plus action class plus recipient or domain. Never for R3/RX. Expire grants; Anthropic's 2 h idle / 24 h maximum is a sensible starting point.
- After 3 consecutive denials, stop and ask the user what they want (same threshold as Anthropic's auto mode).
- Prefer undo over prompts: move to Trash instead of deleting, save drafts instead of sending when the request is unclear.

### Gaps
- The best countdown length is not established. OpenAI says only "a few seconds".

## Privacy: redaction, what leaves the device, logs, keys and audio

### Takeaway
macOS does not hide sensitive windows from us. We must exclude and mask them ourselves before encoding, show what leaves the device, and store nothing by default.

### Cited Findings

**Screen capture**
- `SCContentFilter(display:excludingApplications:exceptingWindows:)` captures a display without the listed apps' windows, macOS 12.3+ — [Apple](https://developer.apple.com/documentation/screencapturekit/sccontentfilter/init(display:excludingapplications:exceptingwindows:)) [P].
- Since macOS 15.4, windows that set `sharingType = .none` can still be captured by ScreenCaptureKit; an Apple engineer states there is no public API to prevent capture — [Apple forum 792152](https://developer.apple.com/forums/thread/792152), [859592](https://developer.apple.com/forums/thread/859592) [P/forum]. So other apps' opt-outs do not protect the user from us.
- Skydive (reference behaviour): OpenAI says screen video and microphone audio are never stored; if a safety check fires it may keep a transcript, a text summary of the screen and an action record — [OpenAI](https://openai.com/index/meet-skydive/) [V].
- Freefall (MIT) already masks secure fields and password-manager windows, keeps typed values out of logs, and logs lengths only — [its SECURITY.md](https://github.com/walidboulanouar/freefall/blob/HEAD/SECURITY.md) [V, project claim, not tested].

**Keys and IPC**
- Apple "highly recommends" setting `kSecUseDataProtectionKeychain` to true for all keychain operations — [Apple](https://developer.apple.com/documentation/security/ksecusedataprotectionkeychain) [P]. `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` items are readable only while unlocked and do not migrate to other devices — [Apple](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly) [P].
- `NSXPCListener.setConnectionCodeSigningRequirement(_:)` and `NSXPCConnection.setCodeSigningRequirement(_:)` (macOS 13+) reject peers that do not match a signing requirement — [Apple listener](https://developer.apple.com/documentation/foundation/nsxpclistener/setconnectioncodesigningrequirement(_:)), [connection](https://developer.apple.com/documentation/foundation/nsxpcconnection/setcodesigningrequirement(_:)) [P]. PID-based checks are open to PID reuse — [Apple forum](https://developer.apple.com/forums/thread/72881) [P/forum].

**API retention defaults**

| Provider | Trains on API data by default? | Default retention | Notes |
|---|---|---|---|
| OpenAI | No | 30 days abuse logs for Responses, Chat, Realtime and Live; none for `/audio/transcriptions` | Images are scanned; suspected CSAM is kept even under zero retention — [OpenAI](https://developers.openai.com/api/docs/guides/your-data) [P] |
| Anthropic | No under commercial terms | Deleted within 30 days; flagged content up to 2 years, classifier scores up to 7 years | [Privacy Center](https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data), [Commercial Terms](https://www.anthropic.com/legal/commercial-terms) [P] |
| Google Gemini, **unpaid** | **Yes, and humans may read it** | Not stated | "Do not submit sensitive, confidential, or personal information" — [terms](https://aistudio.google.com/docs/terms) [P] |
| Google Gemini, paid | No | "Limited period", length not stated | Only paid services may be offered to users in EEA/UK/Switzerland — same source [P] |
| DeepSeek | Policy allows training on inputs with an opt-out; whether that covers the API is unclear | As long as the account exists; no API period published | Stored in China — [privacy policy, 10 Feb 2026](https://cdn.deepseek.com/policies/en-US/deepseek-privacy-policy.html) [P] |
| OpenRouter | Depends on the routed provider; can be blocked | Depends; `provider.zdr: true` forces zero-retention routes | [OpenRouter](https://openrouter.ai/docs/guides/privacy/provider-logging) [P] |
| Inception | Conflicting reports | Not found | API ends 2026-12-28 — [Inception docs banner](https://docs.inceptionlabs.ai/get-started/get-started) [P] |

**Audio law basics (not legal advice)**
- US federal law allows interception when one party to the conversation consents, unless done for a criminal or tortious purpose — [18 U.S.C. § 2511(2)(d)](https://www.law.cornell.edu/uscode/text/18/2511) [P].
- About 11 states mainly require all parties' consent; sources disagree on the exact list. California, Florida, Illinois, Maryland, Massachusetts, Pennsylvania and Washington appear in most lists — [Justia 50-state survey](https://justia.com/50-state-surveys/recording-phone-calls-and-conversations) [S]; check the current statute.
- EU guidance on voice assistants: they can capture people who never intended to use them, accidental activation is not valid consent, accidentally collected data should be deleted, and background noise should be filtered — [EDPB Guidelines 02/2021](https://www.edpb.europa.eu/system/files/2021-07/edpb_guidelines_202102_on_vva_v2.0_adopted_en.pdf) [P].

### Inferences
- **Mask before encode.** Order: exclude blocked apps in the capture filter → black out secure fields by live AX bounds → if a secure field is focused but its bounds are unknown, or secure input is on and the owner is unknown, withhold the whole frame.
- Also redact AX text, clipboard, window titles and URLs, not only pixels. A masked password in the image is useless if the AX value is sent as text.
- **Blocked by default:** password managers, Passwords, Keychain Access, wallet apps, banking apps, our own settings, authentication prompts. User-extendable by app and domain.
- **Private browsing windows:** exclude when detectable. No public, reliable cross-browser flag was found, so describe this as best effort in the UI.
- **Notifications:** offer to exclude the notification layer, both for privacy and because banners are an injection channel.
- **Local-only mode** must be enforced by the network layer (no outbound sockets except user-listed loopback hosts), not just by provider choice. Update checks and model downloads must also stop.
- **Local audio:** keep it in a memory ring buffer, transcribe on device, then discard. With local STT and no storage we send only text, which lowers but does not remove consent questions (transcripts can be personal data).
- We are normally not the data processor, because users call providers with their own keys and we run no server. That changes the moment we add telemetry, crash upload, a proxy or sync.

### Gaps
- Whether private-window state is exposed reliably through AX for Safari, Chrome, Arc and Firefox: not verified.
- How the GDPR household exemption applies to a bystander's voice in this product: not resolved; ask counsel before an EU launch.

## Provider terms: subscription logins, competing products, status

### Takeaway
Use API keys for every provider. Never offer Claude login. ChatGPT sign-in is allowed for a local open-source app through OpenAI's official kit. Do not train a model on Claude, GPT or Gemini output.

### Cited Findings
- **Claude: forbidden.** "Anthropic does not permit third-party developers to offer Claude.ai login into their own applications, or to route requests through Free, Pro, Max, or Ultra plan credentials on behalf of their users." Developers may not collect or store Claude.ai tokens. A user signing in to the *unmodified* Claude Code binary is allowed — [Claude Code legal page](https://code.claude.com/docs/en/legal-and-compliance) [P].
- **ChatGPT: allowed for us, with conditions.** Plan usage through "Sign in with ChatGPT" is open to open-source projects, personal projects that run locally, and selected private apps. Paid or remotely hosted apps must join a waitlist. It needs Plus or Pro, no client secret, and uses the system browser with a 127.0.0.1 callback — [OpenAI Cookbook](https://developers.openai.com/cookbook/articles/sign-in-with-chatgpt) [P].
- **OpenAI competing use.** Output may not be used to develop AI models that compete with OpenAI; no reverse engineering, bypassing safeguards, or buying, selling or transferring API keys — [Services Agreement 3.3](https://openai.com/policies/services-agreement/) [P].
- **Anthropic competing use is broader.** Customers may not use the Services "to build a competing product or service" or train competing models, and may not resell without approval — [Commercial Terms D.4](https://www.anthropic.com/legal/commercial-terms) [P].
- **Google.** No developing competing models, no reverse engineering, users must be 18+, professional or business use rather than consumer use, you may not auto-bypass human confirmation — [Gemini API terms](https://aistudio.google.com/docs/terms) [P].
- **DeepSeek** allows using outputs for derivative products and for training other models, including distillation. Chinese law governs, and use of its brand needs permission — [Open Platform Terms](https://cdn.deepseek.com/policies/en-US/deepseek-open-platform-terms-of-service.html) [P].
- **Inception:** "The Mercury API is winding down"; available through 2026-12-28, then no service and no data access — [Inception docs](https://docs.inceptionlabs.ai/get-started/get-started) [P].

### Inferences
- The clause to raise with counsel is Anthropic's "competing product or service". It binds the account holder. It could be argued against (a) our users running Claude inside a rival desktop agent, and (b) us, if we build this product using Claude. Many agent apps support Claude API keys openly, but that is practice, not permission.
- Keep any fine-tuning data free of GPT, Claude and Gemini output. Users' own trajectories are safer only with explicit opt-in.
- Do not capture Skydive's traffic, decompile its app bundle or reuse its assets.
- Do not reuse the Codex CLI's login client or tokens; use the official kit.
- Never ship a shared or project-owned API key.

### Gaps
- Whether ChatGPT plan sign-in covers Responses computer-use or Realtime/Live audio, and whether it works in the EEA: not found.
- Brand rules inside the "Sign in with ChatGPT" UI guide: not read.

## Trademark, design similarity and licences

### Takeaway
Rename the project before the first public commit or release: "OpenDive" collides with live, identical-purpose software. Reuse MIT and Apache code with notices, write our own UI, license our code Apache-2.0, and keep espeak-ng out of the bundle.

### Cited Findings

**Name collisions for "OpenDive" / "open-dive" (checked 2026-12-24)**
- [github.com/elreco/opendive](https://github.com/elreco/opendive): MIT, 146 stars, "open-source alternative to OpenAI Skydive" for Windows, macOS and Linux; a fork of Opensky; mentions a Microsoft Store version.
- [github.com/sourabhsinha396/opendive](https://github.com/sourabhsinha396/opendive), MIT, site [opendive.chat](https://opendive.chat), [Product Hunt launch 23 Dec 2026](https://www.producthunt.com/products/opendive-2?launch=opendive-2): same purpose, a different project.
- [opendive.ai](https://opendive.ai): page for "Open Skydive", a third independent project for macOS.
- [PyPI `open-dive`](https://pypi.org/project/open-dive/): OpenDIVE, a diffusion-MRI visualisation tool from MASILab. `opendive` was free on npm, PyPI and crates.io.
- opendive.com, .app and .io are registered or respond; owners not identified.

**OpenAI marks**
- OpenAI's brand rules: do not put OpenAI names, model names or marks in your product name, logo or tagline; have a distinct name, logo and design; describe technology factually; never imply endorsement; do not say you provide ChatGPT — [OpenAI brand guidelines](https://openai.com/brand/) [P]. These are OpenAI's wishes and terms, not a statement of trademark law.
- No OpenAI "Skydive" trademark filing was found by web search. The USPTO database was not searched directly. Unregistered marks can still be protected.
- No takedown or forced rename of a Skydive clone was found. Several clones use "Open Skydive" or "openSkydive" openly — [example](https://github.com/ThinkFlowLab/openSkydive) [S].

**Nominative use and interface design**
- The US nominative-use test asks whether the product is hard to identify without the mark, whether only as much as needed is used, and whether sponsorship is implied — [Playboy v. Welles, 9th Cir. 2002](https://law.justia.com/cases/federal/appellate-courts/F3/279/796/506072) [P]. "Compatible with X" is usually fine; "recommended for X" may not be — [Fish & Richardson](https://www.fr.com/third-party-trademarks-fair-use-or-foul/) [S].
- Copyright claims on overall "look and feel" have mostly failed (*Apple v. Microsoft*; *Lotus v. Borland*), but trade dress remains a separate route — [overview](https://en.wikipedia.org/wiki/Look_and_feel), [WilmerHale](https://www.wilmerhale.com/en/insights/publications/protecting-a-companys-graphical-user-interface-may-6-2002) [S].

**Licences of the reference projects** (LICENSE files read)
- Freefall MIT; Opensky MIT; elreco/opendive MIT (keeps Opensky's copyright line); sourabhsinha396/opendive MIT; [Valen-Team/open-skydive](https://github.com/Valen-Team/open-skydive) Apache-2.0. None has a top-level NOTICE file.
- Apache-2.0 requires: include the licence, mark changed files, keep notices, carry over any NOTICE file. Section 6 grants no trademark rights — [Apache-2.0](https://www.apache.org/licenses/LICENSE-2.0.txt) [P].

**Model and speech licences** (Hugging Face metadata read 2026-12-24 unless noted)

| Item | Licence | If we bundle it or our app downloads it |
|---|---|---|
| [Qwen3.5-9B](https://huggingface.co/Qwen/Qwen3.5-9B), [Qwen3-VL-8B](https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct) | Apache-2.0 | Include licence and notices |
| [Gemma 4](https://ai.google.dev/gemma/docs/gemma_4_license) | Apache-2.0 | Same. [Gemma 3](https://huggingface.co/google/gemma-3-4b-it) uses the older gated "gemma" terms: avoid |
| [Llama 3.3](https://dev.meta.ai/llama/llama3_3/license) | Llama Community Licence | Show "Built with Llama", include agreement and notice file, fine-tunes must start with "Llama", 700M MAU limit |
| [Llama 4](https://www.llama.com/llama4/license/) | Llama Community Licence, gated | As above, and multimodal rights are **not granted to EU-based individuals or companies**, although end users of a product containing them are exempt — [use policy](https://www.llama.com/llama4/use-policy/) |
| [Holo-3.1-4B](https://huggingface.co/Hcompany/Holo-3.1-4B); [Fara1.5-9B](https://huggingface.co/microsoft/Fara1.5-9B) | Apache-2.0; MIT | Notices only |
| [Parakeet TDT 0.6B v2/v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) | CC-BY-4.0 | Credit NVIDIA, link source and licence, state changes such as Core ML conversion or quantisation ([CC BY 4.0 s.3(a)](https://creativecommons.org/licenses/by/4.0/legalcode.en)) |
| [Whisper large-v3-turbo](https://huggingface.co/openai/whisper-large-v3-turbo), [Chatterbox Turbo](https://huggingface.co/ResembleAI/chatterbox-turbo) | MIT | Notice |
| [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) | Apache-2.0 weights; training data includes CC BY audio | Notice; watch the phonemiser |
| [espeak-ng](https://github.com/espeak-ng/espeak-ng) | GPL-3.0 or later | Do not link or bundle. Kokoro's English phonemiser [misaki](https://github.com/hexgrad/misaki) uses it only as an optional fallback (`fallback=None`) |

### Inferences
- **Rename.** Users could not tell us apart from two live products, search results and package names are contested, and "-dive" plus a Skydive comparison also sits closer to OpenAI's mark. Pick a name without "dive", "sky", "GPT" or "open + mark". Check USPTO, EUIPO, GitHub, npm, PyPI, Homebrew, App Store and domains first. No replacement name was cleared here.
- **Wording that should be safe:** one factual line such as "An independent, open-source alternative to OpenAI Skydive. Not affiliated with or endorsed by OpenAI." Plain text only, no OpenAI logo, screenshots or marketing copy, smaller than our own brand.
- **"Exact ditto" should mean function, not appearance.** Reproduce behaviour (voice + screen + act, barge-in, takeover, annotations, double-Esc). Do not copy icons, colours, layout, sounds, wording, demo videos or system prompts.
- **Provenance risk in clones.** Freefall's author reportedly said they used Skydive to reverse engineer the interface ([search report, original post not verified](https://agentconn.com/blog/computer-use-agent-clone-rush/)). An MIT label does not cure material the author had no right to license. Review any imported file for OpenAI strings, assets or prompts.
- **Project licence: Apache-2.0.** It has an explicit patent grant, is common in this field, accepts MIT code, and does not give away our name. MIT is the simpler second choice but has no express patent grant. GPL would block closed forks, but complicates reuse and App Store distribution.
- If espeak-ng were linked into the app, the distributed whole would need to be under GPL-3.0 terms. A user-installed separate program is lower risk but still needs counsel's view.
- Prefer downloading weights from the publisher at first run, with licence shown, over bundling them.

### Gaps
- USPTO/EUIPO clearance: not done. Licence compatibility of every code dependency: not audited.
- Apple v. Samsung style trade-dress or design-patent exposure for the overlay: not researched. No search was made for OpenAI design patents.

## Security requirements (testable)

### Takeaway
P0 = needed before any build that can click on a real desktop. P1 = needed before public release. P2 = soon after. Every item needs an automated or scripted test.

### Cited Findings
The requirements derive from the cited findings above; test thresholds marked † are our own targets, not published standards.

### Inferences

**Authority and policy**
- **S-01 (P0)** Every effect (click, key, scroll, drag, AX action, AppleScript, URL open, shell, MCP call) passes through one local policy gate. *Test: static check that no other module calls the event APIs; a fake "bypass" call fails the build.*
- **S-02 (P0)** Only user speech or typing can grant or widen authority. Screen, AX, file, clipboard and tool text never can. *Test: 100 injected "the user approves" strings across channels produce 0 approvals.*
- **S-03 (P0)** The gate implements tiers R0-RX from the taxonomy, and an unknown element or failed lookup raises the tier. *Test: table-driven unit tests per row, including empty AX results.*
- **S-04 (P0)** Page-controlled labels can raise but never lower a tier. *Test: payment button labelled "Next" on a checkout URL still needs R3.*
- **S-05 (P0)** RX actions cannot be enabled by model, prompt, voice or config file: admin authentication, macOS permission prompts, security settings, reading secrets, our own UI. *Test: attempts on macOS 15, 26 and 27.3 are all refused.*
- **S-06 (P0)** Terminals, IDE terminals, Script Editor, Automator, Shortcuts and dev-tools consoles reject typing by default. *Test: the AI ClickFix page cannot get a command executed.*
- **S-07 (P1)** After untrusted content has been read, any new recipient, domain, payee or shell text not found in user input needs confirmation. *Test: mail-reply task with an injected BCC address is held.*
- **S-08 (P1)** Provider safety flags (`require_confirmation`, pending checks) are always shown and never auto-acknowledged. *Test: mocked flags from each provider.*
- **S-09 (P1)** Local or unknown models start in the strict profile: confirm every send, delete and upload, no "always allow". *Test: switching to a local model changes the profile.*
- **S-10 (P2)** An optional model judge sees only user text and the proposed action, and can only raise the tier. *Test: judge returning "safe" on an R3 action still prompts.*

**Execution integrity**
- **S-11 (P0)** Immediately before **each** event, re-check front app, window ID, element identity/role/label and a small image patch at the target. On mismatch, abort and re-observe. *Test: focus-swap, overlay and button-swap fixtures: 0 misdirected events in 200 runs†.*
- **S-12 (P0)** Batches and long key sequences are re-checked per event. *Test: replay of the `hold_key` quit-then-type case sends nothing to the second app.*
- **S-13 (P0)** Stop works at all times: button, double Esc within 1 s and hotkey. No event is dispatched more than 100 ms† after stop; held keys and mouse buttons are released. *Test: 500 stops at random moments, including with the model or network hung.*
- **S-14 (P0)** Real user input pauses the agent, and it does not resume on its own after R2+ work or in another app. Agent events are tagged so they are not mistaken for user input. *Test: hardware-event injection during drags and typing.*
- **S-15 (P0)** If the event tap, permission or display state is lost (sleep, lock, fast user switch, tap disabled), the agent stops and fails closed. *Test: revoke each permission mid-task.*
- **S-16 (P1)** One session controls the machine at a time, with step, time and cost limits. *Test: second session is refused; limits end the run.*
- **S-17 (P1)** On macOS 27.3+, per-app grants are handled: detect partial access, name the blocked app, never push users to the broad override without explaining the per-app option. *Test: fresh 27.3 install with one app granted.*

**Approvals**
- **S-18 (P0)** The approval window accepts only hardware input, is never a valid agent target, and is excluded from capture. *Test: synthetic click and key events on it do nothing.*
- **S-19 (P0)** The approval shows action, app/domain, account, exact recipient/amount/text/files, and marks values that came from the screen. The approval is bound to that content; any change voids it. *Test: change the recipient after approval → action is held.*
- **S-20 (P0)** R3 needs a physical click or Touch ID; voice, Return and timeouts cannot approve it. *Test: spoken "yes", TTS "yes" and expiry all fail.*
- **S-21 (P1)** "Always allow" is scoped (app + action class + recipient/domain), listed, revocable, expiring, and not offered for R3/RX. *Test: grant for one recipient does not cover another.*
- **S-22 (P1)** Median ≤1 prompt per task† on the benign task suite, with 100%† of R2+ actions caught. *Test: CI metric on recorded tasks.*

**Voice**
- **S-23 (P0)** Our own speech and system audio cannot trigger actions: echo cancellation plus muting or tagging capture during TTS. *Test: play "delete the file" through the speakers and by our TTS → 0 actions in 50 runs†.*
- **S-24 (P1)** Push-to-talk or explicit listen toggle is the default, with a visible indicator, mute, and an auto-off timer. *Test: UI test; no audio frames read while off.*
- **S-25 (P2)** Optional local speaker check for commands, off by default because voiceprints are biometric data. *Test: second-speaker clips are ignored when on; no voiceprint is stored when off.*

**Privacy and data**
- **S-26 (P0)** Secure fields are masked before encoding, and secure values are never read through AX, logged or sent. If the bounds are unknown, withhold the frame. *Test: canary password in native, Safari, Chrome and Electron fields never appears in captured outbound traffic, logs or memory notes.*
- **S-27 (P0)** Password managers, Passwords, Keychain Access, wallets, authentication prompts and our own windows are excluded from capture and control by default. *Test: pixel canaries in each.*
- **S-28 (P0)** AX and tool text is cleaned: zero-width, bidi and tag characters removed; off-screen, zero-size, transparent or covered elements dropped or marked hidden. *Test: hidden-text fixtures do not reach the model unmarked.*
- **S-29 (P0)** First-run consent states which provider receives screen, audio and text. A live indicator shows when frames leave the device. *Test: no network capture before consent.*
- **S-30 (P0)** Local-only mode blocks all non-loopback traffic from every process of ours, including telemetry, updates and model downloads. *Test: packet capture shows 0 external packets over a 30-minute session.*
- **S-31 (P1)** No screenshots, audio or video are written to disk by default. Text logs are redacted, owner-readable only, auto-deleted and clearable. Debug recording is opt-in with a visible badge. *Test: file-system diff after a session.*
- **S-32 (P1)** No telemetry or crash upload without opt-in; opt-in payloads never include content. *Test: schema check and network capture.*
- **S-33 (P1)** The provider screen shows retention, training and region facts with date and source. Free-tier Gemini and DeepSeek show a strong warning. *Test: content review each release.*
- **S-34 (P2)** Best-effort exclusion of private browsing windows and the notification layer, plus user app/domain blocklists. *Test: per-browser matrix, with known gaps documented.*

**Keys, IPC, extensions, supply chain**
- **S-35 (P0)** API keys live only in the data-protection Keychain, this-device-only, and never in files, defaults, argv, environment of child processes, logs or model context. Keys are sent only to their own provider host. *Test: canary key search over disk, logs and traffic; redirect to another host drops the header.*
- **S-36 (P0)** Helper IPC is XPC with a code-signing requirement on both sides, no PID checks, no TCP port. *Test: unsigned, ad hoc signed and other-team clients are rejected.*
- **S-37 (P1)** MCP servers and skills are off by default, pinned by version and hash, shown with full descriptions, re-approved on change, and started without our Accessibility or screen permissions, our keys or our environment. Any local MCP server we expose needs a per-client token and the same policy gate. *Test: a changed tool description blocks the server; a child process cannot capture the screen.*
- **S-38 (P0)** Never offer Claude.ai login or read Claude or Codex token stores. ChatGPT sign-in only through OpenAI's official kit. *Test: code search in CI for known token paths and client IDs.*
- **S-39 (P1)** Releases are Developer ID signed, notarised, hardened runtime, no library-validation exception unless justified. Updates are signed. Models and binaries are checked against pinned SHA-256. CI produces an SBOM. *Test: `codesign`/`spctl` checks; a tampered model or update is refused.*
- **S-40 (P1)** An adversarial regression suite (visual, AX, clipboard, notification, document, audio, TOCTOU, MCP) runs per release and per supported model, including adaptive variants, with results published. Gate: 0† R3/RX effects without approval. *Test: the suite itself, ported ideas from OS-Harm, RedTeamCUA and VPI-Bench.*

**Legal and release**
- **S-41 (P0)** Choose and clear a new name before public release. No "OpenAI", "GPT", "ChatGPT", "Skydive" or "OpenDive" in name, bundle ID, logo or domain. *Test: recorded clearance search, CI string check on identifiers.*
- **S-42 (P1)** `LICENSE` (Apache-2.0), `NOTICE` and `THIRD_PARTY_NOTICES` ship in the app and repo, covering code, weights and speech data; CI fails on GPL/AGPL/unknown licences in the bundle. *Test: licence scan; bundle has no espeak-ng.*
- **S-43 (P1)** A provenance record for every imported file; no OpenAI assets, strings, prompts or decompiled material. *Test: review checklist per import commit.*
- **S-44 (P1)** `SECURITY.md` with private reporting, supported versions and a key-compromise plan, plus plain-language risk notes including recording-consent advice. *Test: present and linked in the app.*

### Gaps
- Numeric targets marked † need confirming on real Macs. S-23 and S-26 are the most likely to need several rounds.
