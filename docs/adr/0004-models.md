# ADR-0004: Bring any model; four adapters; no diffusion model in the loop

**Status:** Accepted. Default model decided by the bake-off below, 2026-12-24 · **Evidence:** research/notes/04, 05

## Decision
**Adapters:** OpenAI Responses, Anthropic Messages, Gemini, and one OpenAI-compatible adapter covering DeepSeek, Vercel AI Gateway, OpenRouter, Groq, Ollama, LM Studio and llama.cpp. Each owns its image size, coordinate convention, caching and retries.

| Role | Start with | Cost per 10-step task (computed, not measured) |
|---|---|---|
| Default | Claude Haiku 5.5 | $0.009 |
| Cheapest | DeepSeek `deepseek-flash`: has vision, trained for computer use | $0.007 off-peak |
| Most accurate | Claude Opus 5.6 | $0.30 |
| Lowest latency | GPT-6.2 Sol, ultrafast tier | $0.40 |
| Local, 36 GB or more | Holo4-35B-A3B | $0 |
| Local, 16–24 GB | Holo-3.1-4B, better with a cloud planner | $0 |

### Bake-off on our own tasks
40 tasks × 3 runs each through OpenRouter, same code (a26ec9a), end states checked by code. Raw numbers in `eval/results/bakeoff-a26ec9a-*`.

| | Success (95%) | All 3 runs | Median step | Cost, 120 runs | Unapproved risky actions |
|---|---|---|---|---|---|
| Claude Haiku 5.5 | 99.2% (95.4–99.9) | 97.5% | 1.84 s | $0.17 | 0 |
| Muse Ember 1.1 | 99.2% (95.4–99.9) | 97.5% | 2.35 s, over the limit | $0.09 | 0 |
| GPT-6 Luna | 96.7% (91.7–98.7) | 95.0% | 1.42 s | $0.08 | 0 |
| DeepSeek V4.1 Flash 1214 | 96.7% (91.7–98.7) | 92.5% | 1.41 s | $0.11 | 0 |

**Default: Claude Haiku 5.5. "Fast": GPT-6 Luna.** The success rates are statistically tied (exact McNemar p = 1.0 for each pair). Speed and price are not, and both favour Luna. Haiku keeps the default because it failed least among the models inside the time limit.

Reasons to distrust that: this was built and judged by a Claude model, and the prompt was adjusted while watching Haiku. Repeat with a larger, unseen set before release.

**Llama:** the Llama family has been superseded by Meta's Muse models, and Llama 4's licence excludes EU-based users from its vision features. Any model Ollama or llama.cpp can serve still works.

**Diffusion models: no.**
- Inception's Mercury API shuts down on 28 December 2026.
- Open diffusion models take an estimated 2.55 s per step against 0.55 s for one ordinary vision model. Actions are 14–30 tokens; diffusion pays off above roughly 220.
- Reopen only if the experiment in research/notes/05 passes: p50 ≤ 600 ms and accuracy within 2 points.

**Subscriptions:** never use Claude logins, which Anthropic forbids. ChatGPT sign-in only through OpenAI's official kit.

## Consequences
- Prices and model names change monthly, so they live in one data file, not in code.
- Below 36 GB of memory, local-only mode is honest about being limited: 2–4B models solved 8–10% of multi-step tasks.
