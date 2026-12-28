# P3B-F: it thinks (begun)

**Done**
- *With thinking on, no provider refuses a long history.* Claude signs a thought together with all that was sent before it. `HistoryLimits` leaves old screens out, which changes that, and the older thoughts may then be refused with a 400. `HistoryLimits.cut` now also says since which round, and `AnthropicFormat` leaves out the thoughts from before (a run at the front may be taken away, those after stay valid). `ProviderClient` keeps the round in which "too long" was learned. Test: `noThoughtIsSentBackUnderAnotherHistory`, which keeps the server's book. Three planted faults are caught. **Not tried against Anthropic itself**: no key that costs nothing. OpenAI and Gemini have no such rule that we know of.
- Twelve short app guides (`Guides/AppGuides.swift`), off until whole tasks with them are better.

**Tried and left out**
- "Give the answer in the form asked for, and only what was asked" in the prompt: no difference with DeepSeek (`eval/results/answer-form-2026-12-27.md`, a very small sample).

**Not done:** effort by situation, the task record, the finish check, typing a sum into Calculator in one step.
