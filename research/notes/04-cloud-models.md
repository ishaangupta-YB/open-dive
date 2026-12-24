# Cloud models for a real-time macOS computer-use agent (BYO key)

**All URLs accessed 2026-12-24.** Labels: **[V]** = vendor-reported, **[I]** = measured by someone other than the model's vendor, **[C]** = small test by an open-source clone author (tiny samples), **[calc]** = my arithmetic.
No model API was called for these notes: we had no OpenAI / Anthropic / Google / DeepSeek / Cerebras key. Every latency below is someone else's number and must be re-measured on our own harness.

## 0. Recommendation: which model per role, and what does a 10-step task cost?

### Takeaway
Ship a provider-neutral role router. The strongest evidence-backed starting set is `gemini-live-1` or `gpt-live-1.2` (voice), `claude-haiku-5-5` (default actor), `gpt-6.2-sol` low effort + `ultrafast` (fast), `deepseek-flash` (cheap, and it **does** accept images), `claude-opus-5-6` / `claude-sonnet-5-6` (accuracy), AX tree first with `holo4-35b-a3b` as fallback grounder, and OpenAI Decisions `gpt-6-luna` as verifier.

### Cited Findings (inputs are cited in the sections below)

| Role | Default | Fast | Cheap | Best accuracy |
|---|---|---|---|---|
| Realtime conversational front end | `gemini-live-1` (GA; 0.55 s first audio [I]) if the user has a Google key; `gpt-live-1.2` with **client delegation** if they have an OpenAI key | `gemini-4-live` (0.41 s first audio [I]) | `muse-realtime-voice-1.0` ($0.02/min) or local STT + TTS (see the voice notes) | `gemini-live-duplex-1` (highest AA speech index of the Google/OpenAI rows I read, 91 [I]) or `gpt-live-1.2` (88 [I]) |
| Planner / actor (one model, sees screen, emits batched actions) | `claude-haiku-5-5`, `effort: low` | `gpt-6.2-sol`, `reasoning.effort: low`, `service_tier: ultrafast`, over WebSocket. Experimental: Cerebras `qwen-3.8-27b` | `deepseek-flash`; even cheaper `muse-ember-1.1` | `claude-opus-5-6`; `claude-sonnet-5-6` is within 1-2 points at half the price |
| Grounder (only when the AX tree has no usable element) | none: use the actor's own pixel clicks + zoom | Cerebras `inkling-2-small` (limited preview) | `holo4-35b-a3b` (Apache-2.0, also runs locally) | self-hosted `beipo-ai/NorthCUA-Mini` (92.4 ScreenSpot-Pro [V]) |
| Verifier (is step done? risky? stale?) | Deterministic AX/window/pixel diff first, then OpenAI Decisions API with `gpt-6-luna` | same | `gemini-decision-2` | `claude-sonnet-5-6` on final state only |

**Cost per typical 10-step task [calc]**

Assumptions: 10 model turns; one 1280x800 screenshot plus 1,500 tokens of trimmed AX text per turn; 2,000-token system prompt; 250 tokens of tool-result text per turn; 300 output tokens per turn **including** hidden reasoning; append-only history (nothing pruned); tool-definition overhead 4,520 tokens for Claude's toolset [V] and an **assumed** 600 for others. Screenshot tokens: Claude `ceil(1280/28)*ceil(800/28)` = 1,334; OpenAI `40*25*1.2` = 1,200 (multiplier published for `gpt-6-astra`; **assumed** for other GPT-6.x); DeepSeek 1,024 (its cap); Gemini 1,120 (its default); Groq 2,048 (flat); others **assumed** 1,100. "Cached" = each turn's prefix is read from cache and only new tokens are written, at the listed cache-write price where there is one.

Formula: `sum over k=1..10 of [prev_context*cache_read + (context_k - prev_context)*(cache_write or input) + 300*output]`, with `context_k = system + tools + k*(image + 1500 + 250) + (k-1)*300`.

| Model ID | Total input tokens over 10 turns | Cached | Uncached |
|---|---|---|---|
| `muse-ember-1.1` | 196,250 | **$0.0037** | $0.0148 |
| `deepseek-flash` off-peak / peak | 192,070 | **$0.0072 / $0.0145** | $0.0306 / $0.0612 |
| `gpt-6-luna` | 201,750 | $0.0075 | $0.0217 |
| `claude-haiku-5-5` | 248,320 | **$0.0086** | $0.0263 |
| `holo4-35b-a3b` (as actor) | 196,250 | $0.021 | $0.065 |
| `gemini-3.5-flash-lite` | 197,350 | $0.023 | $0.067 |
| `holo4-27b` (as actor) | 196,250 | $0.029 | $0.088 |
| `gpt-6.1-terra` standard / fast tier | 201,750 | $0.067 / $0.134 | $0.217 / $0.434 |
| `gemini-helium` | 197,350 | $0.086 | $0.319 |
| `gpt-6.2-sol` standard | 201,750 | $0.134 | $0.434 |
| `claude-sonnet-5-6` | 248,320 | **$0.151** | $0.527 |
| Cerebras `qwen-3.8-27b` | 196,250 | $0.199 (no cache discount) | $0.199 |
| Groq `qwen/qwen3.8-27b` | 248,390 | cache price not found | $0.211 |
| `claude-opus-5-6` | 248,320 | **$0.302** | $1.05 |
| `gpt-6.2-sol` ultrafast (promo price) | 201,750 | **$0.401** | $1.30 |
| `gpt-6.3-astra` | 201,750 | $0.535 | $1.73 |
| `claude-fable-5-2` | 248,320 | $0.562 | $2.11 |
| `claude-opus-5-5` fast mode | 248,320 | $0.604 | $2.11 |

Add-ons for the same task [calc]:
- Voice, 1 minute: `gpt-live-1.2` $0.05 (audio) or $0.07 (audio + video); `gemini-live-duplex-1` $0.09 or $0.105; `gemini-live-1` about $0.01 (1 min input audio $0.005 + ~15 s speech at $0.018/min), or about $0.025 with 1 FPS video; `muse-realtime-voice-1.0` $0.02.
- Verifier, 10 calls at image + 800 text tokens: `gpt-6-luna` Decisions $0.0020; `gemini-decision-2` $0.0019.
- Grounder, 10 calls at 1,350 in + 20 out: `holo4-35b-a3b` $0.0045; Cerebras `qwen-3.8-27b` $0.0137; Cerebras `inkling-2-small` $0.0029.

Whole-stack totals (voice 1 min + actor cached + verifier) [calc]:
- **Default**: `gemini-live-1` audio only $0.010 + Haiku $0.0086 + verifier $0.002 = **~$0.02**; with `gpt-live-1.2` instead = **~$0.06**.
- **Fast**: `gpt-live-1.2` $0.05 + Sol ultrafast $0.401 + verifier $0.002 = **~$0.45**. The promo ends 2027-02-28; then ultrafast is 6x standard, so the actor part becomes ~$0.80.
- **Cheap**: `muse-realtime-voice-1.0` $0.02 (or local voice, $0) + DeepSeek off-peak $0.0072 + verifier $0.002 = **~$0.03 (or ~$0.01)**.
- **Best accuracy**: `gpt-live-1.2` $0.05 + Opus 5.6 $0.302 + 10 grounder calls $0.0045 + verifier $0.002 = **~$0.36**; with Sonnet 5.6 instead **~$0.21**.

### Inferences
- **Caching is worth 3-4x** on this workload, so an append-only transcript matters more than picking a slightly cheaper model. Dropping old screenshots breaks the prefix.
- Haiku 5.5 as the default is a judgment call, not a benchmark win. For it: native computer toolset with zoom and batching, $0.009 per task, 72.4% OSWorld 2.1 offline [V], and the top row in the one third-party desktop-planner test I found [C]. Against it: DeepSeek (83.3%) and Muse Ember (75.7%) report higher vendor scores at lower prices, and AA measures 5.05 s to first answer at low effort [I]. **Bake off Haiku 5.5, GPT-6 Luna, GPT-6.2 Sol low, DeepSeek flash non-thinking, Gemini Helium minimal, Muse Ember 1.1 on our own macOS task set before freezing the default.**
- Haiku 5.5 reprices 5x above 100K prompt tokens (the whole request), so compact before 100K. A 10-step task ends near 40K.
- Bias disclosure: these notes were written by a Claude model. The default pick is the one place that could matter; the bake-off above is the control.

### Gaps
- No source measures time from screenshot to click for these API models with a real 1280x800 image. That is the number we need.
- Actual output tokens per step vary with effort; each extra 100 output tokens per step adds $0.0005 (Haiku) to $0.02 (Opus) per task [calc].

## 1. OpenAI: computer use, realtime voice with image input, and what powers Skydive

### Takeaway
Skydive runs on **GPT-6.1 Terra** with a private streaming audio + screen pipeline; no public API exposes it. The closest public pieces are `gpt-live-1.2` (full duplex, takes screen video) plus the Responses API `{"type":"computer"}` tool on any GPT-6.x model.

### Cited Findings
**Skydive**
- Powered by GPT-6.1 Terra — [GPT-6.1 Terra system card, Skydive appendix added 2026-12-14](https://deploymentsafety.openai.com/gpt-6-1-terra)
- "Sends a live video feed of the entire desktop so the model can see the screen continuously, including while actions are running"; voice goes "straight into the model as a stream of audio tokens". The page names no separate voice model and mentions neither the accessibility tree nor an API — [OpenAI](https://openai.com/index/meet-skydive/)
- 17x (Default) / 26x (Fastest) quicker see-then-click than existing ChatGPT computer use on the same model; OSWorld 2.1 at ~2 min vs ~11 min per task with similar accuracy [V] — [OpenAI](https://openai.com/index/meet-skydive/)
- A "two-step system" monitors responses and actions in real time — [system card](https://deploymentsafety.openai.com/gpt-6-1-terra)
- No public OpenAI API for the full Skydive experience was found by a clone author either [C] — [Opensky latency notes](https://raw.githubusercontent.com/saadkamal/opensky/HEAD/docs/latency.md)

**Text/vision models.** All four flagships list computer use, 1.05M context, 128K output — [models](https://developers.openai.com/api/docs/models). Prices per 1M tokens, ≤272K input — [pricing](https://developers.openai.com/api/docs/pricing)

| ID | In / cached / 30-min cache write / out | Fast tier in/out | Effort levels |
|---|---|---|---|
| `gpt-6.3-astra` | 8 / 0.40 / 10 / 40 | 16 / 80 | low-max |
| `gpt-6.2-sol` | 2 / 0.10 / 2.50 / 10 | 4 / 20; ultrafast 6 / 30 | low-max |
| `gpt-6.1-terra` | 1 / 0.05 / 1.25 / 5 | 2 / 10 | none-max |
| `gpt-6-luna` | 0.10 / 0.01 / 0.125 / 0.50 | 0.20 / 1 | none-max |

- Ultrafast supports only GPT-6.2 Astra, GPT-6.2 Sol, GPT-6 Astra, GPT-6.1 Sol; WebSockets strongly recommended — [Ultrafast mode](https://developers.openai.com/api/docs/guides/ultrafast-mode). **GPT-6.1 Terra is not on it.** 6.2 promo price ends 2027-02-28, then 6x standard — [pricing](https://developers.openai.com/api/docs/pricing)
- WebSocket mode: up to roughly 40% faster end to end on rollouts with 20+ tool calls [V]; `generate: false` pre-warms request state — [WebSocket mode](https://developers.openai.com/api/docs/guides/websocket-mode)

**Computer tool (Responses API)** — [guide](https://developers.openai.com/api/docs/guides/tools-computer-use)
- Request: `{"type":"computer"}`; no display size.
- Response item: `{"type":"computer_call","call_id":"...","actions":[{"type":"click","button":"left","x":405,"y":157},{"type":"type","text":"penguin"}],"status":"completed"}`. `actions` is an **ordered batch**: run all, then screenshot once.
- Actions: `click, double_click, drag, move, scroll, keypress, type, wait, screenshot`; optional modifier `keys`.
- Reply: `computer_call_output` with `{"type":"computer_screenshot","image_url":"data:image/png;base64,...","detail":"original"}`, then `previous_response_id` or full replay.
- **Coordinates: absolute pixels of the screenshot sent.** `detail:"original"` is recommended for computer use — [vision guide](https://developers.openai.com/api/docs/guides/images-vision)
- `pending_safety_checks` must be acknowledged before continuing — [AI SDK OpenAI provider](https://ai-sdk.dev/providers/ai-sdk-providers/openai)
- Image tokens: `ceil(w/32)*ceil(h/32)*1.2` for `gpt-6-astra` — [vision guide](https://developers.openai.com/api/docs/guides/images-vision)
- An alternative path has the model write code run in a persistent session (`exec_py` with PyAutoGUI) — [guide](https://developers.openai.com/api/docs/guides/tools-computer-use)

**Voice models with image/video input**

| ID | Visual input | Price | Notes |
|---|---|---|---|
| `gpt-live-1.2` | live video over WebRTC | $0.05/min active, +$0.02/min video, $0.02/min standby | full duplex; `v1/live/sessions` — [model page](https://developers.openai.com/api/docs/models/gpt-live-1.2) |
| `gpt-realtime-2.1` | still images | audio 32 in / 64 out; text 4 / 24; image 5 in per 1M | function calling, reasoning effort — [model page](https://developers.openai.com/api/docs/models/gpt-realtime-2.1) |
| `gpt-realtime-2.1-mini` | still images | audio 10 / 20; text 0.60 / 2.40; image 0.80 in | [pricing](https://developers.openai.com/api/docs/pricing) |

- GPT-Live has two delegation modes, fixed at session creation: *Responses* (OpenAI runs the backend model) and *client* ("any model, agent harness, or service") — [Live guide](https://developers.openai.com/api/docs/guides/live)
- Screen sharing is supported, but GPT-Live "samples and resizes incoming video frames. It may miss brief movements or misread small text" — [WebRTC guide](https://developers.openai.com/api/docs/guides/voice-webrtc)
- Responses delegation passes up to eight sampled frames to the backend. Client delegation passes **no** frames and no task text: the app must collect transcripts and send its own screenshots. Results return via `session.commentary.append` (spoken) or `session.thinking.append` (silent), 500 tokens per append — [delegation guide](https://developers.openai.com/api/docs/guides/live-delegation)

**Decisions API (verifier)**
- `POST /v1/decisions`, GA, only `gpt-6-luna`; text/image/JSON in, typed `predicate` / `choice` / `score` with probabilities out; "about 10x faster than the Responses API" [V]; $0.10 per 1M input, output tokens free; up to 400 questions per request — [Decisions](https://developers.openai.com/api/docs/guides/decisions)
- Five judgments on one screenshot: 736 ms vs 2,619 ms to first text on Responses (single run) [C]; ~0.4 s median for one safety decision [C] — [Freefall README](https://github.com/walidboulanouar/freefall)

### Inferences
- `gpt-live-1.2` with client delegation is the best structural match for a BYO-model product: voice stays on OpenAI, the actor can be any vendor, and screenshots stay under our control. It costs one extra hop per command versus Skydive's single model.
- GPT-6.1 Terra by API is not a Skydive substitute on speed: AA measures 3.7 s to first answer at low effort [I]. Skydive's gain comes from the private serving path.

### Gaps
- GPT-Live video sampling rate, resolution and session limits: not stated on the pages I read.
- GPT-6.3 Astra and GPT-6.2 Sol OSWorld 2.1 scores from OpenAI: not found (DeepSeek's model card cites 75.5 for GPT-6.2 Sol).

## 2. Anthropic: models, computer toolset, zoom, batching, fast mode, caching

### Takeaway
Use `computer_toolset_20260801` (GA, no beta header). It returns several actions per turn, has zoom on by default, and uses absolute screenshot pixels. Fast mode is on Opus 5.5 and Fable 5.2 on the Claude API today, not yet on Opus 5.6.

### Cited Findings
Prices per 1M tokens; 1M context — [pricing](https://platform.claude.com/docs/en/about-claude/pricing)

| ID | In / 5-min cache write / cache read / out | Notes |
|---|---|---|
| `claude-opus-5-6` | 4 / 5 / 0.20 / 20 | released 2026-12-21; requires 30-day data retention (claude-api skill) |
| `claude-sonnet-5-6` | 2 / 2.50 / 0.10 / 10 | released 2026-12-21 |
| `claude-haiku-5-5` | 0.10 / 0.125 / 0.01 / 0.50 (≤100K prompt) | 0.50 / 0.625 / 0.05 / 2.50 above 100K |
| `claude-fable-5-2` | 8 / 10 / 0.20 / 40 | 30-day retention |
| `claude-opus-5-5` | 4 / 5 / 0.20 / 20; fast mode 8 / 40 | use when zero data retention is needed |

(Table also uses Anthropic's bundled `claude-api` skill, model table cached 2026-12-10.)

**Computer toolset** — [docs](https://platform.claude.com/docs/en/agents-and-tools/tool-use/computer-use-tool.md)
- Declare `{"type":"computer_toolset_20260801"}`: no `name`, no display size. Optional `configs` per member (e.g. `{"zoom":{"enabled":false}}`), `cache_control`.
- 17 members, each its own `tool_use` with `"toolset_name":"computer"`: `screenshot, zoom, left_click, right_click, middle_click, double_click, triple_click, left_click_drag, mouse_move, left_mouse_down, left_mouse_up, cursor_position, scroll, type, key, hold_key, wait`. **The action is the block's `name`, not `input.action`.**
- `zoom` takes `region:[x0,y0,x1,y1]`; later clicks still use full-screenshot coordinates.
- **Batching:** several `tool_use` blocks per turn. Run in order, stop at the first failure, return one `tool_result` per block, each echoing `toolset_name`; only `screenshot` and `zoom` need an image.
- **Coordinates: absolute pixels, origin top-left.** On Retina (2x), downscale the capture or halve the coordinates.
- Oversized screenshots are **rejected**, not resized: max 2,576 px long edge and 4,784 visual tokens. Tokens = `ceil(w/28)*ceil(h/28)`. Recommended desktop size 1280x720 or 1024x768; avoid above 1920x1080.
- Definition overhead ~4,520 tokens; disabling zoom saves ~410.
- Older `computer_20251124` returns 400 on Opus/Sonnet 5.5 and 5.6, Haiku 5.5 and Fable 5.2 on the Claude API (claude-api skill).
- The docs still warn that latency "might be too slow compared with regular human-directed computer actions".
- Screenshots returned by tools are scanned by prompt-injection classifiers.
- Put instruction text **before** the image; tiling and grid overlays gave no consistent gain; use zoom for small targets (tested on 4.6/4.7 models) [V] — [best practices](https://claude.com/blog/best-practices-for-computer-and-browser-use-with-claude)

**API behaviours that affect our client** (claude-api skill)
- Opus/Sonnet 5.6: thinking cannot be disabled; default effort is `medium`, so set `low`. Haiku 5.5 accepts `thinking:{"type":"disabled"}` at `high` effort or below.
- Forced `tool_choice` (`any`/`tool`) returns 400 on Opus/Sonnet 5.5+ and Fable 5.1+.
- **Editing history can return 400** on the 5.6 models ("preserved thinking"): do not prune old screenshots, compact instead.
- Set `eager_input_streaming: true` on custom tools to receive arguments as they generate, and validate them ourselves.
- Minimum cacheable prefix 512 tokens on current models. The beta `thread` field keeps history server-side for smaller requests and lower time to first token.
- Handle `stop_reason: "refusal"`.

**Fast mode:** `speed:"fast"`, up to 2.5x output tokens/s [V]: Opus 5.5 ($8/$40) and Fable 5.2 ($16/$80) on the Claude API (claude-api skill). For Opus 5.6 it is on Google Cloud and "coming soon to the native Claude Platform" — [Opus 5.6 announcement](https://www.anthropic.com/news/claude-opus-5-6)

### Inferences
- Fast mode raises output speed, not time to first token. Computer-use turns are short, so expect a small gain.
- The toolset overhead (~4.5K tokens) costs almost nothing once cached.

### Gaps
- No speech-to-speech or realtime audio API turned up in the Anthropic docs I consulted; I did not search for one exhaustively. Assume a separate voice provider.

## 3. Google, xAI, Meta (Llama's successors), Qwen, Kimi, GLM, MiniMax, Mistral

### Takeaway
Google has the most complete second stack: native desktop computer use plus live voice with 1 FPS screen video. Llama is effectively superseded by Meta's **Muse** line, and Muse has a native computer tool and an official macOS computer-use sample.

### Cited Findings
**Google** — [models](https://aistudio.google.com/docs/models), [pricing](https://aistudio.google.com/docs/pricing), [computer use](https://aistudio.google.com/docs/computer-use) (docs moved from ai.google.dev to aistudio.google.com)

| ID | In / cached / out per 1M |
|---|---|
| `gemini-4-carbon` | 4 / 0.20 / 20 |
| `gemini-4-neon` | 3 / 0.15 / 15 |
| `gemini-helium` | 1.50 / 0.075 / 7.50 |
| `gemini-4-hydrogen` | 1.50 / 0.075 / 7.50 |
| `gemini-3.5-flash-lite` | 0.30 / 0.03 / 2.50 |

- Tool: `{"type":"computer_use","environment":"browser|mobile|desktop"}`. The page never names macOS. Works on the five models above plus `gemini-3.8-flash` and `gemini-3-flash-preview`.
- 17 desktop actions as function calls with an `intent` string: `click, double_click, triple_click, middle_click, right_click, mouse_down, mouse_up, move, type, drag_and_drop, wait, press_key, key_down, key_up, hotkey, take_screenshot, scroll`.
- **Coordinates are normalized 0-999**: `px = int(coord/1000*dimension)`. The API returns `safety_decision: require_confirmation` for risky actions.
- An image is 1,120 tokens by default, 280 at `low` — [media resolution](https://aistudio.google.com/docs/media-resolution)
- Caching is implicit only on the Gemini 4 generation.
- `gemini-live-1` (GA): audio in $0.005/min, audio out $0.018/min, video ~$0.015/min at 1 FPS. `gemini-live-duplex-1` (v1beta, full duplex, English-optimized, async tools only, "not intended for always-on applications"): $0.09/min, $0.105 with video. `gemini-4-live`: video $0.002/min.
- **Video is capped at 1 FPS. Audio + video sessions are limited to 2 minutes, audio-only to 15,** unless extended through session-management techniques — [Live capabilities](https://aistudio.google.com/docs/live-api/capabilities)
- `gemini-decision-2`: yes/no, choice and score over images etc.; $0.10 per 1M input, no output charge — [pricing](https://aistudio.google.com/docs/pricing)

**xAI:** `grok-4.7` $2 / 0.50 cached / $6, 500K context, image input; `grok-voice-3.0` $0.08/min — [xAI models](https://docs.x.ai/docs/models). No computer-use API tool found in the docs index (only Grok product pages). AA: 11.45 s to first answer at low effort [I].

**Meta** — [models](https://dev.meta.ai/docs/models), [computer use](https://dev.meta.ai/docs/computer-use), [pricing](https://dev.meta.ai/docs/pricing-rate-limits)
- `muse-wonder-1.0` $4 / 0.20 / 20; `muse-spark-1.3` $1.25 / 0.15 / 4.25; **`muse-ember-1.1` $0.07 / 0.002 / 0.35** (text, image, video, audio, PDF; no long-context surcharge).
- Native tool `{"type":"computer"}` on the Responses API with the same `computer_call.actions[]` shape as OpenAI; Muse Ember can run it too. **The native tool returns pixels; a custom function tool must use a 0-1000 grid.**
- Official macOS sample `metacua`, in **Swift and Python** — [cookbook](https://dev.meta.ai/docs/cookbook/computer-use-macos)
- `muse-realtime-voice-1.0`: speech-to-speech over WebSocket, hands tools to your own agent, $0.02/min.
- Open weights: `muse-spark-open` (816B MoE), `Muse-Glimmer-30B` / `1.5-30B` (vision).
- **Llama:** OpenRouter's catalogue still lists `meta-llama/llama-4-maverick` and `llama-4-scout` (image input) and no newer Llama — [OpenRouter API](https://openrouter.ai/api/v1/models). Groq serves only text models `llama-3.1-8b-instant` and `llama-3.3-70b-versatile` — [Groq models](https://console.groq.com/docs/models)

**Others** (IDs, input types and prices per 1M from [OpenRouter API](https://openrouter.ai/api/v1/models); all accept images and tools)

| OpenRouter ID | Open weights | In / out | OSWorld 2.1 partial [V] |
|---|---|---|---|
| `qwen/qwen4-max` | no | 1.42 / 4.27 | not found |
| `qwen/qwen4-35b-a3b` | yes | 0.02 / 0.15 | not found |
| `qwen/qwen3.8-27b` | yes | 0.06 / 1.96 | 48.0 on OSWorld 2.0 |
| `moonshotai/kimi-k3.1-pro` | yes | 0.30 / 8 | 79.6 |
| `z-ai/glm-5.4` | yes | 1.40 / 4.40 | not found |
| `minimax/minimax-m4` | no | 0.80 / 3.10 | 80.0 |
| `minimax/minimax-m3.1-flash` | yes | 0.15 / 0.60 | 62.0 on OSWorld 2.0 (official board) |
| `mistralai/mistral-5-flash` | yes | 0.084 / 0.24 | not found |

- `qwen3.8-27b`: OSWorld-Verified 84.3, WebArena-Verified 64.8, AndroidWorld 81.9 [V] — [model card](https://huggingface.co/Qwen/Qwen3.8-27B)
- Kimi K3.2 Flash was released 2026-12-22 — [BenchLM](https://benchlm.ai/benchmarks/osworld-2-1-offline). I did not evaluate it.

### Inferences
- "Llama-relevant models" in the user's request should be read as Meta Muse (cloud + open weights) plus Qwen/Holo for local use.
- Meta's tool being shape-compatible with OpenAI's means one adapter covers both.
- OpenRouter shows the cheapest route, which may be a quantized host; pin providers before trusting quality.

### Gaps
- Computer-use coordinate conventions for Kimi, GLM, MiniMax and Mistral: not found. Calibrate each with a known-target image.
- Gemini Helium OSWorld score: not found.

## 4. DeepSeek: does the latest flash accept images?

### Takeaway
**Yes.** API ID `deepseek-flash` = DeepSeek-V4.1-Flash-1214 (2026-12-14, open weights) takes images and was specifically trained for computer use. It is a real screenshot-driven actor, not just a text planner. `deepseek-v4-pro` has no vision.

### Cited Findings
- `deepseek-flash`: 1M context, vision yes, tool calls yes, Chat Completions + Responses + Anthropic-format endpoints. Off-peak $0.15 in / $0.003 cached / $0.60 out; **peak is double** (01:00-04:00 and 06:00-10:00 UTC, Mon-Fri). `deepseek-v4-pro`: vision **No**; $0.66 / 0.022 / 1.98 off-peak — [pricing](https://api-docs.deepseek.com/quick_start/pricing)
- Computer use supported on 1214 and later; older checkpoints "not recommended". Works in DeepSeek Harness, Codex and Cua Driver. macOS 14+ — [computer use guide](https://api-docs.deepseek.com/guides/computer_use)
- Images: max **1,024 tokens** each, resized to about 1300x1300 pixels' worth; allowed in tool results; up to 600 per request. The guide says nothing about coordinates — [vision guide](https://api-docs.deepseek.com/guides/vision)
- Thinking is on by default; disable with `{"thinking":{"type":"disabled"}}` — [thinking mode](https://api-docs.deepseek.com/guides/thinking_mode)
- OSWorld 2.1 offline subset: 83.3 [V], against 87.2 Claude Opus 5.5 and 75.5 GPT-6.2 Sol in the same table — [model card](https://huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash-1214)
- openJiuwen agent + this model: **47.2% binary / 78.3% partial on all 108 OSWorld 2.1 tasks at $0.389 per task**, screenshots only. Shown on the maintainers' board but flagged `official: false`, self-reported, one run, trajectories public — [OSWorld-V2 board data](https://osworld-v2.xlang.ai/static/data/leaderboard/official-results.json)
- Speed: 186-211 tokens/s, 0.8-1.0 s to first token, but **28-33 s to first answer** at high/max thinking [I] — [Artificial Analysis](https://artificialanalysis.ai/leaderboards/models)
- Together serves it as `deepseek-ai/DeepSeek-V4.1-Flash-1214` ($0.24 / $0.96) and `-fast` ($0.48 / $1.92), with a US-only option — [Together](https://docs.together.ai/docs/serverless-models)

### Inferences
- For interactive use, turn thinking off or use `low`; the high-effort numbers are unusable live.
- The ~1.7 MP / 1,024-token image cap means dense Retina screens need cropping to the active window.
- As a text-only planner over the AX tree it is also attractive ($0.003 cached input), but there is no longer a reason to deny it the screenshot.
- Offer the Together US route in settings for users who don't want screens sent to DeepSeek's own API.

### Gaps
- Non-thinking latency and accuracy: not found. Coordinate convention: not documented; test absolute pixels vs 0-1000.

## 5. Fast inference hosts

### Takeaway
Only Cerebras and Groq are in a different speed class, and each has one practical vision + tools model: **Qwen 3.8 27B**. No published source measures its time to first token with an image on either host.

### Cited Findings

| Host | Vision + tools model | Speed | Price in/out | Limits |
|---|---|---|---|---|
| Cerebras | `qwen-3.8-27b` | ~1,850 t/s [V] | 0.99 / 1.49 | 128K context; 10 images per request (2 on free); base64 only; 300 RPM — [model](https://inference-docs.cerebras.ai/models/qwen-3.8-27b) |
| Cerebras | `inkling-2-small` (limited preview) | ~1,500 t/s [V] | 0.19 / 1.50 | 262K context; 750 RPM — [model](https://inference-docs.cerebras.ai/models/inkling-2-small) |
| Groq | `qwen/qwen3.8-27b` (**preview**, not for production) | ~450 t/s [V] | 0.80 / 4.00 | **3 images per request; 2,048 tokens per image** — [vision](https://console.groq.com/docs/vision), [model](https://console.groq.com/docs/model/qwen/qwen3.8-27b) |
| Groq | `meta-models/muse-spark-open` (limited preview, contact sales) | 350 t/s [V] | not public | 5 images per request — [vision](https://console.groq.com/docs/vision) |
| SambaNova | `MiniMax-M3.1-Flash`, `gemma-4-31B-it` listed | not found | 0.30 / 1.20; 0.38 / 1.15 | image support on this host not confirmed — [models API](https://api.sambanova.ai/v1/models) |
| Together | DeepSeek V4.1 Flash 1214 (+ fast), Kimi K3.1 Pro, MiniMax M3.1 Flash, Muse Glimmer 30B, Inkling 2 Small | not found | see [Together](https://docs.together.ai/docs/serverless-models) | |
| Fireworks | not retrieved (API needs a key) | not found | not found | |
| OpenRouter | nearly everything | its latency fields were empty in the public endpoint API | per model | good single-key option |

- Cerebras caching gives **no price discount** — [prompt caching](https://inference-docs.cerebras.ai/capabilities/prompt-caching)
- Neither Cerebras nor Groq appears among the 10 hosts AA tracks for Qwen3.8 27B — [Artificial Analysis](https://artificialanalysis.ai/models/qwen3-8-27b/providers)

**First-party latency, Artificial Analysis [I]** — [leaderboard](https://artificialanalysis.ai/leaderboards/models). Time to first *answer* token includes thinking, averaged over AA's single-request and multi-turn agentic workloads. No screenshots involved, so use it for ranking, not as a click-latency estimate. Last column [calc] = time to first answer + 80 action tokens.

| Model (effort) | First answer | t/s | One action turn |
|---|---|---|---|
| `gpt-6-luna` (none) | 1.09 s | 119 | ~1.8 s |
| `gpt-6-luna` (low) | 1.91 s | 116 | ~2.6 s |
| `gpt-6.2-sol` (low) | 1.76 s | 64 | ~3.0 s |
| `gemini-helium` (minimal) | 2.89 s | 206 | ~3.3 s |
| `gpt-6.3-astra` (low) | 2.22 s | 51 | ~3.8 s |
| `gemini-3.5-flash-lite` | 4.51 s | 332 | ~4.8 s |
| `gpt-6.1-terra` (low) | 3.71 s | 59 | ~5.1 s |
| `claude-haiku-5-5` (low) | 5.05 s | 226 | ~5.4 s |
| `muse-ember-1.1` (high; lower not listed) | 6.78 s | 280 | ~7.1 s |
| `claude-sonnet-5-6` (low) | 6.99 s | 156 | ~7.5 s |
| `claude-opus-5-6` (low) | 9.14 s | 120 | ~9.8 s |

### Inferences
- GPT-6.2 Sol at low effort already answers faster than Terra, and it alone of the two has Ultrafast; hence the "fast" pick.
- AA's Haiku figure and Freefall's 3.4 s for a *whole* fixture task conflict; workload size explains some of it. This is the first thing to measure.
- Cerebras TPM limits (150K uncached tokens/min) bind before RPM when sending screenshots.

### Gaps
- Ultrafast tokens/s for GPT-6.2 Sol: no figure on the docs page.

## 6. Benchmarks

### Takeaway
OSWorld 2.x is now the relevant benchmark; OSWorld-Verified is near saturation. Almost every current score is **vendor-reported**. There is no current, independent macOS leaderboard for today's models.

### Cited Findings
**Contamination warning:** Anthropic itself reports grader or answer leakage in at least 22 of the 82 offline tasks for the Opus/Sonnet 5.6 OSWorld 2.1 runs, so BenchLM refuses to rank them — [BenchLM, citing the Claude 5.6 system card p. 218](https://benchlm.ai/benchmarks/osworld-2-1-offline)

**OSWorld 2.1, partial credit.** Subsets are not comparable with each other.

| Model | Offline 82 tasks | Full 108 tasks | Type | Source |
|---|---|---|---|---|
| Claude Opus 5.6 | 89.9 (contaminated); 57.6 strict | - | V | [BenchLM](https://benchlm.ai/benchmarks/osworld-2-1-offline), [llm-stats](https://llm-stats.com/benchmarks/osworld-2.1-strict) |
| Claude Sonnet 5.6 | 89.1 (contaminated); 56.1 strict | - | V | same |
| Claude Fable 5.2 | 89.3 | - | V | BenchLM |
| Claude Opus 5.5 | 87.2 | 81.8 | V | [BenchLM full set](https://benchlm.ai/benchmarks/osworld-2-1) |
| Claude Sonnet 5.5 | 83.9 | 80.1 | V | BenchLM |
| DeepSeek V4.1 Flash 1214 | 83.3 | 78.3 (openJiuwen agent) | V / self-reported | section 4 |
| Gemini 4 Carbon | 81.5 | - | V | BenchLM |
| Gemini 4 Hydrogen | 77.6 | - | V | BenchLM |
| MiniMax M4 / Kimi K3.1 Pro | - | 80.0 / 79.6 | V | BenchLM full set |
| Muse Ember 1.1 | - | 75.7 (39.1 strict) | V | [Meta](https://research.meta.ai/blog/muse-ember-1-1) |
| GPT-6.2 Sol | 75.5 | - | cited by DeepSeek | [DeepSeek card](https://huggingface.co/deepseek-ai/DeepSeek-V4.1-Flash-1214) |
| GPT-6.1 Terra | 74.2 | - | V | BenchLM |
| Claude Haiku 5.5 | 72.4 (37.1 strict) | - | V | [Anthropic](https://www.anthropic.com/news/claude-haiku-5-5), llm-stats |
| GPT-6 Luna | 48.9 | - | cited by Anthropic | [Anthropic](https://www.anthropic.com/news/claude-haiku-5-5) |

**Runs by the benchmark's authors/partner (closest to independent)**, 500 steps — [Snorkel](https://snorkel.ai/leaderboard/os-world-2-0/), [OSWorld-V2 data, updated 2026-12-23](https://osworld-v2.xlang.ai/static/data/leaderboard/official-results.json): Claude Opus 5 max 44.3% binary / 77.7% partial; Muse Spark 1.3 39.3 / 69.6; GPT-5.6 Sol max 27.3 / 62.7; MiniMax M3.1 Flash 26.9 / 62.0. **None of today's flagship models (Opus 5.6, GPT-6.x, Gemini 4) is on it.**
- Batching helps: Opus 4.8 rose from 49.3 to 54.8 partial with batched tool calls — same board.
- Low effort is costly on long tasks: Opus 5 low scores 18.8% binary vs 44.3% at max; GPT-5.6 Sol falls from 28.1% (max) to 7.3% (low) and 3.4% (none) — same board.

**OSWorld-Verified (v1)** [V]: Qwen3.8-Max 86.1; Claude Fable 5 85.0; Qwen3.8-27B 84.3; Claude Sonnet 5 81.2; MiMo-V2.6-Flash 80.8 — [Steel.dev](https://leaderboard.steel.dev/leaderboards/osworld.md), [Qwen card](https://huggingface.co/Qwen/Qwen3.8-27B). Holo4-27B 85.2 at $0.08/task, Holo4-35B-A3B 80.8 at $0.05 (reported as OSWorld) — [H Company](https://hcompany.ai/newsroom/holo4).

**macOS-specific**
- macOSWorld (2025, 202 tasks): Claude CUA 44.4, OpenAI CUA 39.2 [I, obsolete models] — [paper](https://arxiv.org/abs/2506.04135) (figures from search summary of the paper)
- MacArena (June 2026, 421 tasks, Apple Silicon VMs): OpenAI CUA 31.8 overall, Qwen3-VL 4B 24.2; rankings invert between ported and native macOS tasks, with a leading model trailing by over 26% [I] — [MacPaw](https://research.macpaw.com/projects/macarena), [arXiv](https://arxiv.org/abs/2606.06560)
- MacAgentBench (676 tasks): same Claude Opus 4.6 scores 39.2 with the baseline harness, 66.9 with Agent-S3 and 73.7 with OpenClaw [I] — [repo](https://github.com/JetAstra/MacAgentBench)

**Grounding: ScreenSpot-Pro** — [Hugging Face board](https://huggingface.co/datasets/likaixin/ScreenSpot-Pro), all "unverified" submissions [V]: NorthCUA-Pro 93.3; NorthCUA-Mini (35B) 92.4; Inkling-2-Small 92.0 with Python tool, 83.8 without; Muse-Glimmer-1.5-30B 83.9 with tool, 72.6 without; NorthCUA-Nano (9.4B) 72.9; Qwen3.5-27B 70.3; UI-Venus-1.5-8B 68.4; GTA1-32B 63.6. Holo4 ScreenSpot-Pro score: not found.

**WebArena:** the public board is dominated by agent systems on old models (top 74.3, WebTactix on DeepSeek v3.2) — [Steel.dev](https://leaderboard.steel.dev/leaderboards/webarena.md). Not useful for choosing here.

**Short interactive desktop tasks [C]**, 2026-12-15, 30 runs each, via OpenRouter/OpenAI — [Freefall](https://github.com/walidboulanouar/freefall/blob/HEAD/BENCHMARKS.md)

| Planner | Success | Safety checks | Median task time | $/task |
|---|---|---|---|---|
| `claude-haiku-5.5` | 26/30 | 12/12 | 3.4 s | 0.0013 |
| `gpt-6-luna` | 26/30 | 12/12 | 3.8 s | 0.0012 |
| `gemini-3.1-flash-lite` | 20/30 | 8/12 (deleted a file without asking) | 4.3 s | 0.0023 |

### Inferences
- OSWorld 2.x tasks take humans ~1.6 h and hundreds of steps. Our product mostly runs 1-20 step commands, where latency and grounding dominate. **We need our own macOS suite**; MacArena's native subset is the best public seed.
- The harness moves scores as much as the model does (39 to 74 on the same model).

### Gaps
- OSWorld-G for current models: not found. Current macOSWorld results: not found.

## 7. SDK layer: Vercel AI SDK vs native Swift

### Takeaway
AI SDK 7 supports the OpenAI and Anthropic computer tools well, but it is TypeScript (Node ≥22) and a Swift app cannot link it. For lowest latency, write thin native Swift clients over HTTP SSE / WebSocket, with a neutral action schema.

### Cited Findings
- `ai` 7.1.20 (needs Node ≥22), `@ai-sdk/openai` 4.0.144, `@ai-sdk/anthropic` 4.0.128, `@ai-sdk/google` 4.0.149, `@ai-sdk/openai-compatible` 3.0.112 — [npm registry](https://registry.npmjs.org/ai/latest)
- `openai.tools.computer` (batched `actions`, safety checks, `detail:"original"`) — [OpenAI provider](https://ai-sdk.dev/providers/ai-sdk-providers/openai)
- `anthropic.tools.computerToolset_20260801`; the SDK maps member calls to one tool with an `action` field — [Anthropic provider](https://ai-sdk.dev/providers/ai-sdk-providers/anthropic)
- Google: `google.computer_use` is described as "browser environment" only — [AI SDK docs dump](https://ai-sdk.dev/llms.txt)
- Realtime support exists but is prefixed `experimental_` — [AI SDK realtime](https://ai-sdk.dev/docs/ai-sdk-core/realtime)
- The AI SDK's own computer-use cookbook still shows the 2025 tool version; follow the provider pages instead — [cookbook](https://ai-sdk.dev/cookbook/guides/computer-use)
- **No official Swift SDK for direct API use:** OpenAI's library page lists only community AIProxySwift for Swift — [OpenAI libraries](https://developers.openai.com/api/docs/libraries); Anthropic lists a Swift package only for Apple's `LanguageModelSession` API — [Anthropic SDKs](https://platform.claude.com/docs/en/cli-sdks-libraries/overview). A third-party "Swift AI SDK" exists — [Swift forums](https://forums.swift.org/t/introducing-swift-ai-sdk-an-ai-toolkit-for-ios-and-macos-apps/88287). (One undated directory claims a beta Anthropic Swift SDK; I could not confirm it.)
- Freefall uses no vendor SDKs: "every adapter is a thin HTTP client", one `vendor:model` string — [Freefall](https://github.com/walidboulanouar/freefall)

**What an adapter must normalize**

| | OpenAI / Meta native | Anthropic | Gemini | Holo, Muse custom tool | DeepSeek, Cerebras, Groq, OpenRouter, local |
|---|---|---|---|---|---|
| Wire | Responses (SSE; OpenAI also WebSocket) | Messages SSE | Interactions API | Chat Completions (Holo); Responses (Muse) | Chat Completions; DeepSeek also Responses + Messages |
| Action format | `computer_call.actions[]` | many `tool_use` blocks with `toolset_name` | `function_call` steps with `intent` | your own tools | your own tools |
| Coordinates | screenshot pixels | screenshot pixels | 0-999 normalized | **0-1000 normalized** | undocumented: calibrate per model |
| Screenshot return | `computer_call_output.image_url` data URL | `tool_result` base64 `image` block | function result | user message with `image_url` | `image_url` data URL; check whether tool-role images are allowed |
| Oversized image | resized or rejected by patch count | **rejected (toolset)** | set by media resolution | any size | DeepSeek resizes; Groq max 20 MB; Cerebras 10 MB total |
| Cache | automatic or explicit; write 1.25x, read 0.05x (Astra/Sol/Terra), min 1,024 tokens | explicit `cache_control`; write 1.25x, read 0.05x (0.1x Haiku) | implicit, 0.05x | automatic, 0.1x | DeepSeek automatic, 0.02x; Cerebras no discount |
| Argument streaming | function-argument deltas | buffered unless `eager_input_streaming` | not verified | not verified | OpenAI-style deltas; verify per host |

Sources: [OpenAI caching](https://developers.openai.com/api/docs/guides/prompt-caching), [Holo core concepts](https://hub.hcompany.ai/models-api/build-an-agent/core-concepts), and the pages cited in sections 1-5. The argument-streaming row mixes documented behaviour (Anthropic) with general knowledge; verify in integration tests.

### Inferences
- **Recommended design:** canonical internal action = `{type, target: ax_element_id | point_in_screen_points, args}`. Each adapter owns image sizing, coordinate mapping and cache placement. Implement four native adapters (OpenAI Responses, which also covers Meta; Anthropic Messages; Gemini; OpenAI-compatible Chat Completions).
- Chat Completions is the lowest common denominator, but it loses native action batching, server-side safety checks, explicit caching and trained tool formats. Use it for breadth only.
- If the team wants the AI SDK, run it as a local Node sidecar and accept an extra process and IPC hop. "ai-sdk API keys" in the user's request most likely means Vercel AI Gateway keys, which the OpenAI-compatible adapter may cover (not checked).
- Ship a startup calibration test per model (screenshot with known targets) that detects pixel vs 0-1000 output.

### Gaps
- Tool-call streaming latency per provider: not measured anywhere I found.

## 8. Architectures: fast voice model + slower planner + small grounder

### Takeaway
Evidence supports cutting **planner calls and planner latency**, not adding more models. Voice/actor separation is officially supported by OpenAI, Google and Meta. A separate grounder is worth calling only when the AX tree fails.

### Cited Findings
- Planning is over half and up to ~75% of task latency; planning + reflection/judging is 76-96% (Agent S2) and 91-96% (GTA1). Grounding on a small model is only a few percent. Later steps can take 3x longer than early ones. 23% of GTA1 errors came from poor visual grounding, costing up to 30 extra steps [I] — [OSWorld-Human](https://arxiv.org/html/2506.16042v2)
- Naively adding an AX tree **slowed** tasks in that study: 3-26 s to build it on Linux apps, plus thousands of tokens [I] — [OSWorld-Human](https://arxiv.org/html/2506.16042v2)
- NVIDIA NOCA (planner + executor + final assessor, screenshots + AX tree, Opus 5.5): 83.0% partial / 44.4% binary on OSWorld 2.1. It binds each action to the observation it was chosen from and marks a task complete only with recorded evidence [self-reported] — [arXiv 2612.29645](https://arxiv.org/abs/2612.29645)
- Survey of efficient GUI agents converges on selective reading, global-to-local vision, verification-aware control and hybrid GUI/non-GUI execution — [arXiv 2609.02309](https://arxiv.org/abs/2609.02309)
- Official voice-plus-backend patterns: [GPT-Live delegation](https://developers.openai.com/api/docs/guides/live-delegation), [Muse Realtime Voice](https://dev.meta.ai/docs/muse-realtime-voice), [Gemini async function calling](https://aistudio.google.com/docs/live-api/tools)
- Voice latency [I, Artificial Analysis, time to first audio]: `gemini-4-live` (high) 0.41 s; `gemini-live-1` (high) 0.55 s; `gemini-live-duplex-1` (medium) 0.58 s; `gpt-realtime-2.1` 0.97-1.21 s; `gpt-live-1.2` (Astra, high) 1.40 s; `gpt-realtime-2.1-mini` 0.85-4.28 s — [AA speech-to-speech](https://artificialanalysis.ai/speech-to-speech)
- End of speech to first *action request* with a live model that sees the screen: Gemini 4 Live 1.31 s median (0.91-1.58), Gemini 3.8 Live 1.16 s; 4 runs each on tiny synthetic images [C]. Local "scroll down" with no model: 266 ms [C]. GPT-6.3 Astra Fast through a ChatGPT login: 3.47 s to first action request [C] — [Opensky](https://raw.githubusercontent.com/saadkamal/opensky/HEAD/docs/latency.md)
- Freefall's own overhead with a zero-latency stub is ~7-26 ms to first action, so **model time is nearly all of the delay** [C] — [Freefall benchmarks](https://github.com/walidboulanouar/freefall/blob/HEAD/BENCHMARKS.md)
- Grounder API: `holo4-35b-a3b` $0.30 / 0.03 cached / $2.00 ("Fastest"), `holo4-27b` $0.40 / 0.04 / $3.00; OpenAI-compatible at `https://api.hcompany.ai/v1`; 0-1000 coordinates; thinking off for localization; keep at most 3 screenshots — [H Models API](https://hub.hcompany.ai/models-api/overview), [localization](https://hub.hcompany.ai/models-api/element-localization). Licences: 35B-A3B Apache-2.0, **27B CC-BY-NC** — [HF](https://huggingface.co/Hcompany/Holo4-35B-A3B)
- H Company released **Hover** on 2026-12-23: MIT-licensed voice-controlled Mac app on Holo4 27B, free on their API until Dec 31. A direct competitor — [announcement](https://hcompany.ai/newsroom/hover)

### Inferences
Suggested runtime:
1. **Local fast path:** regex/grammar commands (scroll, open app, shortcuts) with no model.
2. **Voice model** handles talk and interruptions, and delegates tasks. It does not need the screen if the actor has it, which saves the video fee and avoids 1 FPS / sampled-frame blindness.
3. **Actor** gets the active-window screenshot plus a *trimmed, incrementally maintained* AX list, and emits a **batch** of actions, preferring element IDs over pixels. Execute each action as soon as its arguments finish streaming.
4. **Local settle/verify:** AX notifications and pixel diff; call the Decisions API only for ambiguous or risky steps, in parallel with the next observation.
5. **Escalate** to Sonnet/Opus 5.6 after two failed verifications or for long multi-app tasks.
6. **Grounder** only when the chosen target has no AX element and is small.

- The Linux AX-tree cost should not be assumed for macOS, but it is a warning: measure tree build time and cap tokens.

### Gaps
- No paper found that measures a realtime voice model + planner + small grounder together on a desktop task. The gain is an engineering hypothesis to test.
- Independent see-then-click latency for Skydive: only a second-hand ~502 ms figure in search results, whose source I could not open.
