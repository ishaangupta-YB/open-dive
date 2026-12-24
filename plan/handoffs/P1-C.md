# P1-C handoff

**Built** (`Sources/OpenDiveModels`, no dependencies, Linux and macOS): `ModelFactory.client("provider:model", …)`; four formats (Chat Completions, Anthropic Messages, OpenAI Responses, Gemini Interactions), each a pure function from history to request; streaming over URLSession with retries; calibration; `KeyStore` and `Keychain`; one table of models, speeds and prices (`Catalogue.swift`).

**Proven**

| Acceptance | Command | Result |
|---|---|---|
| Four formats, one conformance suite | `swift test --filter OpenDiveModelsTests` | 53 tests pass (55 on macOS). Every conformance case runs on all four, through real sockets. The input is 20 scrubbed recordings of real replies, plus hand-written ones for refusals, cut-offs, 429/5xx and safety flags |
| Actions leave as soon as their arguments are complete | same | the action arrives while the server is still holding the reply open |
| Calibration | same, and live | live: Gemini over chat = grid of 1000; GPT, DeepSeek and Qwen = pixels; all then hit the target. Unclear = element ids only |
| Keys only to their own host | same | redirects are **refused**, not followed: the other server gets no request at all. Keychain round trip passes on the macOS runner |
| Live smoke test | `LIVE_MODELS=all swift test --filter LiveTests` | 8 of 8 pass, table below |
| The tests bite | 12 planted faults | 12 caught: retry after an action, follow redirects, always acknowledge OpenAI / Google flags, call unverified "Done", drop pictures singly, run an incomplete call, clamp points, ignore Retry-After, key to any host, accept a missed calibration, no turn record |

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

**Not proven**
- Never called: OpenAI, Anthropic, Google, DeepSeek and Groq directly, Ollama, LM Studio, llama.cpp. The three native formats were tested only through Sandbase, Haiku and Luna never on Vercel (free tier).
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
- Input cost is estimated early and corrected at the end, so the meter can go down slightly.
- The release build must check that keys are not in the login keychain.
- Coordinates are kept in the caches folder (`points.json`). Delete it to measure again.
