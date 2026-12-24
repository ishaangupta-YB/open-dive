# ADR-0004: Bring any model; four adapters; no diffusion model in the loop

**Status:** Accepted. The default model is provisional until the P1-E bake-off · **Evidence:** research/notes/04, 05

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

The research was done by a Claude model, which is a reason to distrust its own first pick. DeepSeek reports higher scores for less money. Our own tasks decide.

**Llama:** the Llama family has been superseded by Meta's Muse models, and Llama 4's licence excludes EU-based users from its vision features. Any model Ollama or llama.cpp can serve still works.

**Diffusion models: no.**
- Inception's Mercury API shuts down on 28 December 2026.
- Open diffusion models take an estimated 2.55 s per step against 0.55 s for one ordinary vision model. Actions are 14–30 tokens; diffusion pays off above roughly 220.
- Reopen only if the experiment in research/notes/05 passes: p50 ≤ 600 ms and accuracy within 2 points.

**Subscriptions:** never use Claude logins, which Anthropic forbids. ChatGPT sign-in only through OpenAI's official kit.

## Consequences
- Prices and model names change monthly, so they live in one data file, not in code.
- Below 36 GB of memory, local-only mode is honest about being limited: 2–4B models solved 8–10% of multi-step tasks.
