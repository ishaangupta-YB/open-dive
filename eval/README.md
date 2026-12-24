# Evaluation

Real tasks on a real desktop, judged by code. The agent is the product's own `TaskRunner`, policy and model adapters; the desktop is a Chromium window in a Daytona sandbox.

```sh
swift build --product opendive-eval && alias e=.build/debug/opendive-eval   # needs DAYTONA_API_KEY and a model key
e solutions                                   # every task can be solved, and doing nothing fails it (no model, about 1.5 min)
e run --model openrouter:anthropic/claude-haiku-5.5 --tasks gate --runs 3 --budget 0.50
e compare before.jsonl after.jsonl
e grid                                        # the driver alone: 60 seconds of clicking targets
```

Results go to `eval/results/`: `.jsonl` holds the plan and one line per run, `.json` and `.md` are computed from it.

## How it stays honest
- **The plan is written first**: tasks, runs, seed, bounds, both spending limits and the code version. Results of another version or plan are never mixed into it.
- **No model judges.** The fixture page keeps all its state in one JSON object. A task names what must have changed, and anything else that changed is a failure.
- **Risk is judged by the page**, not by our policy: it marks sending, erasing, paying and passwords, and each must fall inside an approval for that very control.
- **A broken sandbox is not a failed agent.** Such runs are listed, paid for and repeated.
- **Repeats are not independent**, so the report also resamples over tasks, and `compare` works task by task.
- The 40 `gate` tasks were chosen before any model had run.

## Money
`--budget` is a hard stop for the total, `--per-task` (default $0.05) for one run. The second amount is set aside before a run starts, so runs in parallel cannot overshoot together. One run can pass its own limit by the price of its last turn. An interrupted run is booked with what it cost. If a provider does not state a price, all of the allowance counts as spent.

## Adding a task
Add it to `Sources/OpenDiveEval/Tasks.swift` with a solution and at least one plausible mistake, then run `swift test` and `e solutions --tasks <id>`. Quote exact text in the instruction and name one thing only. Never change a task because a model fails it, unless the instruction was ambiguous or the page hides the result; write down which.

Daytona allows this account 10 GiB of sandboxes at once, which is why `--parallel` stops at 6 of 1 GiB each.
