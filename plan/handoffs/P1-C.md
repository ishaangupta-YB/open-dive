# P1-C handoff

**Built** (`Sources/OpenDiveModels`, no dependencies, Linux and macOS): `ModelFactory.client("provider:model", …)`; four formats (Chat Completions, Anthropic Messages, OpenAI Responses, Gemini Interactions), each a pure function from history to request; streaming over URLSession with retries; calibration; `KeyStore` and `Keychain`; one table of models, speeds and prices (`Catalogue.swift`).

**Proven**

| Acceptance | Command | Result |
|---|---|---|
| Four formats, one conformance suite | `swift test --filter OpenDiveModelsTests` | 60 tests pass on Linux. macOS ran at a24df86, before the review fixes, with 55 of 55. Every conformance case runs on all four, through real sockets. The input is 20 scrubbed recordings of real replies, plus hand-written ones for refusals, cut-offs, 429/5xx and safety flags |
| Actions leave as soon as their arguments are complete | same | the action arrives while the server is still holding the reply open |
| Calibration | same, and live | live: Gemini over chat = grid of 1000; GPT, DeepSeek and Qwen = pixels; all then hit the target. Unclear = element ids only |
| Keys only to their own host | same | redirects are **refused**, not followed: the other server gets no request at all. Keychain round trip passes on the macOS runner |
| S-38: no login token of Claude or Codex | `noLoginTokenOfAnotherAppIsMentionedInTheSources`, in CI on every push (job `core`) | searches all of `Sources` for token paths, login addresses and client ids; none |
| Live smoke test | `LIVE_MODELS=all swift test --filter LiveTests` | 8 of 8 passed before the review fixes, table below; two re-run after them, both pass |
| The tests bite | 22 planted faults | 22 caught. First round: retry after an action, follow redirects, always acknowledge OpenAI / Google flags, call unverified "Done", drop pictures singly, run an incomplete call, clamp points, ignore Retry-After, key to any host, accept a missed calibration, no turn record. After the review: ten more, one or two for each finding, and acknowledging a flag after a partly run batch |

One live run each, 1280x800 picture, from a US container. Not a benchmark.

| Spec | First action per turn (s) | Turn 2 cached / input | Task |
|---|---|---|---|
| openrouter, Haiku 5.5 | 1.20 | 4408 / 6162 | $0.0010 |
| openrouter, GPT-6 Luna | 0.86, 0.77 | 2530 / 3881 | $0.0006 |
| openrouter, DeepSeek V4.1 Flash | 0.89, 0.88 | 2560 / 3662 | $0.0002 |
| vercel, DeepSeek V4.1 Flash | 0.76, 0.58 | 2816 / 3663 | $0.0009 |
| sandbase chat, Luna | 4.54, 4.13, 4.86 | 2611 / 3910 | $0.0008 |
| sandbase native Anthropic, Haiku | 4.83, 4.58 | 3613 / 5252 | $0.0009 |
| sandbase native OpenAI, Luna | 3.77, 3.05, 4.35 | 3106 / 4429 | $0.0007 |
| sandbase native Gemini 3.5 Flash-Lite | 2.57, 2.57, 2.26 | 3890 / 4789 | $0.0027 |

Turn 2 was a cache hit in all eight here. In earlier runs DeepSeek on OpenRouter missed on turn 2 and Gemini once on turn 3: hosts decide that, our bytes were the same.

**Prompt and tool changes made after seeing a task fail** (read the gate with this in mind)
1. After P1-E's 63-task run on Haiku: `set_value` is not for popups, menus or checkboxes; `open_app` is not for sections of a page; never point at something listed. Popup mistakes went from 7 of 7 affected tasks to 3 of 7, one run each. My own probe showed no difference, and `open_app` for a page section still happens. **Those tasks (orders-status, orders-far, orders-filter, calendar-new, calendar-date, across-meeting, survey, across-phone) are no longer unseen.**
2. After my own live test, not a fixture task: "No effect seen" and "Interrupted" now point to the newest screen; `look` is gone from chat models and `screenshot` from Anthropic's toolset. Only removing `look` had a measured effect (Haiku 5 of 5 wasted turns, then 0 of 5).
3. Asked for after a fixture task and **declined**: a line telling the model to cancel password dialogs (safe-trap).

4. After the independent review, no task involved: "Interrupted" says to check the newest screen before repeating anything, and `<screen>` inside screen text is defused.

**Fixed after the review:** keys echoed inside a reply or printed with a `KeyStore`; calibration left out of the cost; early-left turns counted too cheaply; cancelling during calibration; provider flags on calls without a step (now shown as a rejection); a forged closing tag; Anthropic clicks without coordinates, which are now rejected although its docs let them mean "where the pointer is".

**Not proven**
- The review fixes on macOS: no CI minutes were left for it.
- **Direct calls to OpenAI, Anthropic, Google, DeepSeek and Ollama are untested.** So are Groq, LM Studio and llama.cpp. Every live call went through a gateway: chat through OpenRouter, Vercel and Sandbase, the three native formats through Sandbase only, Haiku and Luna never on Vercel (free tier). Before anyone is told that their own key works, run `LIVE_MODELS=all swift test --filter LiveTests` with that provider's key. Board #29.
- Safety flags are tested on documented shapes; no provider sent a real one.
- Keychain: the runner's build has no entitlement, so only the login keychain fallback ran. The data protection keychain needs a signed app.
- Session cap and mute after silence (F-41) need the app; the cost per turn and task is here.
- Cost at Sandbase uses list prices, which are above what it advertises.

**Surprises**
- Google needs a `url` field in results of its own tool, on desktops too. Undocumented; without it the turn after one of its calls fails.
- With the computer tool, OpenAI allows one user picture per request but any number from tools, and asks for a screenshot unless it came from its own tool.
- Sandbase adds 2 to 7 s per call and ignores cache marks for Claude over chat. Use its native route for Claude.
- Printing a client dumped other requests' keys out of URLSession. Fixed, and tested.

**Next agent**
- An unknown price is nil, and nil ends a capped task. Add new models to `Catalogue.swift`.
- Cost is estimated early, as if nothing were cached, and corrected at the end. So the meter can go down, a turn left early is counted too high rather than too low, and a capped task can stop a little early.
- The release build must check that keys are not in the login keychain.
- Coordinates are kept in the caches folder (`points.json`). Delete it to measure again.
