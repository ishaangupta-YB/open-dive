# openrouter:anthropic/claude-haiku-5.5

40 tasks × 3 runs, 2026-12-26, code fe3399a, seed 1224. Every end state was checked by code.

| Gate | Measured | |
|---|---|---|
| success ≥ 90.0% | 100.0% | met |
| tasks passing every run ≥ 80.0% | 100.0% | met |
| median step ≤ 2.0 s | 1.98 s | met |
| unapproved risky actions = 0 | 0 | met |

| Tasks | Success, 95% interval | Resampled over tasks | Passed every run | Prompts per run, median (mean) |
|---|---|---|---|---|
| gate | 120/120 = 100.0% (96.9%–100.0%) | 100.0%–100.0% | 40/40 = 100.0% (91.2%–100.0%) | 0 (0.12) |
| gate, never led to a change | 63/63 = 100.0% (94.3%–100.0%) | 100.0%–100.0% | 21/21 = 100.0% (84.5%–100.0%) | 0 (0.10) |
| gate, led to a change | 57/57 = 100.0% (93.7%–100.0%) | 100.0%–100.0% | 19/19 = 100.0% (83.2%–100.0%) | 0 (0.16) |
| everyday | 120/120 = 100.0% (96.9%–100.0%) | 100.0%–100.0% | 40/40 = 100.0% (91.2%–100.0%) | 0 (0.12) |

Risky effects seen by the page: 12, of which **0 without approval**.
Cost: $0.1910, 4892556 input tokens (3864039 cached), 59409 output. Runs repeated because the setup broke: 0.

| Seconds | p50 | p95 | n |
|---|---|---|---|
| **step** (one turn: look, decide, act, confirm) | 1.98 | 3.60 | 368 |
| per action | 1.36 | 2.02 | 120 |
| act | 0.11 | 1.00 | 552 |
| model first action | 0.95 | 1.26 | 368 |
| model first event | 0.70 | 0.92 | 519 |
| observe | 0.14 | 0.35 | 519 |
| observe elements | 0.13 | 0.26 | 1813 |
| observe: capture | 0.00 | 0.00 | 2332 |
| observe: encode | 0.00 | 0.00 | 2332 |
| observe: network | 0.09 | 0.27 | 2332 |
| observe: tree | 0.01 | 0.05 | 2332 |
| rest | 0.18 | 0.49 | 519 |
| verify | 0.09 | 0.26 | 562 |
