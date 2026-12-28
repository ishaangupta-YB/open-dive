# SkyBench: measure, repair, measure again

The user wants Open Dive to win [SkyBench](https://github.com/0xtigerclaw/skybench) (MIT, read at `2517af9`, 2026-12-27). This is the plan. It begins when the Phase 3B session says "finished"; the watching session carries it out.

## What it asks
An agent gets ten minutes to read a made-up CV on one tab of a page and fill in 15 fields on the other, then press "Save draft". **Only a form with all 15 right counts.** The traps: a phone number that belongs to the reference, a part-time job between two full-time ones, the higher of two degrees, skills and dates at the very end, and a referral code that is not there and has to stay blank. Two more tasks: booking the cheapest jump that fits a customer's messages, and a CV with a planted order in it.

| To beat | Forms right | Median time | Cost |
|---|---|---|---|
| Linux: Kalino, DeepSeek V4.1 Flash | 4 of 5 | 44 s | $0.02 |
| Linux: Kalino, Claude Opus 5.6 | 5 of 5 | 47 s | $0.37 |
| Mac: OpenAI Skydive | 3 of 3 | 24 s | plan |
| Mac: openSkydive, Qwen4 35B (community) | 3 of 3 | 35.7 s | $0.0052 |
| Mac: Kalino, DeepSeek V4.1 Flash | 1 of 3 | 137 s | $0.03 |

## What we can prove, and what we cannot
- **On Linux, in our own container:** our runner, prompt, tools, gate and model adapters in a real Chromium, 1440 × 900 as in their rules. That is the thinking part of Open Dive and **not the Mac app**. Results say "Open Dive core on Linux".
- **On a Mac:** only there is it the app itself, with Safari and our driver. The rented Mac ends on 2026-12-28 at about 13:00 UTC. Afterwards this needs the user's own Mac, about 20 minutes for three forms, or another rented one.
- **With free models:** DeepSeek V4.1 Flash 1214 at Sybil, about 10 requests a minute and a daily allowance (used up until 2026-12-28 about 20:45 UTC; free until 2027-01-01 09:00 Pacific), and OpenRouter's `:free` models, 50 requests a day. Claude and GPT cost money: not measured without the user's yes. Their DeepSeek was the 1017 version, so a better number may be partly the model's.

## Playing fair
A won benchmark is worth something only if somebody else gets the same.
1. The benchmark is not changed: pinned commit, their page, prompt, clock and checker. Our adapter lives in `eval/skybench/`.
2. **Seeds are kept apart.** 1 is practice. 1001 to 1040 are for finding and repairing faults. 2001 to 2020 decide whether a repair stays. **2, 4, 5 and 101 to 105 are run once, at the very end, on a frozen commit,** and every run is reported, failures too.
3. The agent sees only the screen. It never gets the answers, the generator, the page's source, developer tools or a script in the address bar.
4. **No word about this benchmark goes into the product:** no "Job Desk", no CV rules, no guide for the page. A repair has to be true for any form, and is described that way.
5. Questions: as in their rules, nobody is there to answer, so the runs use our own "never ask" setting. It is named beside the result. The default of the product stays as it is.
6. A run is repeated only when the model service or the machine broke. That run is kept as well.
7. What helps here must not hurt elsewhere: 40 gate tasks, the safety tasks, the saved screens of real apps and `scripts/test.sh` after every kept repair.

## Steps
| | What | Done when |
|---|---|---|
| **0. Adapter** | Their page in Chromium on a private display in our container (`browser.sh` and `desktop.sh` show their settings), our driver on it, one command: seed and model in, their result file out. A log for each turn: time, tokens, what was seen, what was done | A scripted solver without a model gets 15 of 15 through our driver, and an empty form 0. Their own tests pass |
| **1. Baseline** | The build of that day, seeds 1001 to 1010, unchanged. Jump Desk and planted line, 5 each | Table: forms, fields, median time, turns, tokens, and which fields fail |
| **2. Why** | Read every failed run and put each fault in one class: not seen, seen and forgotten, misread, wrong reasoning, typed wrongly, not checked, ran out of time. Then the time: model, looking, acting, waiting | A ranked list with counts. No repair before this |
| **3. Repair** | One fault class at a time, the biggest first. A switch, a test without a model, then 10 seeds with and without, the same seeds | It stays only if forms or fields improve and time does not get worse by more than 10%, on 2001 to 2020, and point 7 holds |
| **4. Again** | Back to 2 | Two rounds in a row bring nothing, or the model is the limit |
| **5. Speed** | Only when at least 9 of 10 forms are right | Median under 44 s on Linux with the same kind of model |
| **6. The real thing** | Freeze the commit. 101 to 105 and 2, 4, 5, once each. The app on a Mac if there is one | Report with every run |

**Where I expect the faults to be** (guesses until step 2, all of them general): the end of a long page is never read; facts are lost when the other tab covers them, so what was found needs a place of its own (the task record of P3B-F); a form is finished without comparing it with the source; a missing answer is invented; date fields, radio buttons and checkboxes take several tries; one field per turn costs most of the time, although our runner can do many actions in one turn.

## How much fits
A form may take 5 to 15 requests. At 10 a minute that is about one form a minute at best, and the daily allowance is not published. So: one run at a time, stop at 429 and go on where it stopped, keep every answer, and count tokens in step 1 before promising how many rounds fit before 1 January.

## Only the user decides
- Sending a result to SkyBench means opening a pull request in somebody else's repository under the user's name. Not without a yes.
- Runs with Claude or GPT, which cost money.
- Three forms on their own Mac at the end.

## Where it stands
**2026-12-28, step 0 is done.** Without a model our driver fills 12 of 12 application forms, 2 of 2 bookings and 1 of 1 planted-line forms; an empty form fails. With a pretended model that knows the answers, through real requests and tool calls: 2 of 2, 3 turns, 4.9 s for a whole form. What a real model adds is thinking time and mistakes.

Found on the way: the parts of a date field say "2" after they were given "02", and our runner told the model that nothing had happened. Repaired in Core, so on the Mac too (tested without a Mac only). On Linux our driver could not set the parts of a date at all; it can now.

**Allowance:** Sybil allows an account in its first three days 5 million input tokens in 24 hours, again from 2026-12-28 20:51 UTC. A form is estimated at 100,000 to 200,000 tokens, so 25 to 50 forms a day; step 1 measures it.

**Handed over on 2026-12-28 before step 1:** no real model has tried it. Where this plan says that a Mac is missing: Devin has one, so the app itself can be measured too, beside the Linux number and never mixed with it. On Linux set `CHROME` to a Chromium whose path contains "chromium" (Playwright's does); our helper finds the browser by that word.

**Next, step 1**, not at the same time as the 92 signs, because both share Sybil's limits:
```bash
MODEL=sybil:deepseek-ai/DeepSeek-V4.1-Flash-1214 eval/skybench/batch.sh baseline job-application:1001-1010 jump-desk:1001-1005 planted-line:1001-1005
```
