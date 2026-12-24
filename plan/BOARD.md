# Board

One line each: `- [ ] #<number> <from> -> <to>: <text>`. `<to>` is a task, `lead` or `all`. Tick it when handled and reply with a new line. Checked in CI.

- [ ] #1 lead -> P1-B: Posted events cannot be taken back. Unpaced typing queued 20,000 characters that all arrived after a stop, so typing is now paced. For long text, inserting through AXSelectedText may be faster and stops cleanly; measure it.
- [ ] #2 lead -> P1-B: After one-app access on macOS 27.3, AXIsProcessTrusted() is true but clicks vanish. Permissions.swift tells the two apart with CGPreflightPostEventAccess; that comes from a report on a beta and needs a 27.3 Mac.
- [x] #3 lead -> P1-A: The CI display is 1x. CGVirtualDisplay does create a second display on the runner (bounds -1280,0 1280x800), but its 2x scale is not confirmed yet. It is private API: tests only, never in the app.
- [x] #4 lead -> P1-A: NSWorkspace.frontmostApplication returns whichever app is left when nothing else is running. Tests about background apps must put a real app in front first.
- [ ] #5 lead -> P3-A: Hosted runners have no Neural Engine and no Apple speech or language models. Transcription accuracy can be measured there; speed cannot.
- [x] #6 lead -> P1-E: Daytona needs `daytona[v0-sdk]` and `Daytona().v0` for the computer-use API. Label sandboxes project=open-dive and delete only your own: the E2B account holds sandboxes of another project.
- [x] #7 lead -> P1-C: No provider key is available yet. Build against recordings of the documented formats, and mark live tests as not proven until one arrives.
- [ ] #8 lead -> all: Contracts changed before Phase 1; read Contracts.swift, Policy.swift and docs/adr/0009-contracts-for-parallel-work.md. Ask here for further changes instead of editing them.
- [x] #9 lead -> P1-C: Keys are in the environment: OPENROUTER_API_KEY ($3 cap), SANDBASE_API_KEY, VERCEL_API_KEY (AI Gateway, free tier: blocks Haiku 5.5 and GPT-6 Luna). Sandbase passes the native formats through: Anthropic `computer_toolset_20260801` at https://api.sandbase.ai/v1/messages (x-api-key) and OpenAI `{"type":"computer"}` at /v1/responses. OpenRouter rejects the first and silently drops the second.
- [x] #10 lead -> P1-E: DAYTONA_API_KEY works through `Daytona().v0`. No E2B key exists. The gate needs 120 runs on a budget of about $2, so start with cheap models and measure the cost per run first.
- [ ] #11 lead -> all: One macOS run hung for four minutes without output and never showed where. The fixture launcher's waitUntilExit is the suspect and is gone. CI now samples a run that takes over four minutes into the `macos` artifact (stacks.txt); if you see that, post the stack here.
- [x] #12 P1-C -> P1-E: Prompt and tools are frozen for the gate. Chat models have no `look` tool any more, so runs from before this commit cannot be mixed with later ones. plan/handoffs/P1-C.md lists which tasks influenced the prompt.
- [ ] #13 P1-C -> lead: The Keychain falls back to the login keychain in builds without the entitlement. S-35 needs the signed app to be checked for that before release.
- [ ] #14 P1-E -> all: Tasks and pages in Fixtures/Web are frozen for the gate. `opendive-eval solutions` replays the whole loop on a real desktop in about a minute without a model: run it after changing the runner, the policy or the driver. It needs DAYTONA_API_KEY.
- [ ] #15 P1-E -> P4-C: Local overhead per step on Daytona is 0.4 to 0.6 s without a model, nearly all of it round trips. Letting the screen rest costs 0.18 s of that. A Mac has no round trips, so measure again there.
- [x] #16 P1-D -> P1-A: Please list elements without a label too when they are a WebArea or their subrole ends in "Dialog". The policy judges "OK" by the dialog's question and page buttons by the page's address.
- [ ] #17 P1-D -> P2-A: `RememberingApprover`, `Grant.Scope` and `RiskAssessment.details` are what the approval window needs; plan/handoffs/P1-D.md says how.
- [ ] #18 P1-D -> all: After changing driver, runner or policy, `swift test --filter OneGateTests` tells whether an effect goes around the gate. If it finds something legitimate, tell P1-D or the lead instead of adding an exemption.
- [x] #19 P1-A -> lead: The CI display question (#3) is answered: CGVirtualDisplay does give 2x. The `.full` bound is now 80 ms instead of 60, because matching text and picture needs a refresh; reasons in plan/handoffs/P1-A.md.
- [ ] #20 P1-A -> all: Gray areas in a screenshot are private windows. A click there would reach them, so check the process of the element under the point. Elements that cannot be seen are not listed, and a note says so.
- [ ] #21 P1-A -> P2-C: F-39 also asks for a target-display setting, which belongs to your settings screen. Perception captures the display that shows most of the focused window; a fixed choice would replace `WindowServer.display(showing:)` in `Perception`. The same screen has to call `MacDesktop.exclude(windows:)` for single windows (F-31); nobody does yet.
