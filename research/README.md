# Research summary

Nine cited reports are in `notes/`. Our own measurements are in [spikes.md](spikes.md). Decisions are in [docs/adr](../docs/adr). What the user's test of 0.2.2 led to is in [phase-3b](phase-3b/README.md), with nine more notes; where it differs from what follows, it is newer.

## What Skydive is
OpenAI's agent inside the ChatGPT desktop app, launched on 14 December 2026. One private model watches a live video of the screen, hears raw audio, and acts while you are still talking. It uses your real pointer in the foreground and answers with on-screen bubbles and arrows, not speech. No public API offers the same model. → [01](notes/01-skydive-product-spec.md)

## What we can and cannot match

| | Skydive | Us |
|---|---|---|
| Features | 55 found and listed | All 55 planned |
| Reaction to a screen change | 178–276 ms (OpenAI's figure), 502 ms (one independent test) | **Not with a general cloud model.** Target ≤ 1.2 s; local commands ≤ 50 ms |
| Model choice | One | Any, including local |
| Cost | $100 plan, 5 h a week | Your key, or free locally |
| Hide apps from it | No | Yes, password managers by default |
| Unanswered review | Reportedly goes ahead | Cancels |
| Work in the background | No | Yes, where the app supports accessibility |

The speed gap is real, because no public model works on a continuous screen stream like theirs. Instant local commands, batched actions and accessibility reads narrow it.

## Where the open-source alternatives are weak
Freefall guesses pixels by default and reports success without checking. Open-Skydive auto-approves risky buttons outside English and Chinese. In Opensky the model can switch off its own approval prompt. None publishes a success rate on real Mac apps. → [02](notes/02-freefall-audit.md), [03](notes/03-open-skydive-opensky-audit.md)

## Your model questions

| Question | Answer |
|---|---|
| Llama? | Meta moved on to Muse models. Anything Ollama or llama.cpp serves will work |
| DeepSeek flash? | **Yes.** It sees images, is trained for computer use, and costs about $0.007 per 10-step task |
| Inception's diffusion model with a vision model? | **No.** Its API shuts down on 28 December 2026, and the design would be about 4–5 times slower per step (estimate) |
| OpenAI, Anthropic, AI SDK keys? | Yes. AI Gateway keys go through the OpenAI-compatible adapter |

→ [04](notes/04-cloud-models.md), [05](notes/05-local-and-diffusion-models.md), [06 voice](notes/06-voice-stack.md)

## Risks that could change the plan
1. **macOS 27.3** lets users allow single apps, and then drops our clicks silently. Both modes are designed for, but untested on 27.3. → [07](notes/07-macos-platform.md)
2. **The name OpenDive is taken** by at least two similar projects. → [09](notes/09-safety-privacy-legal.md)
3. **Prompt injection** beats most published defences, so safety is decided by code. → [09](notes/09-safety-privacy-legal.md)
4. **Vendor benchmark scores are inflated.** One model claimed 92 and scored 58 in a shared test. We decide on our own tasks. → [05](notes/05-local-and-diffusion-models.md), [08](notes/08-testing-sandboxes-evals.md)
