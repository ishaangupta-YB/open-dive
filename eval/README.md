# Evaluation

Real tasks judged by code. The agent is the product's own `TaskRunner`, policy and model adapters; live desktop runs use Chromium in a Daytona sandbox. Building needs no keys:

```sh
swift build --product opendive-eval && alias e=.build/debug/opendive-eval
```

| Command | What it needs |
|---|---|
| `e compare before.jsonl after.jsonl` | Two local results files. No keys or network. |
| `e solutions` | `DAYTONA_API_KEY` only. Proves each task can be solved and that doing nothing fails. |
| `e grid` | `DAYTONA_API_KEY` only. Measures the driver clicking targets. |
| `e screens --model <provider:model> --folder <saved-screens> --items <items.json>` | Saved screens, an items JSON file, and access to the selected model. No Daytona. |
| `e run --model openrouter:anthropic/claude-haiku-5.5 --tasks gate --runs 3 --budget 0.50` | `DAYTONA_API_KEY` and access to the selected model. |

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

`--parallel` is capped at six workers.

## Voice
`eval/voice` puts the same recordings into every engine and compares the words, after research/notes/06. Recordings are made on a Mac and stay out of the repository.

```sh
eval/voice/speak.sh /tmp/speech                                                     # on a Mac: 40 commands in five voices
swift run OpenDiveVoiceBench /tmp/speech mac,hears:microsoft/mai-transcribe-2 clean,10    # "mac" only on a Mac, services with VERCEL_API_KEY
```
First results: [`voice-2026-12-26.md`](results/voice-2026-12-26.md).
