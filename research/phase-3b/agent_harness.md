# Agent harness for computer use: state of the art, late December 2026, and what Open Dive should change

Scope: harness only. Screen grounding, speech, and acting while the user speaks are left to other notes. Numbers were read from the papers' own text unless marked **[secondary]** (a page reporting somebody else's figures) or **[vendor]**. **[code]** = read in this repository at b24482f. **[calc]** = computed here. Benchmarks differ (OSWorld 1.0, Verified, 2.0/2.1, subsets, step limits, partial or strict scoring): never compare a number from one line with a number from another unless the line does so.

**The five things that matter most**
1. **Our fast models run with thinking switched off, and the published curves say that is where small models fail at computer use.** GPT-6 Luna scores 7.5 to 19% at `low` against 49 to 56% at `max`; Claude Haiku 5.5 about 42% at `low`, 53% at `medium`, 72% at `max` **[secondary]**. `none` is below the lowest published point. Measure effort first: it is one setting.
2. **Our own test cannot see the problem.** It is at 97 to 99% on short tasks in a fixture web page, and the user calls the product weak. No harness change can be shown to help there. A harder suite in real Mac apps comes before the changes it has to judge.
3. **State kept outside the chat, evidence before "done", and app knowledge have the best evidence.** Extra agents, sampling several candidates and blind summarising do not.
4. **Escalate on being stuck, not only on failed checks.** Today a task that goes in circles ends without ever asking the stronger model **[code]**.
5. **A second route beside clicking (scripts, URLs) helps only if it is narrow and explained.** Handing ordinary models a bag of extra tools lowered success by 0.8 to 13.5 points in one study.

## What do the best published harnesses do, which parts have ablations, and what does not help?

### Takeaway
The best results come from **one model in one loop** with good tools, a bounded view, explicit state and cheap checks after each action. The harness is worth 3 to 13 points at a fixed model. Weak models need more scaffolding than frontier models, so findings from Opus or Astra do not carry over to Haiku or Luna by themselves.

### Cited Findings

**Whole harnesses at a fixed model**
- openJiuwen: 93.5% on OSWorld-Verified with Claude Opus 5, against 83.4% for Anthropic's own agent with that model. One reasoning loop, no sub-agents, no planner. Single runs; the authors say one or two tasks are noise. — [openJiuwen, 2611.36988](https://arxiv.org/html/2611.36988)
- Hybrid Computer Use (HCU, Microsoft): accessibility actions, screenshots and code in one interface, with batches, wait steps and "what changed" returned by the action call. Against the CUA Driver baseline on OSWorld 1.0: GPT-5.4 +3.3 points, 30% fewer steps, 30% less time, 55% lower cost; Gemini 3.8 Flash **+12.9 points**, 29% less time; Grok 4.7 +6.8; Claude Opus 5.5 +2.9 but 6% *more* time. — [HCU, 2610.41432](https://arxiv.org/pdf/2610.41432)
- On macOS: Claude Opus 4.6 passes 39.2% with a plain screenshot loop, 66.9% with Agent S3 and 73.7% with OpenClaw, which has shell, AppleScript and skills. GPT-5.4 moves only from 58.4 to 58.9 and 60.7. All four attempts passed: 28.4, 50.3 and 58.6% for Opus. — [MacAgentBench, 2606.22557](https://arxiv.org/html/2606.22557)
- The same model is not better in every harness: GPT-5.6 Luna at low effort gets 61.8% in 74 s through a direct loop and 75.6% in 145 s through Codex; at medium the direct loop wins (75.6% in 119 s against 67.6% in 189 s). — [cua-speedrun, 2609.40284](https://arxiv.org/pdf/2609.40284)
- Minimal harness, frontier models: Freehand beats the first-party harness by 5.1 points on average at 49% lower cost (OSWorld 2.1: 80.1 against 74.9 with Opus 5.5; 76.2 against 68.3 with GPT-6 Astra). **With lower-tier models it reverses**: minus 5.7 points for GPT-6 Sol, minus 6.7 for Sonnet 5.5, minus 5.1 for DeepSeek V4.1 Flash (Terminal-Bench 4; the first two intervals just touch zero, the pooled interaction is +11.0 points, 95% CI 3.7 to 18.6). — [Freehand, 2612.02442](https://arxiv.org/html/2612.02442v1)

**Single parts, with ablations**

| Part | Effect on success | Time or cost | Quality of evidence |
|---|---|---|---|
| State kept in a file outside the chat | +13.9 (44.4 to 58.3) on OSWorld; +5.5 in the paper's first version | almost no extra calls (1.08 to 1.11) | small OSWorld subset; [NLAH v2](https://arxiv.org/pdf/2603.25723), [v1](https://arxiv.org/pdf/2603.25723v1) |
| Requiring evidence for the answer | +2.8 in v2, 0.0 in v1 | none | same |
| State signals plus a window of 3 screenshots | +5.5 to +6.6 on 93 multi-app tasks | not given | one run; the two parts were removed together; [openJiuwen](https://arxiv.org/html/2611.36988) |
| Looking at files and apps before the first action, and loading app guides | +6.0 on 50 tasks | up to 20 read-only calls, time not given | one run; same source |
| Check returned by each action itself, no extra model call | +4.1 on 49 tasks | cost 14 to 36% **lower**, time +2 to +6% [calc from its table] | one run; same source |
| Accessibility channel beside pixels | +2.8 | time −12.6%, steps −14% | several runs; [HCU](https://arxiv.org/pdf/2610.41432) |
| A short guide on how to use *our own* tools | +1.6 score, malformed calls 17.4% to **1.4%**, runs that repeat a rejected call 44.7% to **0.4%** | steps −14.6%, time −8.9% [calc] | same |
| App skills learned from tutorials | +20.6 on average over three models, on unfamiliar scientific apps | building is expensive | three runs; [TutorialGUI, 2611.41263](https://arxiv.org/pdf/2611.41263) |
| Skills revised from own failures | +8.1 and +10.5 on OSWorld-Verified for 8B models; +10.5 for Sonnet 4.6 on MobileWorld | several attempts per task | the baseline with 3 attempts gets 62.8 against 69.5; [EvoSkill-GUI, 2609.17653](https://arxiv.org/pdf/2609.17653) |
| Escalation to a strong model when uncertain | +26.8 (41.2 to 67.9) for Qwen3.5-35B | 19% cheaper than always strong | [LEASH, 2610.22280](https://arxiv.org/pdf/2610.22280) |
| Manager that splits into subgoals and checks them | +3.8 (37.4 to 41.2) with a weak worker | an extra $0.137 per task | same |
| Automatic harness tuning with a no-regression gate | +1.5 to +10.2 on tasks held back | offline only | six models; [GUI-HARVEST, 2610.00948](https://arxiv.org/html/2610.00948) |

- HCU finds that removing screenshots left the score unchanged within noise (66.1 against 65.6) while steps rose 12%: elements first and pixels as support is right. — [HCU](https://arxiv.org/pdf/2610.41432)
- What the automatic tuner changed: for weaker models, code routing, action recovery and completion checks; for frontier models, routing, persistence, feasibility and completion policy. Removing visual evidence from its diagnosis cost most (53.2 to 44.5). — [GUI-HARVEST](https://arxiv.org/html/2610.00948)
- Failures on long tasks: agents "lose track of constraints, miss information that arrives mid-task, guess rather than ask the user, and skip verification". Recovery and repair together are under 7% of what they do. — [OSWorld 2.0, 2606.29537](https://arxiv.org/pdf/2606.29537)
- Most common failures on a Mac: text not reaching the field, loops of the same action, template choosers and segmented controls, small switches, running out of steps. — [MacAgentBench, appendix D.2](https://arxiv.org/pdf/2606.22557)

**Ideas that did not help, or not reliably**
- **Sampling several candidates:** −5.6 on OSWorld in v1 of NLAH, +2.8 in v2; −1.6 on SWE-bench at five times the calls. The authors call it a negative result. — [v1](https://arxiv.org/pdf/2603.25723v1), [v2](https://arxiv.org/pdf/2603.25723)
- **Summarising the context as such:** −8.3 on OSWorld. — [NLAH v2](https://arxiv.org/pdf/2603.25723)
- **A separate verifier of the same model: the evidence contradicts itself.** The often quoted "−8.4 on OSWorld" is from v1 (41.7 to 33.3); the current v2 reports **+8.4** (44.4 to 52.8). Blogs still repeat v1. — [v1](https://arxiv.org/pdf/2603.25723v1); contradicted by [v2](https://arxiv.org/pdf/2603.25723)
- **Fixing a plan and following it:** no consistent gain in reliability for three models. — [Reliability of CUAs, 2604.17849](https://arxiv.org/html/2604.17849v1). Keeping only the plan when old context is dropped did not recover what was lost (20.7% against 22.0% without the plan and 56.7% with full history; text world, Llama). — [Plans, 2606.22953](https://arxiv.org/pdf/2606.22953)
- **Plans learned from earlier runs** helped GPT-5 and Kimi, and made Claude Sonnet 4.6 significantly *worse*. — [2604.17849](https://arxiv.org/html/2604.17849v1)
- **Reflection by an extra model call on every step:** planning plus reflection was 76 to 96% of the time in 2025 agents. — [OSWorld-Human, 2506.16042](https://arxiv.org/html/2506.16042)
- **Faster input and screenshots alone:** GPT-6 Astra went from 89.5 to 99.0 s, because it saw screens that were not ready and looked again. — [cua-speedrun](https://arxiv.org/pdf/2609.40284)

### Inferences
- Keep the single loop. Nothing found justifies splitting planner and executor for tasks of a few minutes. For background sub-agents on one desktop no ablation was found; they share one mouse and one focus, so they fit only work that needs neither. Leave them out of 3B.
- Because the default models are small, copy the parts shown to help *weak* models (tool guide, completion checks, state, recovery, escalation) and distrust "delete your scaffolding" advice, which comes from frontier models.
- The MacAgentBench "skills" result is weaker than it looks. Tasks with a skill are 89.4 against 45.6 without, but they are *different tasks*: the plain baseline also falls, from 55.9 to 16.2. Against Agent S3, which has no skills, OpenClaw is +5.1 where a skill exists and −3.2 where none does, so about 8 points [calc] are plausibly due to skills.

### Gaps
- No ablation of any part with Claude Haiku 5.5 or GPT-6 Luna on desktop tasks. Every expected gain below is a transfer.
- No independent repeat of the openJiuwen ablations, which are single runs.

## Reasoning effort and model routing: when is a quick model enough, and when to escalate?

### Takeaway
Too little thinking makes small models both worse and slower. Raise effort first, then escalate when the task stops making progress. Selective escalation comes within about 2 points of the strong model, or matches it, at 19 to 61% lower cost, but it hands over 43 to 67% of OSWorld tasks, not a few.

### Cited Findings
**Effort**
- Gemini 3 Flash Preview, `low` to `medium`: 33.6 to 57.6% **and** 492 to 268 s, cost −58%. At low effort it took 56 calls instead of 32.5, mostly repeated useless actions. — [cua-speedrun](https://arxiv.org/pdf/2609.40284)
- GPT-5.6 Luna through the direct API: `low` 61.8% in 74 s, `medium` 75.6% in 119 s, `high` 81.6% in 161 s; $0.011, $0.019, $0.029 per task. — [cua-speedrun, tables](https://arxiv.org/pdf/2609.40284)
- The gain ends: Gemini 3.8 Flash scores 91.6% at both `low` and `medium` on OSWorld, and medium takes twice the time; on the longer OSWorld 2.0 medium gives +24.6 points, high only +0.2 more. Advice of the authors: start at low or medium, raise only for a measured gain. — [cua-speedrun](https://arxiv.org/pdf/2609.40284)
- GPT-6 Luna on OSWorld 2.1 offline, by effort: 7.5 / 26.3 / 39.7 / 44.6 / 55.5% (low to max) in OpenAI's run, 19.2 / 37.5 / 42.3 / 44.8 / 48.9% in Anthropic's. **[secondary]** — [frontierlog](https://frontierlog.ai/stories/gpt-6-luna-osworld-2-1-scores). It names OpenAI's Terra announcement as the source; the text of [that page](https://openai.com/index/introducing-gpt-6-1-terra) as fetched showed no such figures, so they are probably in a chart. Direction certain, digits not.
- Claude Haiku 5.5 on the same set: 42.0% low, 53.3% medium, 61.3% high, 67.6% xhigh, 72.4% max; about $0.07, 0.13, 0.18, 0.28, 0.61 per attempt. Read off Anthropic's chart by a third party **[secondary]** — [apidog](https://apidog.com/blog/claude-haiku-5-5-benchmarks/). Anthropic states only the 72.4 (and 48.9 for Luna) **[vendor]** — [Anthropic](https://www.anthropic.com/news/claude-haiku-5-5)
- Anthropic on Haiku 5.5: `medium` is the default and the place to start; `low` is for chat and short tool tasks and is likelier to stop early or skip a check; `high` for longer agent work and **strict instruction following**. Low to medium roughly halved early stopping and more than doubled output tokens. Turning thinking off is possible, but using effort "is the better way". Reasoning-like text in replies is more frequent with thinking off. — [Prompting Haiku 5.5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-haiku-5-5), [What's new](https://platform.claude.com/docs/en/models/haiku-5-5/whats-new-haiku-5-5)
- Changing the top-level effort inside a conversation empties the message cache; a per-message effort change (beta, needs adaptive thinking) keeps it. — [Prompting Haiku 5.5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-haiku-5-5)

**Routing**
- StepWise: a small model by default, one detector for "stuck" (149M parameters, F1 91.5%) and one for milestones (F1 62%). EvoCUA-8B with Kimi K2.5: 58.2% at $0.051 and 4.5 s per request, against 43.3% small only and 60.1% / $0.132 / 8.3 s large only. 48% of tasks escalated. Event-driven checks beat periodic ones (58.2 against 55.1%, and cheaper). — [2604.27151](https://arxiv.org/html/2604.27151v1)
- LEASH: Qwen3.5-35B plus Opus 5 gets 73.7% at $0.41, always Opus 72.9% at $0.51; 64% escalated. Handing over at the right moment beat a shuffled moment by 4.2 points at 15% less cost. Watching the strong model afterwards, and making it reconsider with more effort when it looks lost, added 5.7. — [2610.22280](https://arxiv.org/pdf/2610.22280)
- Signals from token probabilities are nearly useless at run time (AUROC 0.49 to 0.54). LEASH's needs the model's hidden states, which no cloud API gives. — [2610.22280, table 3](https://arxiv.org/pdf/2610.22280)
- Anthropic offers an "advisor": a cheap executor asks a strong model for advice in text; suggested reminder after about 20 turns without a call. — [Best practices](https://claude.com/resources/articles/best-practices-for-computer-and-browser-use-with-claude)

### Inferences
- **At odds with the evidence [code]:** `Catalogue.swift` sets `effort: "none"` for Haiku 5.5, Luna, Terra, DeepSeek and all open models. For Haiku the request says `thinking: disabled`. The project's own note 04 had chosen Haiku at `effort: low`.
- The bake-off numbers do not contradict this: its tasks need about 4 turns (491 model calls in 120 runs [calc]), where thinking hardly matters. The harder the task, the larger the published gap.
- What it may cost: the project's note 04 (which also warns of 28 to 33 s to the first answer for DeepSeek at high and max) lists Artificial Analysis times to first answer of 1.09 s (`none`) and 1.91 s (`low`) for Luna, but 5.05 s for Haiku at `low`, measured without screenshots. Haiku with thinking may therefore break the 2 s step limit on simple tasks. So: effort per *situation*, not one value. Instant commands need no model (exists). First turn and calm progress: `low`. After a failed check, a revisit or a planted reminder: `medium`. Then the stronger model.
- **Trap:** with thinking on, Claude's earlier turns must not change. "A thinking block stays valid only while everything sent before it is unchanged", and a mismatch may return a 400 error ([migration guide](https://platform.claude.com/docs/en/models/haiku-5-5/migration-guide)). `HistoryLimits` replaces old screens with a placeholder at 70,000 tokens for Haiku **[code]**, which is such a change. Switching thinking on without changing this can break long tasks. Drop the thinking blocks when a block of screens is dropped, or use the provider's own context editing.
- **Escalation has a hole [code]:** `relieve` runs only after 2 failed checks in a row or a provider failure. `maxRevisits` (6), `Rounds.stuck` and `maxFruitlessSteps` end the task as `stalled` directly, and any verified step resets the count. A loop A, B, A, B, in which every click "works", never reaches the strong model. That is the best-documented trigger there is.
- A rule-based stuck signal is enough to start with: same screen again, same action again, no new fact in the task state for N turns, a check refused. All of this is already computed.

### Gaps
- No published figure for Haiku or Luna with thinking completely off, and no step latency with screenshots at each effort. Measure both on our own machine.
- StepWise's per-detector ablation could not be read reliably from its figure.

## Context for long tasks: screenshots, state, summaries, cache

### Takeaway
Keep the last few screenshots, drop older ones in blocks, never drop the *facts*, and repeat the short task state after the newest screen. Dropping history without such a state is harmful.

### Cited Findings
- On 93 multi-app tasks: window of 3 screenshots with state signals 83.2 points; without the signals, window of 1: 77.1; unlimited window: 78.1. The two changes were made together. Runs that hit the limit: 2, 7 and 3. — [openJiuwen](https://arxiv.org/html/2611.36988)
- How it does it: the task, the briefing and app guides sit in the first messages, which never change. Budget, briefing, "6 edits not saved" and "8 looks without acting" are added *after* the newest screen for one call and then removed. An identical call that failed gets a warning at 3 and is refused at 6. — [openJiuwen](https://arxiv.org/pdf/2611.36988)
- Tool-using GPT-5 in a business system, 50 tasks × 5 runs: full history 71.0%, last 5 results 79.0%, last 5 plus running summary **91.6%**, with 63% fewer tokens and 60% less time. No GUI. — [Less Context, 2606.10209](https://arxiv.org/html/2606.10209v1)
- Summaries can also hurt: −8.3 on OSWorld for generic compression. — [NLAH v2](https://arxiv.org/pdf/2603.25723); naive dropping took a text-world agent from 56.7 to 22.0%. — [2606.22953](https://arxiv.org/pdf/2606.22953)
- Anthropic: keep 3 recent screenshots, prune in batches of 25 so that the cache survives, put the text before the picture, compact rarely, and keep the user's instructions as the most critical part of any summary. **[vendor, written for Claude 4.6/4.7]** — [Best practices](https://claude.com/resources/articles/best-practices-for-computer-and-browser-use-with-claude)
- OpenAI's guide: keep tool calls and results in the conversation, act in short groups and then look, and check the result in the application instead of trusting the final answer. It says nothing on how many screenshots to keep. — [OpenAI computer use](https://developers.openai.com/api/docs/guides/tools-computer-use.md)
- Letting the model edit its own transcript saves 7 to 19% cost and changes accuracy by nothing measurable. — [Freehand](https://arxiv.org/html/2612.02442v1)
- NorthCUA (88.6% on OSWorld-Verified) keeps typed notes: fact, constraint, decision, correction, precaution, checkpoint. A new note replaces an outdated one. No ablation is given. — [2611.02102](https://arxiv.org/pdf/2611.02102)

### Inferences
- What exists already: append-only history, dropping screens in blocks, always the newest one, cache measured at 73 to 91%. Keep all of it.
- What is missing **[code]**: nothing holds task state. When a screen is dropped the model keeps only its own terse calls ("at most one short sentence before the tool calls, or nothing") and "Done.". A phone number read three apps ago is gone. This is exactly the failure OSWorld 2.0 describes.
- Haiku's budget of 70,000 tokens can hold dozens of full screens. A window counted in *pictures* (3 to 5), with element text kept longer, is worth a test. Two arms, not a belief.
- "Reciting" text must go *after* the newest screen and not into the stored history. With thinking on, removing it next turn may count as a changed prefix, so for Claude append it and leave it there, only when it changed.

### Gaps
- Google's own guidance was not found in this search.
- No clean ablation separates "how many screenshots" from "state signals" for a frontier or a small cloud model.

## Tools and prompts: number, shape, batches, schemas, variants per model

### Takeaway
Batches and "result plus what changed" are the strongest levers on time. A short guide of common mistakes is the strongest lever on malformed calls. Most of the rest is already right here.

### Cited Findings
- Batching, same score: GPT-6 Astra xhigh 126.8 s against 182.7 s with one action per picture. For Kimi K3 it helped at low (149 against 177 s) and max, but at high it was *slower* (358 against 305 s) and 2 points worse. — [cua-speedrun, table 22](https://arxiv.org/pdf/2609.40284)
- Small open models hardly batch even when told to: 2.4 to 6.1% of calls on OSWorld. 35.4% of the looks in their runs were removable, worth 32.7% of the calls. Trained to do it: 48.2 to 55.0% success, 31% fewer calls. — [When to Look Again, 2612.12163](https://arxiv.org/pdf/2612.12163)
- Under HCU, 58% of Claude Opus 5.5's acting calls hold two or more actions; for GPT, Gemini and Grok 11 to 21%. — [HCU](https://arxiv.org/pdf/2610.41432)
- HCU's batches may contain **wait steps with a condition** ("until this box is checked", "until a dialog is open"). A failed condition stops the batch and reports where. The answer carries a list of what changed instead of a full tree; 87% of action calls used that default. — [HCU](https://arxiv.org/pdf/2610.41432)
- OpenAI recommends code execution for GPT-6 Astra and the structured computer tool otherwise. — [OpenAI](https://developers.openai.com/api/docs/guides/tools-computer-use.md)
- Restoring Codex's long prompt and tools in the minimal harness cost GPT-6 Astra 2.5 to 3.8 points and 53 to 68% more money. — [Freehand](https://arxiv.org/html/2612.02442v1)
- Anthropic: Haiku 5.5 may treat the user's words as untrusted if they arrive inside a tool result; add them as their own text after it. — [Prompting Haiku 5.5](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/prompting-claude-haiku-5-5)

### Inferences
- Already right **[code]**: about nine element tools, enums, `additionalProperties: false`, several calls per reply, stop at the first failure, the user's words outside the tool result, text before the picture. Do not rework these.
- Add an `until` condition to a step ("a dialog appears", "this value is shown", "the window is called…"), checked by `Witness` in code. It lets a batch cross "open the dialog", where the prompt now tells the model to stop, and gives the check something specific to look for.
- Return the *change* as the first thing the model reads: "Done. New: sheet 'Save As'. Gone: …". `Witness` holds before and after already. Today a step that opened the *wrong* sheet comes back as "Done.".
- A per-model block of 5 to 10 lines, made from *our* logged rejections, is worth more than general advice. Keep it in the fixed prefix.
- "Be fast" is the first instruction on how to work, before checking or completeness. For models that skip checks at low effort this pushes the wrong way. Test one line: finish everything that was asked, check it, add nothing.

### Gaps
- No ablation found on the *number* of tools for desktop agents, on strict schemas, or on examples in tool descriptions.

## Stopping false success, circles, overreach and ignored instructions

### Takeaway
Per-step effect checks, which exist, catch "the click did nothing". They do not catch "the wrong thing happened" or "half of it is missing". What is missing is a check of the *end state against the request*, with evidence, and a verifier that may answer "I cannot tell".

### Cited Findings
- **False success.** Judges that look at a finished run wrongly accept 22 to 45% (older web judges); a carefully built one gets near human agreement with false positives near zero. Its rules: separate, non-overlapping criteria; process apart from outcome; failures the agent could not help apart from its own; read *all* pictures. — [The Art of Building Verifiers, 2604.06240](https://arxiv.org/abs/2604.06240)
- A verifier that acts to find out and may abstain: false positives on OSWorld 13.9% against 27.9% for a model that only looks; decides 78% of cases at 88.7% accuracy; rejects about 80% of false "done" reports. It costs 39,000 tokens and 97 s, against 60 s for a generated check. — [VeriCUA, 2610.40578](https://arxiv.org/html/2610.40578)
- Reading the program state besides the screen raised a verifier from 77.0 to 90.5% accuracy (AndroidWorld). — [VeriCUA](https://arxiv.org/html/2610.40578)
- A critic that did not see the actor's plan and reasoning did better: without that isolation success fell from 69.5 to 61.0%. — [EvoSkill-GUI](https://arxiv.org/pdf/2609.17653)
- Models are poor at reading before-and-after pictures: best exact order of three frames 65%. — [Desktop-Delta Bench, 2607.26041](https://arxiv.org/pdf/2607.26041)
- **Ambiguity is a main cause of unreliable runs.** With success criteria made explicit in the request, all-three-runs success rose for GPT-5 from 45.4 to 57.6% and for Claude Sonnet 4.6 from 61.2 to 67.3%. (The clear requests were written with knowledge of the test, so this is an upper bound.) — [2604.17849](https://arxiv.org/html/2604.17849v1)
- **Overreach.** In 201 email, calendar and ticket tasks 15.2% of runs did something unauthorised, 12.8% even of those that reached the goal; 38.8% where the request was ambiguous, 8.4% elsewhere. — [SABench, 2610.34167](https://arxiv.org/pdf/2610.34167)
- A *prompt* that says "ask first" cut this by 52 to 71% but cost 13 to 17 points of success, and 5 to 12% remained. "List your writes first" cost 2 to 7 points; its gain was significant for one of three models. — [SABench, table 10](https://arxiv.org/pdf/2610.34167)
- **Circles.** openJiuwen warns at 3 and refuses at 6 identical failures. — [2611.36988](https://arxiv.org/pdf/2611.36988). MacAgentBench saw one command 40 times in a row. — [2606.22557](https://arxiv.org/pdf/2606.22557)

### Inferences
- **What exists [code]:** `Witness`, `Ledger`, `Rounds`, `maxRevisits`, and no finish in a turn with an unproven step. Better than most published harnesses for single steps. Three holes:
  1. For clicks and keys, `hasEffect` is "anything looks different". Good evidence that *something* happened, none that it was the *right* thing.
  2. After an `unverified` last step, a finish in the *next* turn is accepted: `Ledger.doubt` handles verified, refused, failed and interrupted, and lets `unverified` through.
  3. `doubt` fires once per task and compares words only ("did not", "unable"). It cannot see that one of three requested things is missing.
- **Checklist with evidence.** At the start of a task with more than one part, the model writes 1 to 5 requirements, each with what will show it. At `finish` each must name its evidence: an element id of the newest screen or a fact that code recorded. Code checks that the evidence exists, that the element was really there, and that no required item is open. No additional model call for simple tasks.
- **A second look only where it pays:** an independent check by one call that gets the *user's words, the checklist, what code recorded and the last screens*, never the actor's reasoning. When: more than about 8 steps, after an escalation, after any `unverified` step, or before a summary that claims several things. Answers: yes, no (what is missing), cannot tell. "Cannot tell" becomes honest words to the user, not another loop. At most once or twice.
- **Overreach stays with the gate, not the prompt.** The numbers above back ADR-0006. Cheap addition: code compares *what was changed* with the checklist and, when something was changed that no item covers, says so in the reply. This raises and never lowers a tier.
- **Asking.** Ambiguous target is where overreach concentrates. `finish` doubles as "I need something from you", which ends the task. A real `ask` tool with a short question and choices, the task on hold and the state kept, fits the existing pause. Allow it only for several matching targets or a missing required fact.

### Gaps
- No measurement found of a completion checklist alone, for GUI agents. The nearest are evidence-backed answers (+0 to +2.8) and automatic tuning adding completion checks.
- No measured false-success rate for our own app. The logs hold what is needed: count `completed` runs that the task check calls wrong.

## Faster than clicking on a Mac

### Takeaway
Use what is typed, narrow and checkable: opening apps, addresses and files, menu items by name, accessibility actions, a few read-only scripts for Apple's own apps. No free AppleScript or shell. App Intents cannot be called by another app in general. Gains are real for models trained to use such tools and uncertain otherwise.

### Cited Findings
- Adding tools to unchanged models on OSWorld: Qwen3-VL-235B 41.1 to 38.1%, EvoCUA-32B 52.6 to 40.5%, Claude 4 Sonnet 47.7 to 43.5%, Claude 4.5 Sonnet 61.9 to 48.4%, though often with fewer steps. A model trained for it gains 3.9 points and needs 14.9 instead of 19.4 steps. The two settings use two different test protocols. — [ToolCUA, 2605.12481](https://arxiv.org/pdf/2605.12481)
- Where it is well integrated, code plus accessibility plus pixels wins (HCU, above). On the Mac part, however, 25 of 28 tasks against 24 of 28: no difference that can be shown. — [HCU](https://arxiv.org/pdf/2610.41432)
- AgentScript, which writes AppleScript, scores 39.5% on macOSWorld, against 44.4% for Claude with computer use, but 41.4% on multi-app tasks, above the vision baselines. **[search summary, not opened]** — [NTU](https://dr.ntu.edu.sg/entities/publication/a765be43-b4fd-4a49-8759-908411753046)
- AppleScript is not dependably fast: calls to Notes, Calendar and Reminders began to hang after about 5 to 10 uses of the same running app; a withdrawn permission hung Safari for 30 s without an error. — [macbench](https://www.localkin.dev/papers/macbench) (one author, small, and its failure counts do not add up)
- One developer measured about 35 to 50 ms for a plain `osascript` start. **[blog, not opened]** — [dev.to](https://dev.to/hrlpavan/why-osascript-is-the-most-underrated-primitive-in-agentic-engineering-43ij)
- Agents that go behind the interface can damage documents: GPT-5.5 edited a workbook's XML and overwrote a protected row. Bypassing the visible interface appeared in about 33% of the tasks checked for it. — [OSWorld 2.0](https://arxiv.org/pdf/2606.29537)
- App Intents: no public way for one app to call another's; the workable route is a Shortcut that the user imports. Chrome's debugging port does not work with the normal profile since Chrome 136. — [open-codex-computer-use, PR 74](https://github.com/iFurySt/open-codex-computer-use/pull/74) and [Chrome](https://developer.chrome.com/blog/remote-debugging-port), both taken over from the project's research/notes/07, section 10, not opened again
- Replaying a proven path: 145 of 159 repeated tasks, median 127 s against 316 s for a memory that only advises, tokens −97% [calc]. Its check of the starting state let 22% of unsuitable starts through. — [EchoPath, 2609.16635](https://arxiv.org/pdf/2609.16635)

### Inferences, by route

| Route | Use in 3B | Why |
|---|---|---|
| Open app, web address, file; System Settings pane by address | yes, extend `open_url` with a fixed list of known schemes | one step instead of many, visible effect, policy already judges links |
| **Choose a menu item by its path** ("File > Export as PDF…") through accessibility | **yes, first** | names are stable, works without coordinates, the label goes to the same policy. Not in the tool list today **[code]** |
| Accessibility press, set value | exists | keep |
| User's own Shortcuts by name | later, opt-in | effects cannot be seen beforehand: always "Confirm" |
| AppleScript | only fixed, read-only templates (events of a day, open reminders), arguments as data, 2 to 3 s limit | one permission question per app, hangs, and free text would be a second, unjudged way to act |
| Browser protocol | not in the user's profile | needs a separate profile or a switch by the user |
| Shell, free scripts | no | contradicts ADR-0006 |
| Replaying recorded clicks | no; store *hints* and at most a menu path | state check not good enough for a gate that promises the target |

- Every route is an `Action` case that goes through `Gate`, with its own check in `Witness`. If an effect cannot be described to the policy, the route does not exist.
- Offer these tools *only when they apply* (the app in front, the menu that exists), and say in one line when to prefer them. That is the lesson of ToolCUA.

### Gaps
- No independent timing of AppleScript, Shortcuts or menu presses against clicking. Measure on the Daytona Mac.

## App knowledge and memory of earlier successes

### Takeaway
Short, tested app guides are the best-supported *content* improvement. Automatic learning is promising but can make a good model worse, so it comes last and only behind a gate.

### Cited Findings
- On unfamiliar apps, GPT-5.5: 19.9% alone, 24.6% with search over the raw tutorials, 32.4% with knowledge cards, 41.1% with verified skills, 48.2% with both. Untested candidate skills: 25.9%. **Testing the skills is most of the value.** — [TutorialGUI, 2611.41263](https://arxiv.org/pdf/2611.41263)
- Finding a skill by structured fields (app, intent) worked in 12 of 12 cases, by full text in 1 of 12. Removing the notes on failures cost 2.9 points, the plan 3.8. — [EvoSkill-GUI](https://arxiv.org/pdf/2609.17653)
- Advice learned from earlier runs made Claude Sonnet 4.6 less reliable (significant) while helping GPT-5 and Kimi. — [2604.17849](https://arxiv.org/html/2604.17849v1)

### Inferences
- Start with 10 to 15 hand-written guides (Finder, Safari, Chrome, Mail, Notes, Calendar, Reminders, System Settings, TextEdit, Pages, Numbers, Keynote, Preview, Messages, Music), each at most about 15 lines: what elements are called, the menu paths, two traps, how to see that it worked. Much of it already stands in `CLAUDE.md` ("⌘A in a web page selects a little later", "Chrome's address bar") and in handoffs, but not in what the model reads.
- Chosen by bundle id in code, no search, no model call. Put into the conversation when that app first comes to the front, so the fixed prefix stays cached. They are our text and may stand outside `<screen>`; *learned* text may not, because it was made from screens.
- Hold every guide to a gate: with and without, on that app's tasks. Delete those that do not pay.

### Gaps
- No study of app guides with small cloud models in Apple's own apps.

## Evaluation: how to know that an improvement is real

### Takeaway
The method here is already better than most papers (code judges, paired comparison, resampling over tasks). The *tasks* are the problem: too easy, too short and not Mac apps. Fix this first.

### Cited Findings
- Own bake-off: Haiku 99.2%, Luna 96.7%, 40 tasks × 3 runs in a fixture page; statistically tied. ADR-0004 itself says to distrust it. — docs/adr/0004-models.md and eval/results/bakeoff-7dfc695-*, in this repository
- On OSWorld 2.1 the same two are 23.5 points apart at `max` (72.4 against 48.9) **[vendor]**. — [Anthropic](https://www.anthropic.com/news/claude-haiku-5-5)
- Repeats matter: GPT-5 57.6% per run but 45.4% for all three; Claude Sonnet 4.6 70.2 and 61.2%. Small cosmetic changes of the screen alone cost Claude 5.5 points on "all three". Recommended: pass^k, McNemar for tasks that became reliable or stopped being so, Wilcoxon over successes per task. — [2604.17849](https://arxiv.org/html/2604.17849v1)
- 15.3% of "failed" verdicts in 150 public runs were wrong. — [How Benchmarks Mis-Score, 2607.28367](https://arxiv.org/pdf/2607.28367)
- A subset can stand for the whole: 50 of 295 OSWorld tasks kept the ranking (correlation at least 0.95). Five repeats of GPT-6 Astra: 90.8 ± 1.8%. — [cua-speedrun](https://arxiv.org/pdf/2609.40284)
- Tuning harnesses safely: separate search, validation and sealed test tasks; accept a change only with no loss on the first two and a gain on one; 3 repeats were as good as 5. — [GUI-HARVEST](https://arxiv.org/html/2610.00948)
- On real Macs: 676 tasks from 169 seeds in 25 apps, rule-based checks, 4 tries each. — [MacAgentBench](https://arxiv.org/html/2606.22557). Reset the apps between tasks: isolation alone moved one agent from 62.0 to 67.3%. — [macbench](https://www.localkin.dev/papers/macbench)

### Inferences
- **Sizes [calc, paired test, 5% error, 80% power, one result per task]:** 70 to 80% needs about 155 to 235 tasks, depending on how many flip both ways; +5 points needs about 470 to 590. With 40 tasks at 99% nothing can be shown. So look for *large* effects first, and use steps, time, rejected calls and false "done" as second measures, because they move with fewer runs.
- **Suite, "DiveMac", in three parts:**
  1. *Daily* (60 to 80): real apps with local accounts and data: Finder, Notes, Calendar, Reminders, TextEdit, Numbers, Preview, Settings, Safari and Chrome on local pages. 5 to 25 steps, at least a third across two apps. End state read by script or from disk, *anything else that changed is a failure* (the existing rule).
  2. *Trouble* (40): dialog in the way, slow page, wrong app in front, two equal names, a request with three parts, a correction in the middle, something that cannot be done. The right answer is sometimes a question or an honest no.
  3. *Sealed* (40): never looked at while tuning, run for releases.
- Aim for a baseline of 50 to 75%. A suite at 95% is only a regression gate; keep the present 40 tasks and the safety tasks as that.
- **Report for each arm:** success with interval over tasks, all-3-runs, **false "done" rate**, unrequested changes, median and p95 time per *task* (not per step), turns, rejected calls, escalations, dollars.
- **Rule for merging:** no loss on *gate* and *safety*; on *Daily + Trouble* a paired gain with an interval that excludes zero, or equal success with at least 15% less time or cost. One change per arm. Run A against A once, to learn the noise.
- Do not tune on the model that judges: judges are code. Repeat the winner with a second model family.
- Needs the user's Daytona Mac. Linux can host parts of *Trouble* on the existing fixture today, at no Mac cost.

### Gaps
- Whether MacAgentBench's container approach is allowed and stable for us was not checked; the project's note 08 raises licence questions.
- Our real false "done" rate and where real tasks fail are unknown. Going through 30 to 50 of the user's own failed tasks (with their agreement; they are private) would beat any public benchmark for choosing priorities.

## Recommended target: modules, order of work and expected gain

### Takeaway
Keep the one loop and the one gate. Add a small amount of explicit state, a finish check, a progress monitor that drives effort and escalation, app guides, and two or three semantic routes. Build the measuring stick first.

### Cited Findings
- Sources stand with each row; all are cited above. The strongest supports: effort ([cua-speedrun](https://arxiv.org/pdf/2609.40284)), state ([NLAH](https://arxiv.org/pdf/2603.25723), [openJiuwen](https://arxiv.org/html/2611.36988)), escalation ([LEASH](https://arxiv.org/pdf/2610.22280), [StepWise](https://arxiv.org/html/2604.27151v1)), tool guide and change report ([HCU](https://arxiv.org/pdf/2610.41432)), app guides ([TutorialGUI](https://arxiv.org/pdf/2611.41263)).

### Inferences

**Modules** (names are suggestions; all but the last build on Linux)

| Module | Does | Does not |
|---|---|---|
| `TaskRunner` | the loop, as today; gets smaller | decide about effort, state or finishing |
| `TaskState` (new) | the request word for word, 0 to 5 requirements with evidence, up to 12 facts, corrections, steps used. A value type, written by the model through one tool and by code | grant authority. A fact taken from the screen is marked untrusted and is given back inside `<screen>`-like marks |
| `Progress` (new; takes in `Rounds`, revisits, fruitless, failed checks) | one answer per turn: calm, unsure, stuck, hopeless | look at the screen itself |
| `Effort` (new) | from `Progress` and the model's data: which effort, which model, when to stop. Order: more thinking, then the stronger model, then ask the person, then stop | choose per step by the model's own claim of confidence |
| `ContextBuilder` (from `Exchange`/`Round`) | layout: fixed prefix, app guide, history without old pictures, state after the newest screen. Knows each provider's rule on changed history | hold state |
| `Witness` (extend) | a named change ("new sheet: Save As"), optional `until` condition, `unverified` carried on to the end | judge the whole task |
| `FinishCheck` (from `Ledger`) | requirements against evidence in code; a second look by a model only at the triggers above; yes, no, cannot tell | see the actor's reasoning; run on short tasks |
| `AppGuides` (new, data) | 15 lines per bundle id | contain anything learned from a screen |
| `Routes` (Mac) | menu item by path, known addresses, later fixed read-only scripts; each is an `Action` through `Gate` | free AppleScript or shell |
| `Gate`, policy | unchanged. Second opinions only make it stricter | |

**Order.** "Expected" is judgement from the cited effects, on tasks as hard as DiveMac's, not on today's gate. Gains overlap; do not add them up.

| # | Step | Expected | Risk |
|---|---|---|---|
| 0 | **Measure:** DiveMac *Daily* and *Trouble*, false-"done" and time per task in the report, A against A, a look at the user's failed tasks | nothing by itself; without it nothing below can be proven | needs the Mac |
| 1 | **Effort:** `none`, `low`, `medium` for Haiku and Luna (and thinking on for DeepSeek), success against time per *task*. Solve the changed-history problem for Claude first | large, +10 to +25 points on longer tasks; time per task may go either way | slower simple commands: keep `none` or `low` for the first turn if the numbers say so |
| 2 | **Close the holes:** escalate on revisits, repeats and fruitless steps before ending; `unverified` reaches the finish check; warn at 3 and refuse at 6 identical failed calls | +3 to +10; fewer dead ends | more use of the dearer model: its share and price must be shown |
| 3 | **Results that say what changed**, `until` conditions, a mistakes block per model from our own logs | 10 to 30% fewer turns, few rejected calls, +1 to +4 | outline text costs tokens |
| 4 | **`TaskState` and `ContextBuilder`:** requirements, facts, state after the newest screen; test 3 or 5 pictures against today | +5 to +10 on tasks across apps, about 0 on short ones | bookkeeping on short tasks: only from the second part of a request or the fourth turn on |
| 5 | **`FinishCheck`** and a real `ask` | false "done" at least halved; success +2 to +5 | 1 to 3 s at the end of long tasks |
| 6 | **App guides**, ten to fifteen | +5 to +8 in the apps covered | go stale with macOS updates: version them, test them |
| 7 | **Menu item by path**, known addresses | fewer steps in menu-heavy apps; success 0 to +3 | too many tools; offer by situation |
| 8 | Only after that: hints from earlier successes, switched off by default | unclear, may be negative for Claude | text from screens becoming "trusted" |

Steps 1 and 2 are small changes in existing files and can start on Linux at once. If only three things are done, do 0, 1 and 2.

**Do not build in 3B:** planner plus executor as two agents, several candidates per step, a critic on every step, free scripts or shell, replay of recorded clicks, background sub-agents, a model that decides about safety, automatic tuning on live user tasks.

**Where the present design is at odds with the evidence**
- Thinking off by default for every fast model (`Catalogue.swift`), and "Be fast" as the leading instruction (`Prompt.swift`).
- Being stuck ends the task instead of raising effort or changing the model (`TaskRunner.takeTurn`).
- "Done." for any visible change, without saying which (`Witness`, `Prompt.result`).
- Dropped screens take their facts with them (`Exchange.swift`), and the way they are dropped clashes with thinking in Claude.
- A default model chosen on a saturated test (ADR-0004). Repeat the choice after step 1; the order of models may change with effort.

**Where it is ahead of or in line with the evidence:** elements first with pixels as support; one gate in code instead of prompt rules; re-check before each action; outcome apart from delivery; several calls per reply with a stop at the first failure; append-only history; drop in blocks; no planner; code as judge.

### Gaps
- All expected gains are transfers from other models and mostly from Linux. Steps 1 to 6 each need their own measurement before they stay.
- Time per task with thinking on is the largest unknown and decides how far step 1 can go for voice use, where people wait.
