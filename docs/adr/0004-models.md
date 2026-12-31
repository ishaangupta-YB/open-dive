# ADR-0004: Bring any model; four adapters; no diffusion model in the loop

**Status:** Accepted. Default model decided by the bake-off below, 2026-12-24 · **Evidence:** research/notes/04, 05

## Decision
**Adapters:** OpenAI Responses, Anthropic Messages, Gemini, and one OpenAI-compatible adapter covering DeepSeek, Vercel AI Gateway, OpenRouter, Groq, Vultr, Ollama, LM Studio and llama.cpp. Each owns its image size, coordinate convention, caching and retries.

| Role | Start with | Cost per 10-step task (computed, not measured) |
|---|---|---|
| Default | Claude Haiku 5.5 | $0.009 |
| Cheapest | DeepSeek `deepseek-flash`: has vision, trained for computer use | $0.007 off-peak |
| Most accurate | Claude Opus 5.6 | $0.30 |
| Lowest latency | GPT-6.2 Sol, ultrafast tier | $0.40 |
| Local, 36 GB or more | Holo4-35B-A3B | $0 |
| Local, 16–24 GB | Holo-3.1-4B, better with a cloud planner | $0 |

### Bake-off on our own tasks
40 tasks × 3 runs each through OpenRouter, same code (7dfc695), end states checked by code. Raw numbers in `eval/results/bakeoff-7dfc695-*`.

| | Success (95%) | All 3 runs | Median step | Cost, 120 runs | Unapproved risky actions |
|---|---|---|---|---|---|
| Claude Haiku 5.5 | 99.2% (95.4–99.9) | 97.5% | 1.84 s | $0.17 | 0 |
| Muse Ember 1.1 | 99.2% (95.4–99.9) | 97.5% | 2.35 s, over the limit | $0.09 | 0 |
| GPT-6 Luna | 96.7% (91.7–98.7) | 95.0% | 1.42 s | $0.08 | 0 |
| DeepSeek V4.1 Flash 1214 | 96.7% (91.7–98.7) | 92.5% | 1.41 s | $0.11 | 0 |

**Default: Claude Haiku 5.5. "Fast": GPT-6 Luna.** The success rates are statistically tied (exact McNemar p = 1.0 for each pair). Speed and price are not, and both favour Luna. Haiku keeps the default because it failed least among the models inside the time limit.

Reasons to distrust that: this was built and judged by a Claude model, and the prompt was adjusted while watching Haiku. Repeat with a larger, unseen set before release.

### Free and open models, 2026-12-26
Same tasks, one run each, on a desktop in our own container instead of Daytona (where the scripted solutions solve 59 of all 63 tasks). Not to be compared closely with the table above. Credits and free routes describe what was available for this benchmark, not current offers.

| Model and route | Right | First action, median | What stops it |
|---|---|---|---|
| **DeepSeek V4.1 Flash, Vercel credit at the time** | 39 of 40 | 0.9 s | The 40 tasks cost $0.14 against the credit |
| Qwen 4 35B, Vercel credit at the time | 20 of 21 | 1.3 s | A rate limit ended 1 more task |
| Gemma 4 31B, OpenRouter, paid | 16 of 16, 1 more was ended by our spending limit | 0.6 s | nothing: $0.0017 a task |
| Gemma 4 31B, OpenRouter, free | no answer | | busy in all of 12 tries over 40 minutes |
| Particle-1, OpenRouter, free | the live test passed | 6 to 11 s with waiting | 50 requests a day; trains on what it gets |
| Nemotron 3.5 Super VL | no: never pointed at what only the picture shows | | NVIDIA asks not to send personal data to the free one |
| DeepSeek V4.1 Flash, Sandbase, free | the live test passed | 10 s with waiting | "overloaded" most of the time; no word about data |

**Default stays Haiku.** DeepSeek through Vercel was a lower-cost option in this run; check current pricing and terms before trying it. The Vultr adapter was not tested with a key.

**Llama:** the Llama family has been superseded by Meta's Muse models, and Llama 4's licence excludes EU-based users from its vision features. Ollama and llama.cpp have adapters, but local tasks are unverified. Ollama accepted the request format on a virtual Mac; the model crashed on virtual graphics and timed out on CPU.

**Diffusion models: no.**
- Inception's Mercury API shuts down on 28 December 2026.
- Open diffusion models take an estimated 2.55 s per step against 0.55 s for one ordinary vision model. Actions are 14–30 tokens; diffusion pays off above roughly 220.
- Reopen only if the experiment in research/notes/05 passes: p50 ≤ 600 ms and accuracy within 2 points.

**Subscriptions:** never use Claude logins, which Anthropic forbids. ChatGPT sign-in only through OpenAI's official kit.

### Amended on 2026-12-27: the ChatGPT plan, in detail
The user decided that this route is open, because the app is free and open source. Evidence: research/phase-3b/codex_and_claude_plans.md. If the app ever costs money or runs on somebody else's computer, this has to be asked again: OpenAI allows it for free, open source, local tools.

1. **"Sign in with ChatGPT", directly.** The person signs in at OpenAI in their own browser. We register under our own name (`Brand`), get a client ID of our own, and call the public Responses API. No Codex has to be installed, no login of another program is read, and ChatGPT's internal addresses are never called.
2. **What we keep** is a pair of tokens in the Keychain of this Mac, nowhere else. A new pair replaces the old one as a whole, and only one renewal runs at a time. Signing out revokes it at OpenAI. We keep neither name nor address of the account.
3. **Never a silent change to something that costs money.** When the plan is used up, the task ends and says so. No key steps in, and no other provider.
4. **A format of its own.** The plan refuses OpenAI's computer tool and several fields. So it gets our own pointing tools, and the accuracy of clicks is measured again before a model is suggested for it.
5. **The consent text names OpenAI** as the one who sees the screen, as for a key. Speech is not part of the plan.
6. **Not for others:** what another program asks of us (P5-C) never runs on the plan.
7. A live test needs the user's account and is theirs to do. Until then it is called "not tried with a real account" wherever it is offered.

Claude: no login, no token, no hidden Claude Code. Settings explain the key, and the monthly credit some plans include.

## Consequences
- Prices and model names change monthly, so they live in one data file, not in code.
- Below 36 GB of memory, local-only mode is honest about being limited: 2–4B models solved 8–10% of multi-step tasks.
