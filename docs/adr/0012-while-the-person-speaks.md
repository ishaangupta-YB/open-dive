# ADR-0012: While the person speaks, prepare; act on the final words

**Status:** Accepted by the user on 2026-12-27, with drafts off by default behind a switch · **Evidence:** research/phase-3b (acting_while_speaking, openskydive_source_audit, openai_skydive_architecture) · **Amends:** ADR-0003, one sentence

## Context
Today nothing but "open X and/then …" starts before the last word. OpenAI's Skydive starts earlier, with a model nobody else can buy and without a published rule; users report wrong early clicks. openSkydive let its model act on parts of sentences and removed it on 23 December 2026: first actions came 2 to 7 s sooner, tasks did not end sooner, and a half-heard name was typed and submitted. In a study of early execution, waiting for three equal partial results still left 49.92% outdated actions; only cancelling helped, and a posted click cannot be cancelled.

## Decision
1. **Key down:** look at the screen on this Mac, list apps, open the connection. No content leaves the Mac.
2. **A stable "open X and/then …" with one match:** bring that app forward. Nothing else visible happens early.
3. **Drafts:** the ordinary first request may be sent on a stable clause, with its actions locked. Off unless the person switched it on, because unfinished words and the screen leave the Mac. A draft is used only if the final words mean the same, no repair word followed and the screen is unchanged; its actions then pass gate, policy and `Proof` like any others, judged by the **final** words.
4. **Clicks, keys, scrolling and addresses wait for the final words. Always.**
5. A repair word anywhere in the sentence drops all early work. Stop never waits for any of it.
6. Speech during a task: the step in progress ends, the next one waits. Added words are added. This replaces "spoken corrections cancel the turn" in ADR-0003 with "corrections and stops cancel it".

Drafts run in shadow mode first, made and counted and never used. They go live only if finished tasks come sooner and success does not fall. Otherwise they are removed.

## Consequences
- The gain is a calculation so far: from about 1.1 to 1.3 s after the key to about 0.2 to 0.7 s, if the draft had enough time. Most people may let go of the key too early for that.
- Drafts cost extra requests; at most three a sentence.
- The consent text has to name what is sent early.

## Measured on 2026-12-28: no drafts
300 sentences, read by five voices of macOS and heard by Apple's recognizer on the test Mac (`eval/voice/partials.json`, `early.py`). All the words of a sentence were there only 15 ms (median, p90 103 ms) before its end was confirmed. Of 281 drafts, sent whenever the words had stood for 300 ms, 1 could have been used, and it came 38 ms earlier. By the rule above drafts are not built, and there is no switch for them. A person who holds the key for a while after the last word would give a draft that much more time; that was not measured, because no recordings of a person are here.

Opening an app early (point 2): it began in 93 of 95 sentences that ask for it, 545 ms before the end (median). Unwanted: 0 of 200 ordinary sentences, 21 of 100 hard ones. The plan allowed 3. All 21 were taken back after the name had been said.

**So the limit for hard sentences is not met, and opening apps early stays on all the same** (the watching session's decision on 2026-12-28; the owner is told the numbers and may switch it off): it is as old as 0.2.2, the only thing that begins early, never wrong on the 200 ordinary sentences, and the worst it does is to bring an app forward that nobody wants any more. One doubt about the 15 ms: they are Apple's engine and voices of a computer, which end crisply. An engine that gives its partial results sooner may leave a draft more time.
