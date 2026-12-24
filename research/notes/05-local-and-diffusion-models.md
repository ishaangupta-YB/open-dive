# Local on-device models/runtimes on Apple Silicon, and diffusion LLMs

Research date: 2026-12-24. Labels: **[V]** = published by the model/product owner. **[T]** = third party (someone other than the owner). **[S]** = semi-independent (a competitor or community packager measuring someone else's model). **[E]** = my estimate, not a measurement. Nothing here was run by us; no Mac was available.

Headline decisions:
1. Local mode must be **accessibility-tree (AX) first, vision as fallback**. Full-screenshot vision under 1 s is only supported by measurements on M5 Max; by estimate it extends to M5 Pro.
2. Default local grounder: **Holo-3.1-4B** (Apache-2.0), with **Holo-3.1-0.8B 8-bit** for small/slow Macs. Default single-model agent for 36 GB+: **Holo4-35B-A3B** (Apache-2.0). Do **not** ship Holo4-27B or Nimble v3 as defaults (non-commercial).
3. Diffusion LLMs: **No** in the action loop. The Mercury API stops on **2026-12-28**, four days from now. DiffusionGemma on an M5 Max takes ~2 s to its first block.
4. The "fast non-autoregressive decision" idea is better served by **decision models** (Clef-Flash etc.: one forward pass, probability per option), served locally by Ollama.

## Which small/medium vision-language models are best for GUI grounding and acting now?

### Takeaway
Under one common harness, Holo-3.1-4B gives the best accuracy per GB with a clean licence, and 27-35B models gain only ~7 points of grounding for 2-3x the latency. Vendor scores are far above same-harness scores (NorthCUA-Mini claims 92.4 on ScreenSpot-Pro, measured 57.9), so choose from same-harness numbers only.

### Cited Findings

**Same-harness comparison [S]: full ScreenSpot-Pro (1,581 items, 1920 px input), one NVIDIA RTX PRO 6000.** All rows from [OpenSkydive Benchmarks](https://openskydive.ai/benchmarks/). The publisher (Approximate Labs) also makes a competing model. Latencies are NVIDIA, not Mac.

| Model | ScreenSpot-Pro % | ms (NVIDIA) | GB | ComponentBench-300 % | OSWorld holdout-60 %, 25 steps | Licence |
|---|---|---|---|---|---|---|
| Holo-3.1-0.8B Q8 | 35.5 | 169 | 1.9 | 39.0 | - | Apache-2.0 |
| GUI-Owl-1.5-2B Q8 | 41.5 | 418 | 4.0 | 50.3 | 8.3 | MIT |
| **Holo-3.1-4B Q4_K_M** | **50.3** | 423 | 4.2 | **68.0** | 10.0 | Apache-2.0 |
| Holo-3.1-4B Q8 | 51.0 | 453 | 5.9 | 69.3 | 8.3 | Apache-2.0 |
| Deixis-4B Q8 | 47.8 | 447 | 6.2 | 67.7 | 8.3 | Apache-2.0 |
| Holo-3.1-9B Q4_K_M | 54.6 | 600 | 6.7 | 65.7 | - | Apache-2.0 |
| Reflex-4B-v5.0 Q5, two-look 768 px zoom | 57.3 | 667 | 6.1 | 58.7 | 8.3 (bf16) | Apache-2.0 |
| GUI-Owl-1.5-32B bf16 | 55.5 | 1790 | 62.7 | 75.0 | 15.0 | MIT |
| Holo4-27B bf16 | 57.5 | 1407 | 51.5 | 82.3 | 21.7 | **CC-BY-NC-4.0** |
| NorthCUA-Mini 35B-A3B bf16 | 57.9 | 848 | 66.0 | 73.3 | 35.0 | Apache-2.0 |

- Small standalone models do not plan: 2B-4B models cluster at 6.7-10% on the 60-task OSWorld subset without a planner, despite 50-69% on single widgets; OpenSkydive-9B with an async DeepSeek planner reaches 40% — [OpenSkydive Benchmarks](https://openskydive.ai/benchmarks/) [V for its own model]
- Unpaused real-time control is unsolved locally: best open model 12.2% on PlayerBench vs 59.2% for OpenAI Skydive and 51.9% human — [OpenSkydive Benchmarks](https://openskydive.ai/benchmarks/) [S]
- Quantisation: Q8 is lossless on Holo-3.1-9B; Q4_K_M costs Reflex-4B 2.7 points and GUI-Owl-1.5-8B 3.2 points — [OpenSkydive Benchmarks](https://openskydive.ai/benchmarks/) [S]
- Two-look zoom (coarse guess, then a native-resolution 768x768 crop) lifts a 4B model from 47.1% to 56.7% — [Reflex-4B-v5.0 card](https://huggingface.co/zachreichert2000/Open-Skydive-Reflex-4B-v5.0) [V]; 41.5% to 57.2% in the shared harness — [OpenSkydive Benchmarks](https://openskydive.ai/benchmarks/) [S]

**Vendor claims (not comparable across rows)**
- Holo4 (2026-09-28): 27B 85.2% OSWorld, 61.7 OSWorld 2.0; 35B-A3B 80.8% and 30.9; BF16/FP8/NVFP4/4-bit GGUF — [H Company](https://hcompany.ai/newsroom/holo4) [V]
- Licence split: [Holo4-35B-A3B is Apache-2.0](https://huggingface.co/Hcompany/Holo4-35B-A3B); [Holo4-27B is CC-BY-NC-4.0](https://huggingface.co/Hcompany/Holo4-27B). H Company's Holo2-30B-A3B and 235B, and Holo1.5-72B, are also CC-BY-NC — [H Company on Hugging Face](https://huggingface.co/Hcompany)
- Holo-3.1: 0.8B, 4B, 9B, 35B-A3B, all Apache-2.0, Qwen3.5/3.6 based, native function calling — [Holo-3.1-4B card](https://huggingface.co/Hcompany/Holo-3.1-4B) [V]
- UI-Venus-2-9B: ScreenSpot-Pro 73.0, OSWorld-G-Refined 78.5, OSWorld-Verified 70.8, but OSWorld 2.0 binary 0.0. **The card says the weight licence is "pending final confirmation"**, although third-party GGUFs are tagged Apache-2.0 — [UI-Venus-2-9B card](https://huggingface.co/inclusionAI/UI-Venus-2-9B) [V]
- NorthCUA: claims ScreenSpot-Pro 72.9 (Nano 9B) / 92.4 (Mini 35B-A3B) and OSWorld-Verified 78.9 / 85.3 — [NorthCUA-Nano card](https://huggingface.co/beipo-ai/NorthCUA-Nano) [V]; **contradicted** by 48.5 and 57.9 in the shared harness — [OpenSkydive Benchmarks](https://openskydive.ai/benchmarks/)
- Muse Glimmer 1.5 30B (Meta, December 2026, Apache-2.0): ScreenSpot-Pro 72.6 (83.9 with Python), OSWorld v2.1 32.1 vs Qwen4-35B-A3B 70.0 and 17.2; ships an INT4 build aimed at M5 Neural Accelerators — [model card](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B) [V]
- Fara1.5-9B (Microsoft, MIT): browser only, trained mostly at 1440x900, outputs pixel coordinates, meant for its own harness — [Fara1.5-9B card](https://huggingface.co/microsoft/Fara1.5-9B) [V]
- MolmoWeb2 2B/4B/9B/27B (Ai2, December 2026, Apache-2.0): browser agents on Qwen3.5 — [MolmoWeb2-4B card](https://huggingface.co/allenai/molmoweb2_4B) [V]
- **Gemma is weak at grounding**: ScreenSpot-Pro 1.3 (Gemma 4 E2B) and 25.2 (Gemma 4 12B) vs Qwen3.5-2B 38.1, Qwen3.5-4B 50.6, LFM3-VL-2B 55.5 thinking / 49.3 not, MiniCPM-V 4.7 1B 4.9 — [LFM3-VL-2B card](https://huggingface.co/LiquidAI/LFM3-VL-2B) [V, a competitor of the others]. Consistent with Gemma 3 4B hitting 1/7 targets while Qwen3-VL 2B/4B/8B hit 7/7 — [Opensky README](https://github.com/saadkamal/opensky) [T, tiny sample]
- Deixis (0.8B, 4B; Apache-2.0; fine-tuned from Holo-3.1) adds refusal: absent targets refused 6.7% to 70.6%, drags 12.7% to 37.0% — [Deixis-4B card](https://huggingface.co/eschatialabs/Deixis-4B) [V]. Its ScreenSpot-Pro is ~3 points below its base in the shared harness — [OpenSkydive Benchmarks](https://openskydive.ai/benchmarks/) [S]
- OpenSkydive-9B v0.2: 112-130 ms per step, but on an RTX PRO 6000; "other" research-preview licence — [model card](https://huggingface.co/approximatelabs/OpenSkydive-9B-preview) [V]
- Dexter-1 0.8B (Apache-2.0) is a motor model for an LLM planner; its authors say on Apple Silicon each step takes "700 ms or more, so quality suffers" — [Dexter-1 card](https://huggingface.co/SteelmanLabs/Dexter-1-0.8B) [V]
- Swooplet-Omni-2B and LFM3-VL-2B use the LFM Open License: no commercial use for companies with revenue of $10M or more — [Swooplet card](https://huggingface.co/kareemgameel/Swooplet-Omni-2B)

**Coordinate conventions**
- Integers 0-1000, normalised on each axis: Holo-3.1/Holo4 — [MLX card for Holo-3.1-4B](https://huggingface.co/mlx-community/Holo-3.1-4B-4bit); Deixis — [card](https://huggingface.co/eschatialabs/Deixis-4B); NorthCUA — [card](https://huggingface.co/beipo-ai/NorthCUA-Nano)
- Fara: pixel coordinates — [card](https://huggingface.co/microsoft/Fara1.5-9B)

**Availability**
- MLX builds of Holo-3.1 0.8B/4B/35B-A3B and Holo4 27B/35B-A3B exist — e.g. [Holo4-35B-A3B-4bit](https://huggingface.co/mlx-community/Holo4-35B-A3B-4bit)
- File sizes: Holo-3.1-4B Q4_K_M 3.07 GB + 0.67 GB vision file ([GGUF](https://huggingface.co/mradermacher/Holo-3.1-4B-GGUF)); 9B Q4_K_M 5.63 + 0.92 GB ([GGUF](https://huggingface.co/mradermacher/Holo-3.1-9B-GGUF)); Holo4-35B-A3B Q4_K_M 21.3 + 0.9 GB ([official GGUF](https://huggingface.co/Hcompany/Holo4-35B-A3B-GGUF)); Muse Glimmer 1.5 INT4 15.7 + 1.7 GB, + 1.9 GB drafter ([GGUF](https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-GGUF))

### Inferences
- Require coordinate adapters per model (0-1000 vs pixels). Never assume pixels.
- Older options (UI-TARS-1.5-7B, GTA1-7B, OmniParser v2, MAI-UI, UI-Venus-1.5) are superseded for our purpose by Holo-3.1-4B/9B on size, licence and tooling. This is judgement; I did not find all of them in one harness.
- Adopt two-look zoom as a harness feature, model-agnostic. It is the cheapest accuracy gain found.

### Gaps
- No OSWorld-G numbers for most models in a common harness.
- No macOS-specific task benchmark for the 2026 small models. MacArena tested only older ones: Qwen3-VL-4B 24.2% overall, UI-TARS-1.5-7B 21.1% — [MacArena](https://arxiv.org/html/2606.06560v1) [T]
- Moondream 3.x, Phi-Ground and InternVL not evaluated in depth. No MLX repo for Holo-3.1-9B was reachable.

## Which runtimes, and what speed do they reach on named Apple chips?

### Takeaway
MLX (mlx-vlm / mlx-swift) is 1.5-3x faster to first token than llama.cpp Metal on the same Holo models on an M5 Max. Ollama is the easiest supported backend and now has a decision endpoint. First-token time, not tok/s, dominates a click.

### Cited Findings

**Measured on M5 Max, 128 GB, one screenshot [S, community packager; machine sometimes shared].** 720p = 1,061 prompt tokens, 1080p = 2,221; an answer is ~14 tokens.

| Model, build | Engine | 720p first token | 1080p first token | Decode tok/s | Peak GB | WebClick % |
|---|---|---|---|---|---|---|
| Holo-3.1-0.8B 4-bit | MLX | - | 224 ms | 562 | 2.1 | 73.6 |
| Holo-3.1-0.8B 8-bit | MLX | - | 231 ms | 418 | 2.5 | 78.6 |
| Holo-3.1-0.8B Q8 | llama.cpp | - | 458 ms | 295 | 1.9 | - |
| Holo-3.1-4B 4-bit | MLX | 379 ms | 869 ms | 166 | 4.9 | 85.8 |
| Holo-3.1-4B 8-bit | MLX | 317 ms | 1.12 s | 103 | 6.9 | 86.5 |
| Holo4-35B-A3B 4-bit | MLX | 447 ms | 1.18 s | 140 | 22.5 | 90.6 |
| Holo4-35B-A3B Q4_K_M | llama.cpp | 690 ms | 3.36 s | 123 / 97 | 23.0 | 90.8 |
| Holo4-27B 4-bit (NC) | MLX | 1.71 s | 3.87 s | 35 | 19.2 | 93.1 |

Sources: [0.8B 4-bit](https://huggingface.co/mlx-community/Holo-3.1-0.8B-4bit), [0.8B 8-bit](https://huggingface.co/mlx-community/Holo-3.1-0.8B-8bit), [4B 4-bit](https://huggingface.co/mlx-community/Holo-3.1-4B-4bit), [4B 8-bit](https://huggingface.co/mlx-community/Holo-3.1-4B-8bit), [Holo4-35B-A3B](https://huggingface.co/mlx-community/Holo4-35B-A3B-4bit), [Holo4-27B](https://huggingface.co/mlx-community/Holo4-27B-4bit)

- On the 0.8B, 4-bit loses a significant 5.1 WebClick points; 8-bit shows no measurable loss — [0.8B card](https://huggingface.co/mlx-community/Holo-3.1-0.8B-4bit). On the 4B, 4-bit is not significantly worse (p = 0.24) — [4B card](https://huggingface.co/mlx-community/Holo-3.1-4B-4bit)
- **Screenshot history is expensive**: three 1080p screenshots (~12k tokens) take 3.8 s to first token on the 4B and 5.2 s on Holo4-35B-A3B, still on M5 Max — same cards

**Other named-chip measurements**

| Chip | Setup | Result | Source |
|---|---|---|---|
| M1 8 GB | Swooplet-Omni-2B Q4, llama.cpp, action picked from an on-screen control list already in cache | 0.15 s typed, 0.24 s spoken (median) | [card](https://huggingface.co/kareemgameel/Swooplet-Omni-2B) [V] |
| M1 8 GB | same; reading a new ~50-control list | 0.7-1 s | same [V] |
| M1 8 GB | same; first look at a 0.6 MP screenshot / close-up | 2.13 s / 0.86 s | same [V] |
| M1 Max 64 GB | Qwen3-VL-4B 3-bit, 768x768, ~106 output tokens, total time | 2.93 s | [vllm-mlx](https://vllm-mlx.is-a.dev/benchmarks/image/) [V] |
| M4 Max 128 GB | Qwen3-VL-8B 4-bit, 1280x720 / 1080p, ~90 output tokens, total time | 2.97 s / 6.30 s | same [V] |
| M3 Max 48 GB | Qwen3-VL 2B / 4B / 8B point (Ollama); Qwen4-35B-A3B (other runtime) | 1.14 / 2.33 / 4.94 s; 1.77 s | [Opensky](https://github.com/saadkamal/opensky), chip named by [Tokenstrom](https://tokenstrom.com/posts/skydive-for-free-the-open-source-clones-compared-and-where-local-hits/) [T] |
| M4 Pro 48 GB | Qwen3 + Dexter-1 0.8B | 1.91 s, cold start 7.71 s | [Tokenstrom](https://tokenstrom.com/posts/skydive-for-free-the-open-source-clones-compared-and-where-local-hits/) reporting the developer |
| M5 Ultra | Qwen4-35B-A3B grounding on oMLX, 20/20 hits | 557 ms streaming median | [Mars-CRM-Agent/OpenSkydive](https://github.com/Mars-CRM-Agent/OpenSkydive) [T] |
| M5 Max | Nimble 9B text decision (Pac-Man demo), Ollama | 91 ms average | [Ollama blog](https://ollama.com/blog/ollama-now-supports-jev-style-decision-models) [V] |

- For scale, OpenAI Skydive is reported at ~0.18 s (Fastest) / ~0.28 s (Standard) per response — [Tokenstrom](https://tokenstrom.com/posts/skydive-for-free-the-open-source-clones-compared-and-where-local-hits/), secondary, not confirmed at source

**Chip scaling (LLaMA 7B Q4_0 prompt processing / generation, tok/s)** — [llama.cpp discussion 4167](https://github.com/ggml-org/llama.cpp/discussions/4167) [T]; M5 rows use a newer commit, so ratios are approximate

| M1 | M2 | M3 | M4 | M5 | M1 Pro | M4 Pro (20c) | M5 Pro (20c) | M3 Max | M4 Max (40c) | M5 Max |
|---|---|---|---|---|---|---|---|---|---|---|
| 118/14 | 180/22 | 187/21 | 221/24 | 723/32 | 266/36 | 440/51 | 1621/66 | 760/66 | 886/83 | 3220/120 |

- MLX needs macOS 26.2+ to use the M5 Neural Accelerators, and Apple reports up to 4x faster first token vs M4 — [Apple ML Research](https://machinelearning.apple.com/research/exploring-llms-mlx-m5) [V] (read via search summary)

**Runtime features**
- **Ollama** (latest listed 0.40.21, 2026-12-04 — [Wikipedia](https://en.wikipedia.org/wiki/Ollama)). MLX is the default on Apple Silicon since 0.40.0 for supported architectures incl. qwen3.5/3.6/3.8, gemma4 and decision models; 0.35 added `/v1/systemone` (options in, probabilities out); structured output faster on Apple Silicon since 0.34; vision, tools, OpenAI-compatible API — [release-note digest](https://ollamaherd.com/guides/ollama-release-notes) [T; GitHub releases were not reachable from this session]
- **llama.cpp**: broad GGUF vision support; Clef-2 decision support is via PR 34533 — [Clef-2-GGUF](https://huggingface.co/ggml-org/Clef-2-GGUF)
- **mlx-swift-lm**: Qwen3.5 and Qwen3.5-MoE vision since 2.31.3; improved recurrent-cache handling in 3.31.x — [releases](https://github.com/ml-explore/mlx-swift-lm/releases) [V, via search summary]
- **LM Studio**: 0.4.32 on 2026-12-19; parallel vision requests on MLX since May; decision endpoints appear in 0.4.26 — [changelog](https://lmstudio.ai/changelog) (via search summary; confirm)
- Qwen3.5-family hybrid models did not reuse the prompt cache in one llama.cpp project, so each request re-read the frame — [g-pilot](https://github.com/JerzySukiennik/g-pilot) [T]
- **Apple Foundation Models**: text on macOS 26.0; image `Attachment` and the pluggable `LanguageModel` protocol need **macOS 27.0**; has tool calling, guided generation, built-in OCR and barcode tools — [framework docs](https://developer.apple.com/documentation/foundationmodels), [Attachment](https://developer.apple.com/documentation/foundationmodels/attachment), [image guide](https://developer.apple.com/documentation/foundationmodels/analyzing-images-with-multimodal-prompting) [V]. Context is reported as 4,096 or 8,192 tokens in different places — [developer forum](https://developer.apple.com/forums/thread/833642), [Flavio Copes](https://flaviocopes.com/macos-local-ai/)

### Inferences
- Ship two local backends: (a) **in-process MLX Swift** for the small grounder, to hold model state warm and avoid HTTP and install friction; (b) **any OpenAI-compatible local server** (Ollama first, LM Studio second) for the larger model. If (a) slips, llama.cpp or Ollama works at a 1.5-2x first-token penalty.
- Apple Foundation Models: use for free intent routing, short summaries and text polishing on 8 GB Macs. Not as the pointer: Apple documents classification/OCR-style image use, and I found no grounding score.
- Skip Core ML/ANE for the VLM. I found no measured GUI-grounding VLM on ANE. Vision OCR remains a useful non-LLM text locator.

### Gaps
- Separate image-encode time: not found (sources give combined first-token time).
- Holo/Clef timings on M1-M4: not found. No M5 Pro VLM click timing found.
- Apple on-device model image latency and tok/s: not found.

## What screenshot resolution/token budget gives under about 1 second per step?

### Takeaway
Measured evidence supports sub-second full-screen vision only on M5 Max (4B up to 1080p; 35B-A3B at 720p). Elsewhere use AX first, then a 0.8B model or small crops, and expect 1-3 s on M-Pro/Max of older generations.

### Cited Findings
- 1280x720 = 1,061 prompt tokens and 1920x1080 = 2,221 for Holo-3.1/Holo4 — [Holo-3.1-4B MLX card](https://huggingface.co/mlx-community/Holo-3.1-4B-4bit)
- **Downscaling hurts the 0.8B badly**: 1280x800 gives 13/15 clicks, 896x560 gives 5/15 — [g-pilot](https://github.com/JerzySukiennik/g-pilot) [T, small sample]
- Pruning a 9B model from 880 to 200 visual tokens cut OSWorld-G from 38.9% to 17.5% and saved only 30 ms on NVIDIA — [OpenSkydive-9B card](https://huggingface.co/approximatelabs/OpenSkydive-9B-preview) [V]
- Free-text "thoughts" of 100+ tokens cost 1.2-1.5 s on a small GPU, more than the frame itself — [g-pilot](https://github.com/JerzySukiennik/g-pilot) [T]

### Inferences
**[E] Estimated seconds per click** (first token + 14 output tokens, MLX 4-bit). Method: M5 Max measurements scaled by the llama.cpp prompt/generation ratios above. M5 Max columns with a dagger are measured inputs; everything else is an estimate, plausibly off by +/-50%. Capture and input time excluded.

| Chip | 0.8B @1080p | 4B @768 px crop | 4B @720p | 4B @1080p | 35B-A3B @720p |
|---|---|---|---|---|---|
| M1 | 6.3 | 8.1 | 11.1 | 24 | n/a (RAM) |
| M4 | 3.4 | 4.4 | 5.9 | 13 | 7.0 |
| M4 Pro (20c) | 1.7 | 2.2 | 3.0 | 6.6 | 3.5 |
| M5 | 1.1 | 1.5 | 2.0 | 4.2 | 2.4 |
| M4 Max (40c) | 0.85 | 1.1 | 1.5 | 3.3 | 1.8 |
| M5 Pro (20c) | 0.49 | 0.69 | **0.91** | 1.9 | 1.1 |
| M5 Max | 0.25† | 0.35 | **0.46†** | **0.95†** | **0.55†** |

- Sanity check: the method gives 1.8 s for a 4B at 720p on M3 Max; the closest report is 2.33 s for Qwen3-VL-4B (resolution unstated). Same order, slightly optimistic.
- Budget rules: one image per call; no screenshot history (keep text history); at most ~1,000 image tokens; output capped at ~20 tokens with no reasoning; crop to the focused window rather than downscale the full screen; run zoom only when confidence is low.
- Auto-calibrate: time one real 720p grounding call at first run, then choose the tier by **measured speed as well as RAM**. A 64 GB M1 Max has the RAM for a 35B but not the prompt speed.

### Gaps
- Accuracy of Holo-3.1-4B on window crops of real macOS apps: not found; needs our own test.

## Is an accessibility-tree-only text model feasible locally without vision?

### Takeaway
Yes, as the fast path, and it is the only sub-second option on M1-M4 base chips. It cannot be the only path: just 33% of macOS apps were found to have full accessibility support.

### Cited Findings
- Only 33% of applications on macOS offer full accessibility support (2025 study) — [Screen2AX](https://arxiv.org/abs/2507.16704) [T]
- 0.15 s median per typed command on an 8 GB M1 once the control list is cached; ~0.7-1 s to read a new ~50-control list; 95.2% on its own held-out command set — [Swooplet-Omni-2B](https://huggingface.co/kareemgameel/Swooplet-Omni-2B) [V]
- localdive already uses this design: OS accessibility trees supply candidates, one forward pass scores a short list of labelled actions, low confidence asks the user, Deixis grounds visually as fallback; defaults qwen3.5:2b (8 GB), qwen3.5:4b (16 GB) — [localdive](https://github.com/EschatiaLabs/localdive) [V]
- Decision models score all options in one forward pass, so output is always valid: **Clef-Flash** 9B, Apache-2.0, accepts images — [card](https://huggingface.co/Cloudflare/clef-flash); Q4_K_M is 6.7 GB — [GGUF](https://huggingface.co/ggml-org/Clef-Flash-GGUF)
- Nimble has two licences: the original 9B is Apache-2.0 ([card](https://huggingface.co/bespokelabs/Bespoke-Nimble-9B)); **v3 is CC-BY-NC-4.0** ([card](https://huggingface.co/bespokelabs/Bespoke-Nimble-9B-v3)). Tev1-0.8B's licence is "being finalized" ([card](https://huggingface.co/togethercomputer/Tev1-0.8B-experimental))
- The tokenised accessibility tree can add thousands of tokens per step and slow tasks if dumped whole — [OSWorld-Human](https://arxiv.org/pdf/2506.16042) [T, via search summary]

### Inferences
- Pipeline: deterministic match (exact label, menu path, shortcut) -> AX candidates pruned to ~50 or fewer -> text model scores options -> vision only if confidence is low or the tree is sparse. Acting through AXPress also avoids coordinate error.
- Prefill the control list on every AX change, before the user finishes speaking. That moves the 0.7-1 s cost out of perceived latency.
- One forward pass over AX options gives most of what people want from a dLLM (parallel, constrained output), without one.

### Gaps
- No published success-rate comparison of AX-only vs vision for small models on macOS. MacArena does not break this out.
- Clef-Flash latency over realistic AX lists on a Mac: not found.

## Inception Mercury: is it usable?

### Takeaway
**No. The Mercury API shuts down after 2026-12-28.** Do not build an adapter. Details below are for the record and to rebut the vendor's speed headline.

### Cited Findings
- "The Mercury API is winding down"; fully available through December 28, 2026, after which requests stop and stored data is inaccessible — [Inception wind-down notice](https://docs.inceptionlabs.ai/support/wind-down) [V, read directly]; also [Hacker News](https://news.ycombinator.com/item?id=50471779)
- OpenRouter's live model list (489 models, fetched 2026-12-24) contains no Mercury and no other diffusion LLM — [OpenRouter API](https://openrouter.ai/api/v1/models)
- NVIDIA was reported in advanced talks to buy Inception; no confirmed deal found — [The Neuron](https://www.theneuron.ai/news/nvidia-inception-acquisition-diffusion-ai/)
- Models and price per 1M tokens (input/cached/output): `mercury-3` $0.10/$0.01/$0.35 launch, $0.20/$0.02/$0.70 regular, 1M context; `mercury-2.5` $0.20/$0.02/$0.75, 260K; `mercury-2` $0.25/$0.025/$0.75, 128K; `mercury-edit-2`; `mercury-decide` $0.02 input — [models page](https://docs.inceptionlabs.ai/get-started/models) [V]
- **Vision**: chat models are text only; only `mercury-decide` accepts images (typed answers, no coordinates) — [FAQ](https://docs.inceptionlabs.ai/resources/faq), [Decisions](https://docs.inceptionlabs.ai/capabilities/decisions) [V]
- OpenAI-compatible, parallel and strict tool calls ([tool use](https://docs.inceptionlabs.ai/capabilities/tool-use)), JSON-schema output ([structured outputs](https://docs.inceptionlabs.ai/capabilities/structured-outputs)), `diffusing: true` streams the whole text at each denoising step ([streaming](https://docs.inceptionlabs.ai/capabilities/streaming)), `reasoning_effort` instant/low/medium/high ([efforts](https://docs.inceptionlabs.ai/capabilities/reasoning-efforts)) [V]
- Throughput: 1,068 tok/s claimed — [Inception](https://www.inceptionlabs.ai/blog/introducing-mercury-3) [V]; **OpenRouter measured a 160-254 tok/s median and ~1 s median latency** — [eesel](https://www.eesel.ai/blog/inception-mercury-3) [T]; an integrator saw 0.4-1 s to first text and 1-2 s per turn with 1-2 tool calls — [Curiosity](https://blog.curiosity.ai/blog/2026-10-mercury-3-diffusion-llm) [T]
- Browser agent result: 50% of 50 live Mind2Web tasks — [Inception](https://www.inceptionlabs.ai/blog/introducing-mercury-3) [V]
- Privacy policy allowed using submitted content for "training and refining our models"; zero retention only by arrangement — [privacy policy](https://docs.inceptionlabs.ai/support/privacy), [FAQ](https://docs.inceptionlabs.ai/resources/faq) [V]

### Inferences
- For a ~30-token action, 1,068 vs 200 tok/s saves ~120 ms, while first-token latency was ~0.4-1 s. The headline number does not address our bottleneck.

### Gaps
- Vendor TTFT for Mercury 3: not published (only "under 170 ms" for the separate, enterprise-only Mercury Voice, via eesel).

## Which other diffusion LLMs/VLMs are usable now?

### Takeaway
DiffusionGemma is the only credible open option with vision, but it is weaker than its autoregressive sibling and slow to first output on a Mac. The rest are research models or have no API.

### Cited Findings

| Model | Status | Vision | Verdict |
|---|---|---|---|
| DiffusionGemma 26B-A4B | Open, Apache-2.0, June 2026 — [card](https://huggingface.co/google/diffusiongemma-26B-A4B-it) | Yes | Experiment only |
| Nemotron-Labs-Diffusion-VLM-8B | Open weights; card names NVIDIA Source Code License (NSCLv1) — [card](https://huggingface.co/nvidia/Nemotron-Labs-Diffusion-VLM-8B) | Yes, up to 1540x1540 | Licence needs review; no GUI scores found |
| Gemini Diffusion | Research preview, no public API found — [AI TLDR](https://ai-tldr.dev/models/gemini-diffusion/) (secondary) | - | Not usable |
| Seed Diffusion | No API details found | - | Not usable |
| LLaDA 2.0/2.1-mini, Dream-VL-7B, MMaDA-8B, DiffusionVL | Open weights ([LLaDA2.1-mini](https://huggingface.co/inclusionAI/LLaDA2.1-mini), [Dream-VL](https://huggingface.co/Dream-org/Dream-VL-7B), [MMaDA](https://huggingface.co/Gen-Verse/MMaDA-8B-MixCoT), [DiffusionVL](https://huggingface.co/hustvl/DiffusionVL-Qwen2.5VL-7B)) | Some | Research only |

- DiffusionGemma vs Gemma 4 26B: Tau2 56.2 vs 68.2; MMMU Pro 54.3 vs 73.8; OmniDocBench error 0.319 vs 0.149 (lower is better); 256-token canvas, up to 48 steps; >1,100 tok/s on H100 — [card](https://huggingface.co/google/diffusiongemma-26B-A4B-it) [V]
- **On M5 Max (4-bit, 16.5 GB): time to first 256-token block 1.72 s / 2.52 s / 2.09 s at 128 / 512 / 2,048 prompt tokens; 110-164 tok/s; 11-17 denoising steps.** At test time llama.cpp Metal and mlx_lm could not load it — [AX Engine](https://github.com/defai-digital/ax-engine/blob/main/docs/DIFFUSIONGEMMA.md) [V for the engine]
- One-step "decision mode": 0.12 s per request on a DGX Spark; needs a vLLM nightly; single-token answers only — [Red Hat](https://developers.redhat.com/articles/2026/09/28/run-decision-model-vllm-and-red-hat-ai) [T]
- In Cloudflare's own test Clef-Flash beat the DiffusionGemma decision setup on most listed rows, e.g. function calling 98.8 vs 96.5, API-Bank 93.1 vs 83.7 — [Clef-Flash card](https://huggingface.co/Cloudflare/clef-flash) [V]

### Inferences
- If one-pass decisions are the goal, use Clef-Flash: it has GGUF files and Ollama support today, whereas I found DiffusionGemma decision mode only on vLLM.

### Gaps
- GUI grounding score for any diffusion VLM: not found. Fast-dLLM: only its weak agentic results below were found; not assessed as a runtime.

## Is "dLLM planner over AX text + small VLM for grounding" sensible? Where do dLLMs fail?

### Takeaway
The split (planner over text + small grounder) is sound. The diffusion part is not: for 15-30 token actions it is ~4-5x slower on a Mac than one autoregressive VLM that also sees the screen. It breaks even only above ~220 output tokens.

### Cited Findings
- ACL 2026 study: on embodied multi-step tasks Qwen-8B averaged 45.0% vs 7.5% for the best dLLM (LLaDA-8B); on BFCL-v3 multi-turn tool calls **every dLLM scored 0.0%** (Qwen-8B 12.5%). dLLMs loop on failed actions and more often produce malformed JSON. They were competitive for memory summarising and tool selection — [arXiv 2601.12979](https://arxiv.org/html/2601.12979v1) [T; 7-8B 2025-era models]
- Cause proposed for the loops: the sampler commits its most confident tokens first, so the just-failed action is re-issued before the failure is weighed — [arXiv 2609.38536](https://arxiv.org/abs/2609.38536) [T]
- Counter-evidence: as a **planner**, a trained diffusion model matched autoregressive success and cut plan-generation latency 39-46%, and repaired plans at 53.7% vs 27.0% — [Plan-and-Patch](https://arxiv.org/abs/2610.10786) [T, abstract only]

### Inferences
**[E] Step latency on M5 Max, ~2k-token prompt**, computed from the cited AX Engine and MLX card figures

| Design | Calculation | Total |
|---|---|---|
| A. Holo4-35B-A3B, 720p screenshot, 14-token action | 0.447 + 14/140 | **0.55 s** |
| B. Same, 1080p | 1.18 + 14/142 | 1.28 s |
| C. DiffusionGemma over AX text, AX gives target directly | time to first block | 2.09 s |
| D. C + Holo-3.1-4B grounding at 720p, sequential | 2.09 + 0.46 | **2.55 s** |
| E. Hypothetical one-step DiffusionGemma decision on Mac | 2048/3922 + 1.567/11 | ~0.66 s (no Mac runtime found) |
| F. Decision model over cached AX options | Nimble demo figure, short prompt | ~0.1 s, more when the list changes |
| G. Mercury 3 cloud + local grounding | ~1.0 + 30/200 + 0.46 | ~1.6 s, until Dec 28 |

- Break-even: denoising a 256-token block takes 2.089 - 0.522 = 1.57 s; at 142 tok/s an autoregressive model writes ~222 tokens in that time. Actions are 14-30 tokens. So diffusion pays only for long drafts or whole plans.
- Failure points for us: fixed-canvas floor on short outputs; multi-turn tool use; strict JSON; retry loops; lower vision quality.

### Gaps
- No published head-to-head of a 2026 dLLM and an autoregressive model on desktop control.

## RAM-tier recommendation

### Takeaway
Pick by RAM, then demote by measured speed. At every tier the AX/deterministic path runs first, and a cloud key remains the recommended planner below 36 GB, because small local models solve only ~10% of multi-step desktop tasks alone.

### Cited Findings
- Memory figures are the measured peaks and file sizes cited above. Qwen3.5-2B and -4B are Apache-2.0 — [2B](https://huggingface.co/Qwen/Qwen3.5-2B), [4B](https://huggingface.co/Qwen/Qwen3.5-4B)
- Qwen4-35B-A3B on Mac needs large builds: 23.7 GB text-only for 24 GB Macs, 30.9 GB with images for 36 GB+; 75-89 tok/s on M5 Pro — [Omko](https://huggingface.co/omko-ai/Qwen4-35B-A3B-AppleSilicon-24GB-MLX) [V]

### Inferences

| RAM | AX/text decision | Vision grounder | Local planner | Model memory | Expected step |
|---|---|---|---|---|---|
| **8 GB** | Qwen3.5-2B 4-bit, or Swooplet-Omni-2B as opt-in (LFM licence) | Holo-3.1-0.8B **8-bit**, loaded on demand | None; cloud key, or simple commands only | ~2-4 GB | AX ~0.2 s cached; vision 2-6 s on M1-M4 [E] |
| **16 GB** | Holo-3.1-4B doing both jobs | **Holo-3.1-4B 4-bit** (0.8B 8-bit on base M1-M4) | Cloud; Holo-3.1-4B as weak offline fallback | ~5 GB | 720p vision ~2 s on M5, ~6 s on M4 [E] |
| **24 GB** | **Clef-Flash 9B Q4** (Apache-2.0) | Holo-3.1-4B 4-bit + zoom | Cloud; Holo-3.1-9B Q4 as offline option | ~12-13 GB | ~0.9 s vision on M5 Pro, ~3 s on M4 Pro [E] |
| **36 GB** | Clef-Flash if it fits, else the 4B | Holo-3.1-4B for speed | **Holo4-35B-A3B 4-bit** (Apache-2.0), 22.5 GB peak | ~23-28 GB, tight | ~1.1 s on M5 Pro, ~1.8 s on M4 Max [E] |
| **48-64+ GB** | Clef-Flash | Holo-3.1-4B 8-bit | Holo4-35B-A3B 4-bit default; **Muse Glimmer 1.5 30B INT4** as slow async planner | ~35-55 GB | **0.55 s at 720p on M5 Max (measured inputs)** |

- Speed demotion: if the calibration call at 720p exceeds 1.5 s, use the 0.8B or crops and let AX carry the load, whatever the RAM.
- Keep ~40% of RAM free for apps, speech models and the KV cache. Default macOS GPU memory limits should be checked at runtime. (Judgement, not sourced.)
- Blocklist as defaults: Holo4-27B, Holo2-30B (non-commercial), Nimble v3 (non-commercial), UI-Venus-2-9B (licence pending), OpenSkydive-9B (research preview), Gemma for pointing (inaccurate).
- User may still select any model through Ollama/LM Studio; show a licence badge.

### Gaps
- Holo4-35B-A3B as a planner over AX text, and the combined footprint with STT/TTS, are untested.

## dLLM verdict and falsifiable experiment

### Takeaway
**No** to diffusion LLMs in the v1 control loop, as planner or grounder. **Do** ship decision models. Revisit only if the test below passes. Confidence: high for Mercury (service ending); high for DiffusionGemma today on Mac; moderate for the long term, given Plan-and-Patch.

### Cited Findings
- Basis: [Mercury wind-down](https://docs.inceptionlabs.ai/support/wind-down), [DiffusionGemma M5 Max timings](https://github.com/defai-digital/ax-engine/blob/main/docs/DIFFUSIONGEMMA.md), [agentic reality check](https://arxiv.org/html/2601.12979v1), [Plan-and-Patch](https://arxiv.org/abs/2610.10786)

### Inferences
**Experiment (about one engineering day once a Mac is available)**
- Data: 200 recorded macOS states (AX list of up to 80 controls + 720p screenshot + instruction + correct action), 10 apps, at least 30% with sparse AX. Plus 30 live multi-step tasks, 3 runs each.
- Arms: (1) Holo4-35B-A3B MLX 4-bit, screenshot; (2) Clef-Flash over AX options, Holo-3.1-4B fallback; (3) DiffusionGemma 4-bit over AX text, same fallback; (4) Gemma 4 26B-A4B over AX text, same prompt, to isolate diffusion from model family.
- Machines: one M5 Max or M5 Pro and one M4-class Mac. Warm models, 5 repeats, screen-ready to action-parsed; report p50 and p95.
- **The "No" is falsified if arm 3 has p50 of 600 ms or less, AND action accuracy within 2 points of the best other arm, AND at least 99% valid actions, AND a repeated-failed-action rate no higher than arm 4.** Otherwise "No" stands.
- Prediction: arm 3 fails on latency alone (~2 s). Separately log plans over 220 tokens; if diffusion is at least 30% faster at equal success there, allow it as an optional async planner.

### Gaps
- Needs Apple hardware; the Linux sandboxes cannot produce these timings.
