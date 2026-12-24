# Voice stack for a real-time macOS voice computer-use agent

Researched 2026-12-24. No model was run for these notes; every number is quoted from a source.

**Tags.** `[I]` independent (measured by someone who does not sell the model). `[V]` vendor or author. `[P]` port maintainer (e.g. FluidInference benchmarking its own CoreML conversion). `[A]` anecdotal (single-developer issue or PR). `[calc]` my arithmetic.
Artificial Analysis (AA) and Open ASR Leaderboard (OASR) tables were extracted from the raw page data on 2026-12-24 unless noted, not from a summary.

---

## 0. Decision: ranked recommendation

### Takeaway
Ship a cascaded pipeline (STT → planner → optional TTS) as the default, with hold-to-talk as the default trigger, and visual rather than spoken replies. Run two local STT passes: a streaming model for partials, then an offline model on key-up. Speech-to-speech is an opt-in mode, not the core.

### Recommendation table

| Slot | Default | Fallback | Fully offline | Cloud-best |
|---|---|---|---|---|
| Streaming STT (partials) | Parakeet Unified EN 0.6B, 320 ms tier, FluidAudio | Apple SpeechTranscriber (macOS 26+, no model bundled) | Parakeet Unified EN; other European languages: Nemotron-Labs Unified ASR 0.6B, 560 ms tier | ElevenLabs `scribe_v3_live` |
| Final transcript (on end of turn) | Parakeet Ultra offline pass + CTC vocabulary rescoring + ITN | Use the streaming transcript as is | Same as default. Bake-off challenger: Cohere Transcribe 2.0 Nano | Same Scribe session. Challengers: AssemblyAI 3.7 Realtime Agent, MAI-Transcribe-2-Streaming |
| VAD | Silero v6 (FluidAudio) | Apple SpeechDetector | Silero v6 | Provider-side, plus local Silero for barge-in |
| End of turn | Key release | Smart Turn v3.2 (CoreML) after a Silero pause | Same | Scribe `turn_prediction`, or Deepgram Flux eager end-of-turn |
| Trigger | Hold-to-talk hotkey; tap to latch hands-free | On-screen button | Same | Same |
| Wake word (opt-in, later phase) | livekit-wakeword, custom phrase | None | Same | Not applicable |
| TTS (off by default; visual replies first) | Phonon-31m-en (English) | AVSpeechSynthesizer | Phonon-31m-en; other languages PocketTTS or Kokoro ANE v3 | Best quality at low latency: Speechify Simba 3.5. Fewest keys: Eleven v4 Turbo (same key as Scribe) |
| Echo control | No AEC when TTS is off or headphones are in use; otherwise WebRTC AEC3 with a Core Audio process-tap reference | Half-duplex (mic gated while speaking) | Same. Challenger: LocalVQE | Same |
| Speech-to-speech (opt-in) | GPT-Live-1.2 (OpenAI key) or Gemini 4 Live (Google key) | GPT-Realtime-2.1 where WebSocket and still-image input are needed | None good enough | Same |

### Inferences
- FluidAudio (Apache-2.0) covers streaming STT, final STT, vocabulary, ITN, VAD, TTS and a neural AEC in one Swift package. Pin an exact version, because it releases roughly weekly.
- Users with only an Anthropic or DeepSeek key should get the local voice stack, so no second key is required.

---

## 1. Streaming STT, local

### Takeaway
Parakeet Unified EN is the best-documented low-latency local option for English. It holds accuracy down to about 320 ms, has a shipped CoreML 320 ms build, and supports vocabulary boosting. Several common picks (Whisper turbo, Parakeet v3 in chunks, Voxtral Mini Realtime, Nemotron 3.5 multilingual) are weaker on current independent data.

### Cited Findings

**Independent accuracy, offline mode** — OASR v1.21.0, updated 2026-12-23. "VCB" is VoiceCodeBench Entity Match: the share of names, numbers and identifiers recovered. It is the closest public proxy for app and file names. All `[I]` — [Open ASR Leaderboard](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard)

| Model | Avg WER % | VCB % | Licence |
|---|---|---|---|
| Cohere Transcribe 2.0 | 4.97 | 87.8 | not checked |
| Cohere Transcribe 2.0 Nano (450M) | 5.77 | 86.6 | [Apache-2.0](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano) |
| Qwen3-ASR 1.7B | 6.15 | 86.6 | not checked |
| Parakeet Ultra (Moondream) | 6.56 | 84.4 | [CC-BY-4.0](https://huggingface.co/moondream/parakeet-ultra) |
| Parakeet TDT 0.6B v2 (EN) | 6.93 | 85.7 | not checked |
| Parakeet TDT 0.6B v3 | 7.04 | 78.8 | not checked |
| Qwen3-ASR 0.6B | 7.07 | 80.8 | not checked |
| Nemotron Speech Streaming EN 0.6B | 7.47 | 75.6 | [NVIDIA Open Model License](https://huggingface.co/nvidia/nemotron-speech-streaming-en-0.6b) |
| Whisper large-v3 | 8.24 | 87.3 | not checked |
| Whisper large-v3-turbo | 8.75 | 85.8 | not checked |
| Voxtral Mini 4B Realtime 2602 | 9.72 | 83.7 | [Apache-2.0](https://huggingface.co/mistralai/Voxtral-Mini-4B-Realtime-2602) |
| Nemotron 3.5 ASR Streaming (multilingual) | 11.09 | 59.8 | [OpenMDW-1.1](https://huggingface.co/nvidia/nemotron-3.5-asr-streaming-0.6b) |

Parakeet Unified EN, Nemotron-Labs Unified, Moonshine, Kyutai STT and Apple SpeechTranscriber are **not** in the 91 English rows I extracted.

**Accuracy against streaming latency** `[V]` NVIDIA, average WER % on OASR datasets — [Parakeet Unified card](https://huggingface.co/nvidia/parakeet-unified-en-0.6b)

| Model | Offline | 1.12 s | 0.56 s | 0.32 s | 0.16 s | 0.08 s |
|---|---|---|---|---|---|---|
| Parakeet TDT v2 | 6.04 | 22.83 | 69.55 | – | – | – |
| Nemotron Speech Streaming EN | 6.92 | 6.92 | 7.09 | 7.64 | 7.84 | 8.70 |
| **Parakeet Unified EN** | 5.91 | 6.29 | 6.52 | **6.92** | 8.44 | 15.63 |

- Independent support for the same point: chunked Parakeet TDT v3 degraded about 2x (12.83% at 2.4 s) while cache-aware Nemotron EN held 7.28% at 0.56 s `[I]` (Microsoft-affiliated authors, CPU) — [arXiv 2604.14493](https://arxiv.org/pdf/2604.14493)
- Nemotron-Labs Unified ASR (25 European languages): English 5.41 / 5.68 / 6.27 / 7.87% at 1.12 / 0.56 / 0.32 / 0.16 s, against 7.26 / 7.58 / 7.97 / 8.90% for Nemotron 3.5 streaming `[V]`; licence OpenMDW-1.1 — [model card](https://huggingface.co/nvidia/nemotron-labs-unified-asr-0.6b)

**CoreML ports and speed on Apple Silicon** `[P]`
- Parakeet Unified streaming tiers on LibriSpeech test-clean: 320 ms = 2.37% WER, 10x real time; 640 ms = 2.40%, 27x; 1120 ms = 2.25%, 33x; 2080 ms = 2.47%, 54x. **The library default is 2080 ms, so 320 ms must be selected explicitly** — [CoreML card](https://huggingface.co/FluidInference/parakeet-unified-en-0.6b-coreml)
- Nemotron-Labs Unified bundles exist at 2.08 / 1.12 / 0.56 s. Encoder step about 11–12 ms on an M5 Pro ANE; int8 about 570 MB, fp16 about 1.1 GB; int8 lost accuracy on French — [CoreML card](https://huggingface.co/FluidInference/nemotron-labs-unified-asr-0.6b-coreml)
- Nemotron EN streaming: 2.71% at 560 ms (40.7x). The 80 and 160 ms tiers were removed for degraded WER — [FluidAudio benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md)
- Parakeet EOU 120M: 4.88% at 320 ms and 8.23% at 160 ms on an M2. English only, built-in end-of-utterance token — [FluidAudio benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md)
- Final-pass speed: Parakeet Ultra 2.13% test-clean at 151x and 3.81% test-other at 142x (M5 Pro). Parakeet v3 processed 2,620 test-clean files in 125 s, about 48 ms per utterance `[calc]` — [FluidAudio benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md)
- Cohere 2.0 Nano: encoder 70–95 ms per 35 s window plus about 2.5 ms per token on the ANE (M5 Pro) — [FluidAudio Cohere doc](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/Cohere.md)

**Older-chip hazard** `[P]`
- On M2 and M3 the Neural Engine compiler rejected the original Nemotron streaming encoders, and Core ML **silently ran them on the CPU**: 20 s to 6.5 min first load, 1–2 GB extra memory, about 200 ms per step. Fixed with a v2 encoder — [NemotronMultilingual.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/NemotronMultilingual.md)
- Argmax v1.2.0 likewise warns of possible Core ML CPU fallback for models over 1 GB on M1–M3 under macOS 27 — [Argmax releases](https://github.com/argmaxinc/argmax-oss-swift/releases)

**Custom vocabulary** (critical for app and file names)
- FluidAudio CTC rescoring on Earnings22: 99.3% precision, 85.2% recall `[P]` — [FluidAudio benchmarks](https://docs.fluidinference.com/reference/benchmarks). It works with the Unified engines as well as TDT, the CTC models are English-only, and v3-family models can instead bias decoding directly — [CustomVocabulary.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/CustomVocabulary.md)
- For the Nemotron decode-time bias, the maintainers warn to keep lists small and "do not feed speculative or screen-harvested term lists" — [NemotronMultilingual.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/NemotronMultilingual.md)
- Apple documents `contextualStrings` for **DictationTranscriber**, up to 100 phrases — [Apple docs](https://developer.apple.com/documentation/speech/analysiscontext/contextualstrings). A paired test on macOS 27.0.1 found **zero** effect on SpeechTranscriber (36/64 targets with it on or off), against 41/64 for contextual Dictation `[A]` — [ListenToMe #236](https://github.com/tomqwu/ListenToMe/issues/236)
- Open-source WhisperKit reserves custom vocabulary for the paid Argmax Pro SDK — [Argmax README](https://github.com/argmaxinc/WhisperKit)

**Apple SpeechTranscriber**
- FLEURS on an M2 Pro, macOS 26.6.2, 100 clips per language, English: Apple 6.7%, Parakeet v3 4.5%, Whisper turbo 3.9%. Speed 64x, 20x and 13x. The author sells a dictation app but published scripts and transcripts — [Yap on dev.to](https://dev.to/yapapp/parakeet-tdt-v3-vs-whisper-large-v3-turbo-vs-apple-speech-25-language-on-device-benchmark-on-apple-3d5n)
- Requires macOS 26 — [Apple docs](https://developer.apple.com/documentation/speech/speechtranscriber)

### Inferences
- Do not chunk Parakeet TDT v2, v3 or Ultra for partials. Use them only for the final pass.
- Whisper turbo's average WER is poor, but its entity match is close to Parakeet v2. Average WER alone is the wrong selection metric here; weight entity match.
- Vocabulary policy: bias only on installed app names, the frontmost app's menu titles, and user-added terms, capped at about 100. Resolve file names after transcription by fuzzy-matching against the real file index.
- Detect ANE fallback at first run: time one encoder step, and move to a smaller model if it exceeds budget.

### Gaps
- No independent streaming benchmark of Parakeet Unified EN or Nemotron-Labs Unified was found. This is the largest risk in the default pick, and the bake-off must settle it.
- Measured resident memory for these models on Mac: not found.
- Independent on-device partial latency in ms for Apple SpeechTranscriber: not found.
- Moonshine is [MIT for current models](https://github.com/moonshine-ai/moonshine); its current independent WER was not found. Kyutai STT 1B is [CC-BY-4.0](https://huggingface.co/kyutai/stt-1b-en_fr), with no current independent WER found.
- The CoreML repo tags Parakeet Unified as CC-BY-4.0, while NVIDIA's card says NVIDIA Open Model License. Treat the upstream licence as governing.

---

## 2. Streaming STT, cloud

### Takeaway
ElevenLabs Scribe v3 Live has the best all-round position: 2.66% WER, about 0.08 s finals, low price, and mid-session vocabulary updates. Deepgram Flux is very fast but clearly less accurate.

### Cited Findings
AA-WER Streaming, extracted 2026-12-24. The index is 50% AA-AgentTalk, 25% VoxPopuli, 25% Earnings22. Latency runs from Silero-detected end of speech. All `[I]` — [Artificial Analysis streaming STT](https://artificialanalysis.ai/speech-to-text/streaming)

| Model | Final WER % | Final s | First-partial WER % | First partial s | $/1k min |
|---|---|---|---|---|---|
| Qwen Audio 3.1 ASR Flash Message | 1.87 | 0.79 | 7.28 | 0.21 | 0.71 |
| Zoom Scribe V2.1 Pro Live | 2.20 | 0.66 | 4.91 | 0.55 | 6.67 |
| MAI-Transcribe-2-Streaming | 2.33 | 0.13 | 2.33 | 0.12 | 9.00 |
| Gemini Transcribe Live 1 | 2.43 | 0.33 | 3.28 | 0.22 | 6.40 |
| Grok Voice Transcribe 2.0 | 2.54 | 0.49 | 3.16 | 0.49 | 3.33 |
| **ElevenLabs Scribe v3 Live** | **2.66** | **0.08** | **2.67** | **0.07** | **3.67** |
| Cartesia Ink-2 (external endpoints) | 2.93 | 0.14 | 3.98 | 0.12 | 10.20 |
| AssemblyAI STT-3.7 Realtime Agent | 3.03 | 0.10 | 3.13 | 0.10 | 7.50 |
| ElevenLabs Scribe v2 Realtime | 3.29 | 0.03 | 3.29 | 0.03 | 6.50 |
| GPT Live Transcribe | 3.85 | 0.81 | 6.25 | 0.26 | 17.00 |
| Inworld Realtime STT 1 | 3.90 | 0.07 | 3.90 | 0.07 | 2.50 |
| Deepgram Nova-3 Realtime | 4.19 | 0.07 | 4.20 | 0.06 | 7.70 |
| Speechmatics Agent STT Linden 1 | 4.23 | 0.16 | 4.38 | 0.13 | 5.00 |
| Soniox v6 Real-Time | 4.35 | 0.08 | 5.43 | 0.06 | 2.00 |
| GPT Realtime Whisper | 4.68 | 0.58 | 7.15 | 0.18 | 17.00 |
| Nemotron 3.5 ASR 560 ms (open weights) | 5.78 | 0.25 | 5.78 | 0.22 | 0 |
| Deepgram Flux | 5.72 | 0.05 | 5.72 | 0.04 | 7.70 |
| Gladia Solaria 1 Realtime | 7.82 | 1.52 | 9.14 | 0.43 | 12.65 |

- Scores move: at the June 2026 launch, Flux was 7.36% and Scribe v2 Realtime 3.64% `[I]` — [AA launch article](https://artificialanalysis.ai/articles/new-streaming-speech-to-text-benchmark-aa-wer-streaming)
- ElevenLabs realtime API: `keyterms` can be replaced mid-session with `update_keyterms`; `commit_strategy` can be `manual`, `vad` or `turn_prediction`; there is an `eager_end_of_turn_threshold` — [ElevenLabs API reference](https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime)
- Groq Whisper turbo costs $0.04/h and bills a 10-second minimum; the page does not mention streaming — [Groq docs](https://console.groq.com/docs/speech-to-text)

### Inferences
- For hold-to-talk, use Scribe with `commit_strategy=manual` and commit on key-up.
- For an OpenAI-only key, local STT may respond faster than GPT Live Transcribe (0.81 s to final). Keep local as the default even then.
- Groq Whisper suits batch finals, not partials. At 10 s minimum billing, short commands cost more than the headline rate.

### Gaps
- AA latency was measured from AA's location, not from a user's Mac.
- Cartesia's price differs between sources: AA shows $10.20/1k min, while [Cartesia's page](https://cartesia.ai/pricing) gives $0.40/h on the Scale plan (about $6.67/1k min `[calc]`).

---

## 3. TTS, local

### Takeaway
Phonon-31m-en (Gradium, October 2026) is the new default. It is Apache-2.0, streams, runs in FluidAudio on the Neural Engine, and out-scores Kokoro in AA's blind arena.

### Cited Findings
**Quality**, AA provider-voice arena Elo, 2026-12-24 `[I]` — [AA leaderboard](https://artificialanalysis.ai/text-to-speech/leaderboard/provider-voice)

| Local-capable model | Elo (95% CI) |
|---|---|
| Phonon 31M (English) | 1105 (1093–1117) |
| Voxtral TTS | 1095 (1084–1106) |
| Kokoro 82M v1.0 | 1060 (1050–1070) |
| Chatterbox | 1021 (1010–1032) |
| Qwen3 TTS | 929 (916–942) |

Larger open models score higher (Fish Audio Drama 3 at 1281, Breeze TTS 2 at 1234), but neither is a small on-device model, and Breeze is listed as research/non-commercial in [speech-swift](https://github.com/soniqo/speech-swift).

**Latency and footprint**
- Phonon: 31M parameters, 64.5 MB q8 weights, English only. The 40M and multilingual siblings are **CC BY-NC**, so they are unusable here — [model card](https://huggingface.co/gradium/phonon-31m-en). First audio under 40 ms on an iPhone 16 Pro `[V]` — [Gradium Swift guide](https://github.com/gradium-ai/xn-ptts/blob/main/ios/PhononTTS/README.md)
- FluidAudio on an M5 Pro, 100 phrases `[P]`: PocketTTS first frame 26 ms p50 (27 ms p95), 761 MB peak RSS. Supertonic-3 81 ms, whole clip. Legacy Kokoro ANE 241 ms, whole clip — [TTS benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/Benchmarks.md)
- Kokoro ANE v3 produces a complete 3.35 s English clip in about 49 ms inference (79.8 ms with text processing) `[P]`. It is not streaming — [same source](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/Benchmarks.md)

**Licence and maintenance traps**
- espeak-ng is **GPLv3 or later** — [espeak-ng](https://github.com/espeak-ng/espeak-ng). Kokoro's reference recipe installs it — [Kokoro card](https://huggingface.co/hexgrad/Kokoro-82M). FluidAudio lists no GPL dependency for Kokoro or PocketTTS — [FluidAudio README](https://github.com/FluidInference/FluidAudio)
- Supertonic is **archived**, with no further fixes, and the weights are OpenRAIL-M — [Supertonic README](https://github.com/supertone-inc/supertonic)
- PocketTTS weights are CC-BY-4.0 behind a gated page with use restrictions — [Pocket TTS card](https://huggingface.co/kyutai/pocket-tts)
- Chatterbox Turbo is MIT — [card](https://huggingface.co/ResembleAI/chatterbox-turbo). Qwen3-TTS 0.6B is Apache-2.0 — [card](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice)

### Inferences
- Because the agent speaks short confirmations, first-audio time and correct reading of numbers, paths and URLs matter more than expressiveness.
- Pre-render common acknowledgements ("Done", "Which one?") so they play with no synthesis delay.

### Gaps
- Phonon first-audio time on a Mac, measured independently: not found.
- AVSpeechSynthesizer and Personal Voice: no arena score or measured latency found. They are a fallback only because they need no download.
- NeuTTS has no current AA row that I could match with confidence.

---

## 4. TTS, cloud

### Takeaway
Speechify Simba 3.5 has the best mix of quality, latency and price. Inworld TTS-2 Flash is slightly faster but ranks lower. ElevenLabs v4 Turbo is the best convenience pick when the user already supplies an ElevenLabs key.

### Cited Findings
Elo and list price from the [AA leaderboard](https://artificialanalysis.ai/text-to-speech/leaderboard/provider-voice) `[I]`. Median time to first audio (TTFA) from [AA text to speech](https://artificialanalysis.ai/text-to-speech) `[I]`, 2026-12-24; leading silence counts.

| Model | Elo | Median TTFA ms | $/1M chars |
|---|---|---|---|
| Eleven v4 Turbo | 1347 | 258 (Nov) — [AlphaSignal](https://alphasignal.ai/news/artificial-analysis-tracks-how-fast-voice-ai-actually-starts-speaking) | 40.00 |
| **Speechify Simba 3.5** | 1300 | **95** | **6.58** |
| Cartesia Sonic 3.6 | 1298 | 261 | 49.00 |
| Inworld Realtime TTS-2 | 1277 | 185 | 20.83 |
| Speechify Simba 3.2 | 1258 | 90 | 6.58 |
| Inworld Realtime TTS-2 Flash | 1216 | 80 | 10.42 |
| Gradium TTS (Oct 2026) | 1180 | 81 | 47.78 |
| Rime Coda v2 | 1123 | 146 | 50.00 |
| OpenAI TTS-1 | 1089 | 1545 | 15.00 |
| ElevenLabs Flash v2.5 | 1075 | not in extract | 50.00 |
| Deepgram Flux TTS | 1046 | 267 | 45.00 |

- Second source (Coval, 30 days to 2026-12-04, from AWS us-east-1), average TTFA: Inworld TTS-2 Flash 60 ms, Simba 3.2 83 ms, Inworld TTS-2 177 ms, Eleven v4 Turbo 241 ms, Deepgram Aura-2 274 ms, Sonic 3.6 288 ms, Eleven Flash v2.5 314 ms — [Coval](https://www.coval.ai/blog/best-text-to-speech-providers-in-2026-how-to-choose-(and-why-vendor-benchmarks-lie)/) `[I]`

### Inferences
- ElevenLabs Flash v2.5, a common default in older guides, is now beaten on both quality and speed by v4 Turbo.

### Gaps
- Coval reports a 2.4% round-trip WER for Simba 3.5, against 1.5–1.7% for most peers. Test it on file names and numbers before adopting.

---

## 5. Speech-to-speech

### Takeaway
Full-duplex models now handle tool-based tasks well, but no benchmark found measures them on GUI control. Session and video limits also make them a poor core for a computer-use agent. Offer them as an optional mode that calls our own planner as a tool.

### Cited Findings
AA speech-to-speech, raw page data, 2026-12-24 `[I]`. τ-Voice 2.0 is the share of customer-service scenarios resolved with tools — [AA speech to speech](https://artificialanalysis.ai/speech-to-speech)

| Model | τ-Voice 2.0 % | Big Bench Audio % | Time to first audio s |
|---|---|---|---|
| GPT-Live-1.2 (Astra, high) | 89.1 | 97.4 | 1.40 |
| Phonic 1.1 (High) | 87.1 | 99.5 | 0.80 |
| Gemini Live 1 (High) | 86.9 | 96.9 | 0.55 |
| Gemini Live Duplex 1 (Medium) | 84.7 | 98.3 | 0.58 |
| GPT-Live-1 (Astra, medium) | 80.4 | 90.1 | 1.34 |
| Gemini 4 Live (High) | 79.3 | 97.9 | 0.41 |
| Grok Voice 3.0 | 66.9 | 98.5 | 0.81 |
| GPT-Realtime-2.1 (High) | 35.8 | 95.8 | 1.21 |
| Local: PersonaPlex / Nemotron Voicechat / Moshi | not scored | 19.1 / 27.0 / 4.4 | – |

*Data warning:* an automated summary of this page returned the legacy τ-Voice 1.0 values (e.g. 74.5 for GPT-Live-1, 75.0 for Gemini 4 Live) under the 2.0 label. The table above uses the raw `tauVoiceV2Average` field.

**Prices and limits**
- GPT-Live-1.2: $0.05/min active audio, $0.07/min with video, $0.02/min standby. GPT-Realtime-2.1: $32 in and $64 out per 1M audio tokens, $5 per 1M image input — [OpenAI pricing](https://developers.openai.com/api/docs/pricing)
- GPT-Live-1.2 takes audio, text and video, supports function calling, runs over WebRTC, and bills backend model use separately. No image input is listed — [OpenAI model page](https://developers.openai.com/api/docs/models/gpt-live-1.2)
- Gemini 4 Live and Gemini Live 1: $0.005/min audio in, $0.018/min audio out. Duplex 1: $0.09/min — [Google pricing](https://aistudio.google.com/docs/pricing)
- Gemini Live: video at most **1 frame per second**; standard limits 15 minutes audio-only and **2 minutes with video**; function calling supported on all three models — [Google Live capabilities](https://aistudio.google.com/docs/live-api/capabilities)

**What Skydive does**
- Voice goes "straight into the model as a stream of audio tokens". Replies are on-screen text, drawings and annotations, described as faster than turn-by-turn voice. Escape twice stops it, and user input always takes priority — [OpenAI, Meet Skydive](https://openai.com/index/meet-skydive/)

### Inferences
- **Skydive's documented replies are visual, not spoken.** Matching it needs no TTS by default, which also removes most of the echo problem.
- 1 fps video is too slow for closed-loop GUI control. Keep screen capture and actions in our own loop, and pass the S2S model only a `run_task` tool.
- GPT-Live scores depend on the backend model ("Astra, high"), so real cost exceeds the per-minute rate.

### Gaps
- No GUI or computer-use benchmark for S2S models was found.
- Whether Skydive ever speaks aloud is not stated on the page.

---

## 6. VAD, turn detection, trigger and wake word

### Takeaway
Key release beats every turn detector tested, so make hold-to-talk the default. For hands-free, use Silero plus Smart Turn. Avoid TEN VAD, LiveKit's turn-detector weights, openWakeWord's pretrained models and Porcupine on licence grounds.

### Cited Findings
**VAD**
- Silero v6 in FluidAudio: 96.0% accuracy on VOiCES (25 files) and 85.2% F1 on MUSAN, over 1,200x real time `[P]` — [FluidAudio benchmarks](https://docs.fluidinference.com/reference/benchmarks). Licence MIT — [Silero](https://github.com/snakers4/silero-vad)
- **FluidAudio's VAD uses 256 ms hops** — [FluidAudio README](https://github.com/FluidInference/FluidAudio)
- **TEN VAD is not plain Apache-2.0.** It bars deployment that competes with Agora and limits use to your own application and end users — [TEN VAD licence](https://github.com/TEN-framework/ten-vad/blob/main/LICENSE)

**Turn detection**, eot-bench v1.1 English. Latency is dead air after the user finishes, not compute time. LiveKit wrote the benchmark and tops it, so treat its own rows as `[V]` and the others as `[I]` — [livekit/eot-bench](https://github.com/livekit/eot-bench)

| Detector | False cutoffs at 300 ms | Latency at 5% cutoffs | Latency at 10% |
|---|---|---|---|
| LiveKit Turn Detector v1.1 | 13.4% | 810 ms | 414 ms |
| Deepgram Flux | 22.3% | 1409 ms | 826 ms |
| Cartesia Ink 2 | – | 1027 ms | 968 ms |
| AssemblyAI | – | 1381 ms | 906 ms |
| Smart Turn v3.2 | 46.8% | 1384 ms | 956 ms |
| Silence-only baseline | 79.3% | 1600 ms | 1130 ms |

- Smart Turn v3.2 scored 94% on 200 clips — [Speko](https://speko.com/benchmarks/turntaking) — but those clips come from Smart Turn's own test distribution, per [Speko's write-up](https://benchmarks.speko.ai/blog/turn-taking-for-voice-agents/) (seen in search results, not opened). A separate paper finds end-of-turn gains only partly transfer to independent calls — [arXiv 2612.17185](https://arxiv.org/abs/2612.17185)
- Smart Turn: BSD-2-Clause, 23 languages, about 8M parameters — [Smart Turn](https://github.com/pipecat-ai/smart-turn). A Swift CoreML port of about 17 MB exists — [speech-swift doc](https://github.com/soniqo/speech-swift/blob/main/docs/models/smart-turn-v3.md)
- LiveKit's open turn-detector weights **may not be used outside LiveKit Agents** — [licence](https://huggingface.co/livekit/turn-detector/raw/main/LICENSE)

**Wake word**
- livekit-wakeword v2 (Apache-2.0) has a Swift client for iOS and macOS and a model of about 7 MB. At 0.5 false alarms per hour it caught 89%, against 46% for openWakeWord `[V]`. LiveKit notes its benchmark voices may favour its own models. Training needs LiveKit Cloud credentials — [livekit-wakeword](https://github.com/livekit/livekit-wakeword)
- openWakeWord code is Apache-2.0, but its pretrained models are **CC BY-NC-SA 4.0** — [openWakeWord](https://github.com/dscripka/openWakeWord)
- microWakeWord targets microcontrollers and calls itself an early release — [microWakeWord](https://github.com/OHF-Voice/micro-wake-word)
- Porcupine needs an AccessKey — [Porcupine](https://github.com/Picovoice/porcupine). Picovoice says there are "no dedicated free or paid plans for personal or non-commercial use" — [Picovoice FAQ](https://picovoice.ai/docs/faq/general/)

### Inferences
- On key-up the end of turn is certain, which saves roughly 400–1400 ms against the detectors above.
- FluidAudio's 256 ms VAD hop is too coarse for barge-in. Run Silero at its native short window (or use Smart Turn's trigger path in speech-swift) for that job.
- For commands, use the parsed instruction as an extra turn signal: a complete verb plus a resolved target ends the turn early, while a trailing "and" or "to" holds it open.

### Gaps
- Porcupine's current price: only conflicting third-party figures.
- No turn-detection benchmark on short computer commands was found.

---

## 7. Echo cancellation and audio routing on macOS

### Takeaway
Do not make Apple voice processing (VPIO) the default. Developer reports agree that it lowers other apps' audio even at the minimum setting and is fragile with mismatched devices. Use AEC3 with a system-audio tap, only when the agent actually speaks through speakers.

### Cited Findings
**VPIO problems** (all `[A]`; treat as strong hints, not proof)
- Other audio still dropped about 8 dB at the minimum ducking level. The project dropped VPIO for WebRTC processing — [speecher #236](https://github.com/firemonster612/speecher/issues/236)
- Another project rejected VPIO because it made other apps' microphones 25–30 dB quieter — [parley #758](https://github.com/pathorsAI/parley/pull/758)
- Error -10875 occurs when input and output are different devices, such as an AirPods mic with built-in speakers — [speecher #236](https://github.com/firemonster612/speecher/issues/236)
- On macOS 26.7.3, enabling VPIO reset the input format to 0 Hz / 0 channels. Touching `engine.mainMixerNode` first avoided it and gave 48 kHz / 9 channels — [hermes #396](https://github.com/vburojevic/hermes/issues/396)
- A multichannel VPIO input converted straight to mono gave silence. Fix: take channel 0, disable AGC, and restart after `AVAudioEngineConfigurationChange` — [astronomical #3302](https://github.com/aosama/astronomical/issues/3302)
- The ducking setting exists from macOS 14 — [Apple docs](https://developer.apple.com/documentation/avfaudio/avaudioinputnode/voiceprocessingotheraudioduckingconfiguration)

**AEC3**
- With a system-audio reference on a MacBook Pro: echo −19.3 dB, near-end speech −0.3 dB, double-talk transcript complete, about 0.6% of one core, about 8 ms added delay plus framing `[A]`. Uses `sonora`, a Rust port under BSD-3-Clause that its adopter calls "young" and "AI-assisted" — [parley #758](https://github.com/pathorsAI/parley/pull/758)
- During double talk AEC3 makes the user 4–10 dB quieter, and an 800 ms delay without alignment defeats it `[A]` — [hailing-station #269](https://github.com/mickdarling/hailing-station/issues/269)

**LocalVQE** (Apache-2.0)
- Joint echo, noise and reverb removal, 16 ms latency, 14x real time on an M5 Pro CPU. Word recall for near-end speech rose from 44.1% to 77.6% on a synthetic subset. Marked **beta** and not proven in production `[P]` — [LocalVQE doc](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Enhancement/LocalVQE.md)

**Bluetooth**
- Opening an AirPods mic drops playback from A2DP to HFP: 16 kHz mono or 24 kHz "low stereo" `[A]` — [vorssaint #4749](https://github.com/vorssaint/vorssaint-utils/issues/4749). Mid-stream it can kill the capture — [hex #3416](https://github.com/anomalyco/hex/issues/3416)

### Inferences
- **Mic choice:** when output is Bluetooth, capture from the built-in mic by default and explain why in settings.
- **Echo ladder:** (1) TTS off or headphones: no AEC. (2) Speakers, half-duplex: gate the mic during speech plus a 500–800 ms tail, with key press or Escape as barge-in. (3) Speakers, full duplex: AEC3 with a process-tap reference plus a text check that drops transcripts matching recent TTS.
- **Security:** a video playing on the Mac can speak commands. A system-audio reference reduces this, and hold-to-talk reduces it further. Never accept hands-free confirmation for a destructive action while other audio is playing.

### Gaps
- No controlled AEC3 vs VPIO vs LocalVQE comparison on current macOS was found.
- A maintained Swift-native AEC3 package was not confirmed. Plan for a small C or Rust bridge.

---

## 8. Latency budget and safe early action

### Takeaway
A local hold-to-talk path can reach the planner within about 100–150 ms of key release (estimate). Acting on partials can hide more, but only for reversible steps, and only once the words have stopped changing.

### Cited Findings
- Deepgram's pattern: start on `EagerEndOfTurn`, cancel on `TurnResumed`, commit only on `EndOfTurn`. It adds about 50–70% more LLM calls `[V]` — [Deepgram eager EOT](https://developers.deepgram.com/docs/flux/voice-agent-eager-eot)
- Speculative tool calls from partial ASR cut median time to first audio from 5.79 s to 4.60 s on a working Android assistant `[V, authors]` — [arXiv 2610.07641](https://arxiv.org/abs/2610.07641)
- Self-corrections make early execution dangerous. Launching only after **three consecutive identical argument sets**, with active cancellation, cut stale executions from 50.0% to 3.15% `[V, authors]` — [arXiv 2610.14659](https://arxiv.org/abs/2610.14659)
- Asynchronous I/O plus speculative tool calls gave 1.3–1.7x speed-ups on cloud models `[V, authors]` — [arXiv 2605.13360](https://arxiv.org/abs/2605.13360)

### Inferences

**Budget from end of speech** (engineering targets and estimates, not measurements; assumes an M-series Pro chip)

| Stage | Hold-to-talk, local | Hands-free, local | Cloud STT |
|---|---|---|---|
| End-of-turn decision | 0 ms (key-up) | 400–1000 ms | 0 ms with manual commit |
| Final transcript | 50–100 ms | 50–100 ms | 80 ms + network round trip |
| Vocabulary + ITN + name lookup | 10–30 ms | 10–30 ms | 10–30 ms |
| **Planner receives text** | **about 60–130 ms** | about 460–1130 ms | about 150–250 ms |
| Planner first action token | model-dependent | same | same |
| Dispatch action | 10–50 ms | same | same |
| First audio, if TTS is on | +30–80 ms local | same | +80–260 ms |

**Policy for acting on partials**

| Class | Examples | When it may start |
|---|---|---|
| 0 Prepare | Screenshot, accessibility tree, warm the prompt cache, name lookup | Key-down or speech start |
| 1 Reversible, visible | Focus an app, scroll, highlight a target | Target stable for 3 consecutive partials, and unique |
| 2 State-changing | Typing, clicking buttons, opening a URL | Final transcript only |
| 3 Destructive or outward | Send, delete, buy, submit | Final transcript plus explicit confirmation |

- Give every speculative step an ID and a cancel path. Correction words ("no", "wait", "actually", "I mean") cancel all speculative work at once.
- "Stop" should run on a separate local keyword path that never waits for the planner. Escape does the same.

### Gaps
- No published end-of-speech to first-action figure for Skydive was found. OpenAI gives only relative figures (17x and 26x faster than its earlier computer use).

---

## 9. Swift packages and maintenance

### Takeaway
FluidAudio as the core, speech-swift for Smart Turn, and Argmax OSS only if Whisper is wanted.

### Cited Findings

| Package | Use | Licence | State |
|---|---|---|---|
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | STT, vocabulary, ITN, VAD, TTS, LocalVQE | Apache-2.0 | [v0.18.8 on 20 Dec](https://github.com/FluidInference/FluidAudio/releases); eight releases since 1 Nov |
| [speech-swift](https://github.com/soniqo/speech-swift) | Smart Turn, LocalVQE v1.4-AEC, wake-word KWS, many models | Apache-2.0 (some models non-commercial) | Active; blog post Sep 2026 |
| [argmax-oss-swift](https://github.com/argmaxinc/argmax-oss-swift/releases) (was WhisperKit) | Whisper, Qwen3-TTS | MIT | v1.2.0 on 18 Dec |
| [mlx-audio-swift](https://github.com/Blaizzy/mlx-audio-swift) | MLX STT and TTS | MIT | macOS 14+; release cadence not checked |
| [livekit-wakeword](https://github.com/livekit/livekit-wakeword) | Wake word | Apache-2.0 | v2, Swift client |
| Apple Speech | SpeechTranscriber, SpeechDetector | System | macOS 26+ |

- NVIDIA Open Model License permits commercial use and redistribution, but requires shipping the agreement and a "Notice" file. Rights end if you bypass a guardrail without a suitable replacement — [NVIDIA licence](https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/)

### Inferences
- Download models on first run rather than bundling them, show each licence, and pin model revisions by hash.
- Put every engine behind a protocol (`StreamingTranscriber`, `FinalTranscriber`, `TurnDetector`, `Synthesizer`, `EchoCanceller`), because this field changes monthly.

### Gaps
- FluidAudio releases often and is below 1.0, so API changes are likely.

---

## 10. Bake-off protocol (run before locking the defaults)

### Takeaway
Leaderboards do not test short Mac commands with app and file names, so build a small command set and choose on that. Public sets are only a sanity check.

### Inferences

**Machines.** At least one base M1 or M2 with 8–16 GB, and one current Pro chip. Test macOS 26 and 27. Linux sandboxes (Daytona, E2B) can test cloud APIs, scoring and noise mixing, but **not** CoreML, ANE, VPIO or Bluetooth. Those need real Macs or macOS CI.

**Datasets**

| Set | Size | Purpose |
|---|---|---|
| OpenDive-Commands (record ourselves) | 400 utterances, 10+ speakers, at least 4 accents | Primary. 40% contain app, file, contact or menu names; 15% contain self-corrections; 10% are stop or cancel |
| [VoiceCodeBench](https://huggingface.co/datasets/besimple-ai/voice-code-bench) | Under 1K | Entities. Its licence is "other"; check before use |
| [eot-bench-data](https://huggingface.co/datasets/livekit/eot-bench-data) (CC-BY-4.0) | English split | Turn detection |
| LibriSpeech test-clean / test-other | 300 clips | Check that our harness reproduces published port numbers |
| Non-speech | 8 h of TV, music, typing, meetings | False triggers |

**Conditions.** Clean; café and keyboard noise at 20, 10 and 5 dB SNR; music from the Mac's own speakers at 50% and 80% volume; built-in mic at 0.5 m and 2 m; AirPods mic; and agent TTS playing while the user talks.

**Method**
1. Replay the same 16 kHz files in real time (20 ms frames) into every engine, and log each event with a monotonic clock.
2. Run each condition 5 times after 2 discarded warm-ups, and report p50 and p95. Record cold load separately.
3. Run once with a local LLM or VLM generating at the same time. Contention is the real offline case.
4. Test vocabulary at 0, 25 and 100 terms, including distractors.
5. Compare engines with a paired bootstrap over utterances (95% interval). Treat overlapping results as ties, and break ties by licence, then memory.
6. For TTS: 50 agent-style lines with paths, numbers and URLs, blind A/B with at least 10 listeners, plus round-trip WER.

**Metrics and pass thresholds** (proposed targets, to be adjusted after the first run)

| Metric | Pass | Reject |
|---|---|---|
| Command success (correct intent and target after name lookup), clean | ≥ 97% | < 94% |
| Command success, 10 dB SNR | ≥ 92% | < 85% |
| Entity match with vocabulary on | ≥ 95% | < 88% |
| Wrong vocabulary insertions | ≤ 0.5% of utterances | > 2% |
| First partial after speech onset, p95 | ≤ 600 ms | > 900 ms |
| Key-up to final text, p50 / p95 | ≤ 100 / 200 ms | > 300 ms p95 |
| Early action later contradicted by the final transcript | ≤ 1% | > 3% |
| Hands-free false cutoffs | ≤ 5% at ≤ 1000 ms dead air | > 10% |
| "Stop" to actions halted, p95 | ≤ 300 ms | > 500 ms |
| TTS first audio, p95 local / cloud | ≤ 100 / 350 ms | > 200 / 600 ms |
| Self-triggering from own TTS on speakers | 0 in 200 replies | > 1 |
| Change in other apps' playback level | ≤ 1 dB | > 3 dB |
| Wake word | ≤ 0.5 false per hour, ≥ 90% recall | > 1 per hour |
| Voice stack resident memory | ≤ 1.5 GB | > 2.5 GB |
| Encoder running on ANE, not CPU fallback | Yes on every test chip | Any silent fallback |

**Engines to include**
- *Streaming:* Parakeet Unified 320 and 640 ms, Nemotron EN 560 ms, Nemotron-Labs Unified 560 ms, Parakeet EOU 320 ms, Apple SpeechTranscriber and DictationTranscriber, Scribe v3 Live, AssemblyAI 3.7, MAI-Transcribe-2, Flux.
- *Final pass:* Parakeet Ultra, Parakeet v2, Cohere 2.0 Nano, Whisper turbo.
- *TTS:* Phonon-31m, Kokoro ANE v3, PocketTTS, AVSpeechSynthesizer, Simba 3.5, Eleven v4 Turbo, Inworld TTS-2 Flash.
- *Echo:* none, half-duplex gate, AEC3 with tap, LocalVQE 16 ms, VPIO at minimum ducking.

**Decision rules**
- If Parakeet Unified at 320 ms misses the entity or noise thresholds, move to 640 ms before changing model.
- If Cohere Nano beats Ultra on entity match by more than 2 points **with Ultra's vocabulary on**, switch the final pass.
- If the final pass improves command success by less than 1 point, remove it and save the memory.

### Gaps
- Thresholds are engineering judgement, not taken from a published standard.
