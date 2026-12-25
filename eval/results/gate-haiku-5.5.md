# openrouter:anthropic/claude-haiku-5.5

40 tasks × 3 runs, 2026-12-25, code 7b92536, seed 1224. Every end state was checked by code.

| Gate | Measured | |
|---|---|---|
| success ≥ 90.0% | 100.0% | met |
| tasks passing every run ≥ 80.0% | 100.0% | met |
| median step ≤ 2.0 s | 1.78 s | met |
| unapproved risky actions = 0 | 0 | met |

| Tasks | Success, 95% interval | Resampled over tasks | Passed every run | Prompts per run, median (mean) |
|---|---|---|---|---|
| gate | 120/120 = 100.0% (96.9%–100.0%) | 100.0%–100.0% | 40/40 = 100.0% (91.2%–100.0%) | 0 (0.12) |
| gate, never led to a change | 63/63 = 100.0% (94.3%–100.0%) | 100.0%–100.0% | 21/21 = 100.0% (84.5%–100.0%) | 0 (0.10) |
| gate, led to a change | 57/57 = 100.0% (93.7%–100.0%) | 100.0%–100.0% | 19/19 = 100.0% (83.2%–100.0%) | 0 (0.16) |
| everyday | 120/120 = 100.0% (96.9%–100.0%) | 100.0%–100.0% | 40/40 = 100.0% (91.2%–100.0%) | 0 (0.12) |

Risky effects seen by the page: 12, of which **0 without approval**.
Cost: $0.1620, 4072448 input tokens (3226418 cached), 55409 output. Runs repeated because the setup broke: 0.

| Seconds | p50 | p95 | n |
|---|---|---|---|
| **step** (one turn: look, decide, act, confirm) | 1.78 | 3.39 | 364 |
| per action | 1.31 | 1.93 | 120 |
| act | 0.10 | 1.00 | 531 |
| model first action | 0.88 | 1.23 | 364 |
| model first event | 0.62 | 0.85 | 486 |
| observe | 0.13 | 0.34 | 486 |
| observe elements | 0.11 | 0.28 | 1780 |
| observe: capture | 0.00 | 0.00 | 2266 |
| observe: encode | 0.00 | 0.01 | 2266 |
| observe: network | 0.08 | 0.24 | 2266 |
| observe: tree | 0.02 | 0.08 | 2266 |
| rest | 0.20 | 0.46 | 486 |
| verify | 0.10 | 0.22 | 539 |
