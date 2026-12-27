# Speech engines for Open Dive: speech-to-text and text-to-speech

Researched 27 December 2026. Builds on `research/notes/06-voice-stack.md` (24 December) and `docs/adr/0005-voice.md`.

**Tags.** `[I]` independent: measured by someone who does not sell the model. `[V]` vendor or model author. `[P]` maintainer of the Swift/Core ML port measuring the own port. `[O]` our own measurement in this repository. `[A]` anecdotal: one developer. `[calc]` arithmetic on quoted numbers.
**Short names.** OASR = Hugging Face Open ASR Leaderboard, read from the raw data behind the page on 27 December. AA = Artificial Analysis, also raw page data, 27 December. "Entity match" is OASR's VoiceCodeBench column: share of names, numbers, identifiers and commands recovered, higher is better.
**What was run.** No engine was run. A planned small live test of the gateway stopped at the first call: Vercel answered HTTP 402, "Team budget exceeded. Current spend: $3.00, limit: $3.00". The app's own cloud voice through that key should fail the same way until the limit is raised.

## What should Open Dive use? (decision)

### Takeaway
Fix how the app configures Apple's engine first: it is set to two modes that Apple itself documents as less accurate, and it gets no vocabulary. Then make a local offline model decide the final text at key-up (first choice Cohere Transcribe 2.0 Nano), and keep partial results only for display and early, reversible steps.

### Cited Findings
| Slot | Default | Fallback | Cloud option |
|---|---|---|---|
| Final text at key-up | Cohere Transcribe 2.0 Nano, int8, through FluidAudio | Apple `DictationTranscriber` with vocabulary, or `SpeechTranscriber` without `.fastResults`, whichever wins on the user's voice | AssemblyAI `stt-3.7-realtime-agent` through the Vercel gateway, with key terms |
| Partial text while speaking | Apple's engine as today (no second download) | Parakeet Unified EN, 640 ms | The same cloud session |
| Speaking | Phonon 31M English through FluidAudio | `AVSpeechSynthesizer` with an explicitly chosen Enhanced or Premium voice | `elevenlabs/eleven-v4-turbo` through the gateway, streamed |

Facts the table rests on (sources repeated in the sections below):
- **Apple's options in use are the less accurate ones.** Apple on `.fastResults`: "faster but also less accurate results" — [Apple](https://developer.apple.com/documentation/speech/speechtranscriber/reportingoption/fastresults). Apple on `.frequentFinalization`: "more frequent but also less accurate finalized results" — [Apple](https://developer.apple.com/documentation/speech/dictationtranscriber/reportingoption). `Sources/OpenDiveMac/Voice/AppleTranscriber.swift` sets the first for `SpeechTranscriber` and the second for `DictationTranscriber`, and nothing in `Sources` sets `contextualStrings` — [repository](https://github.com/ishaangupta-YB/open-dive/blob/main/Sources/OpenDiveMac/Voice/AppleTranscriber.swift)
- Cohere 2.0 Nano makes 2.85% word errors on Indian English, against 3.87% for Parakeet Ultra and 3.89% for Parakeet v2 `[I]` — [OASR](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard)
- **The present voice is the system default one.** `MacVoice.swift` creates `AVSpeechUtterance(string:)` and never sets a voice. The cloud voice is `eleven-flash-v2.5`, fetched as a whole MP3 — [repository](https://github.com/ishaangupta-YB/open-dive/tree/main/Sources)

### Inferences
**Corrections to note 06 and ADR-0005**

| Earlier statement | Correction |
|---|---|
| Final pass: Parakeet Ultra | Cohere 2.0 Nano is ahead on average error (5.77 vs 6.56), entity match (86.6 vs 84.4) and Indian English (2.85 vs 3.87), and is Apache-2.0. Ultra stays as challenger because its vocabulary support is better tested |
| Bias on app names, menu titles and user terms, up to about 100 | Too many for blind replacement. The port's own tests show large numbers of false insertions. See the vocabulary section |
| FluidAudio vocabulary: 99.3% precision | Misleading here. Measured on clips whose listed terms were expected. With unrelated terms the same system inserted 40 wrong terms in 200 sentences |
| Best cloud: Scribe v3 Live | Still very good, but it needs an own ElevenLabs key. Vercel lists only `scribe-v2-realtime`, and refuses key terms for it on Vercel's keys |
| Eleven v4 Turbo: 258 ms to first audio | AA now shows a 163 ms median |
| Phonon on a Mac: no time known | About 20 ms on an M5 Pro `[P]`. Still no independent figure |
| Bake-off, 26 December: Apple "as good as the services in quiet" | Not shown. 80 synthetic clips, interval −12 to +4 points against the best service, on a virtual Mac that only has `DictationTranscriber`. A real Mac probably runs the other engine, `SpeechTranscriber` with `.fastResults` |

**Order of work**
1. Same day, no download: record a little past key-up (see audio section), remove the two "less accurate" options from the engine that gives the *final* text, pass a small vocabulary to `DictationTranscriber`, set a proper voice.
2. Run the 30-minute bake-off (last section) on the user's Mac and voice.
3. Add FluidAudio with Cohere Nano behind the existing `Transcriber` protocol, if it wins.
4. Replace the upload after key-up by a streaming session for the cloud choice.

Confidence: high on step 1 (Apple's own documentation). Medium on Cohere Nano: independent accuracy is strong, but nobody has published it on two-second commands, and the Mac speed is from the port's author on an M5 Pro. Low on exact gains for this user until step 2.

### Gaps
- Which Apple engine the user's Mac actually runs, and with which locale (`en-US` or `en-IN`), was not checked. The app takes the first preferred language of the system. Log both.

## How accurate are the engines on short commands with names and an Indian accent?

### Takeaway
No public benchmark tests short Mac commands. On the nearest proxies Apple's engines come last among current local options, Cohere 2.0 Nano leads the models small enough for an app, and the best cloud engines are close to each other. Differences between good engines are smaller than the likely gain from fixing configuration and names.

### Cited Findings
**Apple against others**
- FLEURS, M5 MacBook Air, macOS 27.0, about 150 sentences a language, English WER: Apple system dictation 13.83%, Apple `SpeechTranscriber` 8.80%, Whisper Small 7.04%, Parakeet Ultra 5.89%, Whisper large-v3-turbo 5.49%, Qwen3-ASR 1.7B 4.49%. The page equates system dictation with `DictationTranscriber`'s models. `[I]` for the models, but the author sells a transcription app — [Whisper Notes, September 2026](https://whispernotes.app/blog/apple-speech-vs-whisper)
- An earlier test agrees in direction: English, M2 Pro, Apple 6.7%, Parakeet v3 4.5%, Whisper turbo 3.9% `[I, seller of a dictation app]` — [Yap](https://dev.to/yapapp/parakeet-tdt-v3-vs-whisper-large-v3-turbo-vs-apple-speech-25-language-on-device-benchmark-on-apple-3d5n)
- Contradicting: one 7.5-minute podcast gave Apple 10.3%, Parakeet v2 12.3%, Whisper turbo 1.5%. One file only `[I]` — [9to5Mac, July 2025](https://9to5mac.com/2025/07/03/how-accurate-is-apples-new-transcription-ai-we-tested-it-against-whisper-and-parakeet/)
- Our own run, `DictationTranscriber`, computer voices: 90% of 80 clean commands exactly right, 74% with four people talking at 10 dB. With the Indian voice "Rishi": 14 of 16 clean, 10 of 16 in noise. "Open GitHub and show my pull requests" became "Open Jeb and show Michael requests" `[O]` — [results and jsonl in the repository](https://github.com/ishaangupta-YB/open-dive/blob/main/eval/results/voice-2026-12-26.md)
- In the same run MAI Transcribe 2 was 94% clean and 95% in noise, Scribe v2 95% and 89%, GPT Transcribe 95% and 86% `[O]` — [same](https://github.com/ishaangupta-YB/open-dive/blob/main/eval/results/voice-2026-12-26.md)

**OASR, offline, all `[I]`** — [Open ASR Leaderboard](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard)

| Model | Average WER % | Entity match % | Indian English WER % |
|---|---|---|---|
| Cohere Transcribe 2.0 (3.7 GB on a Mac) | 4.97 | 87.8 | 2.75 |
| AssemblyAI STT-3.7 (cloud) | 5.41 | 85.8 | 3.20 |
| **Cohere Transcribe 2.0 Nano** | **5.77** | **86.6** | **2.85** |
| Voxtral Mini Transcribe 3 (cloud) | 5.93 | 89.6 | 3.33 |
| ElevenLabs Scribe v2 (cloud) | 5.93 | not scored | 3.32 |
| Qwen3-ASR 1.7B | 6.15 | 86.6 | 3.50 |
| Parakeet Ultra | 6.56 | 84.4 | 3.87 |
| Gemini Transcribe 1 (cloud) | 6.59 | 90.2 | 3.30 |
| GPT Transcribe (cloud) | 6.80 | 90.0 | 3.63 |
| Parakeet TDT 0.6B v2 | 6.93 | 85.7 | 3.89 |
| Parakeet TDT 0.6B v3 | 7.04 | 78.8 | 4.14 |
| Nemotron Speech Streaming EN 0.6B | 7.47 | 75.6 | 4.44 |
| Whisper large-v3 | 8.24 | 87.3 | 3.95 |
| Whisper large-v3-turbo | 8.75 | 85.8 | 4.77 |
| Voxtral Mini 4B Realtime | 9.72 | 83.7 | 8.86 |
| Nemotron 3.5 ASR Streaming (multilingual) | 11.09 | 59.8 | 7.30 |

- The Indian English set ("Monsoon") is 5.6 hours of spontaneous phone conversation from 1,444 speakers in 428 districts, clips of about 10 seconds. Its authors call a spread of 0.18 points across eight models too small to resolve. The gap between Nano and the Parakeets is about 1 point — [Hugging Face blog](https://raw.githubusercontent.com/huggingface/blog/main/open-asr-leaderboard-global-south.md)
- The ranking of accents differs by model: Voxtral Mini varies by 1.68 points between regions of India, Whisper turbo by 0.46 — [same](https://raw.githubusercontent.com/huggingface/blog/main/open-asr-leaderboard-global-south.md)
- Not in the 91 rows: Apple, Parakeet Unified, Nemotron-Labs Unified, Moonshine, Scribe v3, Deepgram — [OASR](https://huggingface.co/spaces/hf-audio/open_asr_leaderboard)
- Parakeet Unified EN: average WER 5.91% offline, 6.52% at 560 ms, 6.92% at 320 ms, 8.44% at 160 ms `[V]` — [NVIDIA card](https://huggingface.co/nvidia/parakeet-unified-en-0.6b). Our own run: 3.48% at 640 ms and 3.85% at 320 ms on 100 LibriSpeech test-other files, which are audiobooks and not commands `[O]` — [spikes.md](https://github.com/ishaangupta-YB/open-dive/blob/main/research/spikes.md)

**AA streaming, all `[I]`.** "Agent talk" is the part of the test made of speech to voice agents, so the nearest to commands. Delay is from end of speech to final text, measured from AA's site — [Artificial Analysis](https://artificialanalysis.ai/speech-to-text/streaming)

| Engine | Agent talk WER % | Overall % | Final text s | $ per 1,000 min | On Vercel's list, streaming |
|---|---|---|---|---|---|
| Gemini Transcribe Live 1 | 1.52 | 2.43 | 0.33 | 6.40 | yes |
| MAI-Transcribe-2-Streaming | 2.01 | 2.33 | 0.13 | 9.00 | yes |
| **AssemblyAI STT-3.7 Realtime Agent** | **2.10** | **3.03** | **0.10** | **7.50** | **yes** |
| ElevenLabs Scribe v3 Live | 2.48 | 2.66 | 0.08 | 3.67 | no |
| AssemblyAI Universal-3.6 Pro Realtime (min. latency) | 2.61 | 3.38 | 0.19 | 7.50 | yes |
| ElevenLabs Scribe v2 Realtime | 2.69 | 3.29 | 0.03 | 6.50 | yes |
| GPT Live Transcribe | 2.73 | 3.85 | 0.81 | 17.00 | yes |
| Soniox v6 | 3.37 | 4.35 | 0.08 | 2.00 | no |
| Deepgram Nova-3 | 3.96 | 4.19 | 0.07 | 7.70 | yes |
| Deepgram Flux | 5.03 | 5.72 | 0.05 | 7.70 | yes |
| Nemotron 3 ASR 560 ms (open weights) | 5.49 | 5.78 | 0.25 | 0 | – |

- AssemblyAI reports entity error rates of 14.4% for its Universal-3.6 Pro Realtime, 18.5% for Scribe v2, 26.1% for Nova-3 and 30.1% for Flux `[V]`, seen through search results — [AssemblyAI](https://assemblyai.com/blog/entity-accuracy-in-speech-to-text)

### Inferences
- An average of 5% word errors still breaks many commands, because one wrong name is a failed command. Choose by "did the right thing happen", not by WER.
- The multilingual Nemotron 3.5 streaming model, Voxtral Realtime and Deepgram Flux should be dropped from the shortlist for this user.
- Deepgram is attractive only for speed. AssemblyAI and MAI are clearly more accurate and almost as fast.

### Gaps
- No independent accuracy for Apple's engines with an Indian accent, nor for `en-IN` against `en-US` models.
- No independent result for Parakeet Unified or Moonshine on names or accents.
- OASR's table does not show Scribe v3, so no independent offline figure for it here.

## Does vocabulary or context biasing help, and what do dictation products do?

### Takeaway
Yes for rare names, but a long list of words that are not in the sentence damages ordinary words. Use a short list per moment, and resolve names against the Mac's real lists of apps, files and contacts after transcription.

### Cited Findings
**Which engines can be biased**
- `DictationTranscriber`: `contextualStrings`, at most 100 phrases, one or two words each; also a custom language model with pronunciations — [Apple](https://developer.apple.com/documentation/speech/analysiscontext/contextualstrings). It also has a hint `.atypicalSpeech` for "a heavy accent, lisp, or other confounding factor" — [Apple](https://developer.apple.com/documentation/speech/dictationtranscriber/contenthint)
- `SpeechTranscriber`: Apple documents these strings for the dictation module. A paired test on macOS 27.0.1 found 36 of 64 target words with and without vocabulary for the app's normal engine, 41 of 64 with contextual dictation and 41 of 64 with custom models `[A]` — [ListenToMe #236](https://github.com/tomqwu/ListenToMe/issues/236)
- FluidAudio rescoring with a small CTC model works with the Parakeet TDT and Unified engines. Parakeet v3-family models can also be biased while decoding, but then "an over-fire cannot be undone". Accuracy is reduced in streaming mode, so the guide advises running it on the complete audio — [CustomVocabulary.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/CustomVocabulary.md)
- Cohere 2.0 Nano: no vocabulary input is documented. The Core ML port gives word times — [FluidAudio Cohere.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/Cohere.md), [model card](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano)
- WhisperKit's open-source version has a `prompt` option; custom vocabulary is a paid Argmax Pro feature — [Argmax README](https://github.com/argmaxinc/argmax-oss-swift)
- AssemblyAI STT-3.7 realtime: key terms are included in the gateway's rate. Deepgram Nova-3 and Flux English: +$0.0013 a minute, at most 500 tokens of terms — [Vercel docs](https://vercel.com/docs/ai-gateway/modalities/speech-to-text)
- ElevenLabs Scribe v3 Live: up to 100 key terms and 1,000 characters in a session, or a stored library of up to 10,000 — [ElevenLabs guide](https://elevenlabs.io/docs/capabilities/speech-to-text). The list can be replaced mid-session with `update_keyterms`, and `previous_text` can be sent with the first piece of audio — [API reference](https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime)

**How much it helps, and what it breaks** `[P]` unless marked, all from [CustomVocabulary.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/CustomVocabulary.md)
- Terms that are really spoken (599 earnings-call clips): correct at the right place rose from 529 to 943 of 1,056 with today's defaults, and word errors fell from 16.14% to 13.70%.
- Terms that are not spoken (200 FLEURS sentences, unrelated list): 0 false insertions became 40, and word errors rose from 6.09% to 6.91%.
- In real dictation clips the defaults turned "a twist of lime" into "Tuist", "analytics" into "Qualtrics" and "Xcode" into "Codex". Stricter values (`cbw: 0, minSimilarity: 0.7`) made none of these errors and kept 3 of 9 good corrections.
- "Donahue" was written "Byrne-Donoghue" in 3 of 3 runs once that name was a key term. The advice is a list of about twenty terms for the call at hand instead of an export of hundreds. Passing the agent's context cut word errors by 8.9% and place-name errors by 30.7% `[V]` — [AssemblyAI](https://www.assemblyai.com/blog/when-keyterm-prompting-backfires)

**Dictation products**
- **Wispr Flow** uses its own cloud model, Canto, trained to use the personal dictionary, and to weigh each entry against the sound instead of forcing it. A language model then removes fillers and applies self-corrections. Claims: 3.4% word errors on real dictation, 9.1% with noise, whispering or short replies `[V]` — [Wispr](https://wisprflow.ai/dictation-blogs/speech-to-text-how-it-works)
- Its time budget is 700 ms after the end of speech: under 200 ms for recognition, under 200 ms for the language model, 200 ms for the network `[V]` — [Wispr CTO, September 2025](https://wisprflow.ai/post/technical-challenges)
- It replaced several parallel recognisers by one, because the slowest one set the delay; dictations slower than one second fell by 54% on desktop `[V]` — [Wispr](https://wisprflow.ai/canto-1-results)
- It reads the text around the cursor and in the focused area to spell names, on by default. Screenshots are a separate option, off by default. Password and purely numeric fields are left out — [Wispr help](https://docs.wisprflow.ai/articles/4678293671-feature-context-awareness)
- **Superwhisper** in its "Super" mode sends the active app, the text of the field, selected text and what was copied within 3 seconds to a language model. For local use it calls Cohere Transcribe its most accurate model and Parakeet suited to short English `[V]` — [Superwhisper](https://superwhisper.com/docs/modes/super.md)
- Known failure of such clean-up: the model answers the dictated question, and "transcription only" instructions did not stop it for one user `[A]` — [Superwhisper feedback board](https://superwhisper.userjot.com/board/p/ability-to-have-language-model-ignore-questions.) (seen in search results)
- Independent comparison (Voice Arena, 10 Mac apps, November): Wispr reports 79.4% of its drafts usable unedited — [Wispr](https://wisprflow.ai/research/voice-arena). Aqua Voice claims 80.5% on the same benchmark and gives Apple Dictation 34.5% — [Aqua](https://aquavoice.com/vs/mac-dictation). Both seen in search results; the original table was not found.

**Correction by a language model**
- Free of tight limits it is risky; with limits it helps. In RECOVER the model may only replace a phrase by an entry of a given list, and code checks similarity. Errors in names fell by 14 to 46%. Precision on Common Voice fell from 96.4% to 87.7%. It used Whisper-small, which leaves much to repair, and gives no times `[V, authors]` — [arXiv 2603.16411](https://arxiv.org/html/2603.16411v1)
- For clean-up of 30-second dictations, the best model took 2.0 s and scored 100, Gemini 2.5 Flash Lite 0.70 s and 97, a fast 4B model 0.28 s and 81 (synthetic data) `[V]` — [AssemblyAI](https://www.assemblyai.com/blog/best-llms-dictation-cleanup)

### Inferences
**Recommendation for commands: no separate clean-up pass.** The planner is already a language model that reads the sentence. A second one adds about 0.3 to 2 s and may change "delete" or a number unseen. Instead:
1. Give the planner the raw text, the frontmost app, and up to about 20 *candidates* for doubtful words. Say plainly that the text comes from speech and may be misheard.
2. Resolve names in code. When a step needs an app, file, contact or button, compare the heard words with the real list by spelling and sound. One clear winner: use it. Two close ones: ask. None: say what was heard.
3. For delete, send, buy: show the exact resolved name, and never accept one that only a correction produced without showing it.
4. Pass to the recogniser at most about 20 to 30 distinctive words: the running apps, the user's own dictionary, names in the focused window. Leave out short words that sound like ordinary English. Screen words are untrusted: they may raise a candidate, never an action.
5. Learn from repairs. When the user corrects a word, offer to add it to a personal dictionary. That is the visible part of Wispr's behaviour that can be copied cheaply.
6. Dictation into a text field is a different job. There a clean-up pass is worthwhile, with the raw text one undo away.

- The FluidAudio maintainers' warning in note 06 not to feed "screen-harvested term lists" fits these numbers.
- Cohere Nano without biasing plus list lookup may still beat Parakeet with biasing. Only the bake-off can say.

### Gaps
- No independent test compares the effect of key terms between cloud providers.
- FluidAudio's `VocabularyBoostingSession` takes a text, token times and the audio, so using it on Cohere's output looks possible. It is not documented and was not tried.

## Which local engine fits a native Swift app?

### Takeaway
FluidAudio is the right package: Apache-2.0, Swift, macOS 14 or later (Phonon speech needs 15), with Cohere Nano, all Parakeets and Phonon speech in one dependency. Licences allow commercial and open-source use for every model picked here.

### Cited Findings
| Model in FluidAudio | Download | Speed on M5 Pro `[P]` | Memory `[P]` | Partial results | Licence |
|---|---|---|---|---|---|
| Cohere 2.0 Nano | 345 MB int8 encoder + 160 MB decoder | 70–95 ms per window (up to 35 s) + about 2.5 ms per token | 80 MB peak for the process | No | [Apache-2.0](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano) |
| Parakeet Ultra | about 630 MB | 151× real time | not found | Not suitable | [CC-BY-4.0](https://huggingface.co/moondream/parakeet-ultra) |
| Parakeet Unified EN | about 600 MB (ADR) | 640 ms tier 27×, 320 ms tier 10× | not found | Yes, 320 ms and up | port says [CC-BY-4.0](https://huggingface.co/FluidInference/parakeet-unified-en-0.6b-coreml), NVIDIA says [NVIDIA Open Model License](https://huggingface.co/nvidia/parakeet-unified-en-0.6b): follow NVIDIA's |
| Nemotron Streaming EN | not checked | 560 ms tier 40.7× | not found | Yes, 560 ms and up | NVIDIA Open Model License |

Sources of the rows: [Cohere.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/Cohere.md), [Benchmarks.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Benchmarks.md), [Unified Core ML card](https://huggingface.co/FluidInference/parakeet-unified-en-0.6b-coreml).

- The 80 MB counts the app's process. Models on the Neural Engine may use memory elsewhere, so measure on the Mac. The full Cohere 2.0 needs 3.7 GB and 1.3 s a window, so it is not an option for commands `[P]` — [Cohere.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/Cohere.md)
- Cohere Nano covers 14 languages; Hindi is not one of them. On clips under 3 s automatic language detection costs it 2.29 points, so set `language: "en"`. It more than doubles the errors of the large model on mixed-language speech (14.91% vs 7.05%). It is not a streaming model `[V]` — [model card](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano)
- It wrote something on 0.61% of clips without speech in the maker's test, so silence rarely becomes a command `[V]` — [model card](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano)
- Other sizes, M5 Air, median speed and peak memory on short clips: Parakeet v3 76×, 0.09 GiB; Apple 31×, not visible; Qwen3-ASR 1.7B 11×, 2.43 GiB; Whisper turbo 3×, 1.87 GiB, 2 GB download `[I, seller]` — [Whisper Notes](https://whispernotes.app/blog/apple-speech-vs-whisper)
- **Hindi:** Apple's engine writes it in Latin letters, Qwen3-ASR 1.7B has 13.19% word errors, Whisper turbo 29.64% `[I, seller]` — [Whisper Notes](https://whispernotes.app/blog/apple-speech-vs-whisper)
- WhisperKit (now argmax-oss-swift) is MIT — [Argmax](https://github.com/argmaxinc/argmax-oss-swift)
- FluidAudio can drop parts that are not used through package traits (`TTS`, `Diarizer`, `NemoTextProcessing`) — [README](https://github.com/FluidInference/FluidAudio)
- On M2 and M3 an older Nemotron conversion silently ran on the CPU: up to 6.5 minutes for the first load — [NemotronMultilingual.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/NemotronMultilingual.md)

### Inferences
- **Delay at key-up** for Cohere Nano: about 95 ms plus 15 tokens × 2.5 ms, so roughly 110 to 135 ms on an M5 Pro `[calc]`. That is the level of today's 111 to 119 ms with Apple's engine. Older chips will be slower; not published.
- **Integration path** (small, because the seams exist):
  1. New type `LocalFinalTranscriber: Transcriber` in the Mac target. It feeds the sound to `AppleTranscriber` for partials and collects the same samples at 16 kHz.
  2. When the sound ends, it runs (method names from the port's documentation, not compiled) `CoherePipeline.transcribeLong(…, language: .english, transcriptMode: .verbatim)` on all samples and yields that as the only `isFinal` transcript. Verbatim, because `Turn` must see "no, wait".
  3. Limit of 400 ms: if the model is not ready or late, Apple's text counts. "Stop" is still taken from the partials at once.
  4. If the final text differs from what an early step was based on, that step is undone or stopped. The rule in ADR-0005 (only open an app, after three equal partials) already keeps this harmless.
  5. Download on first use with a consent line showing size and licence, checked by hash. Load at app start, time one run, and fall back if it exceeds the limit.
  6. Pin an exact FluidAudio version, and put it into a target of its own, so that the core still builds on Linux.
- Two engines cost little more than one here, because Apple's needs no download. If the bake-off shows Parakeet Unified equal to Nano, prefer Unified alone: one model for partial and final text, and tested vocabulary support.
- If the user mixes Hindi and English, none of the small local models is right. The cloud option should then be the default for them.

### Gaps
- No published Mac timing for Cohere Nano below an M5 Pro. The model is three weeks old, and so is its port.
- MLX-based packages were not compared in depth: they use the GPU, which the planner's local model may need.

## Which cloud option, and what does the user's key reach?

### Takeaway
The Vercel gateway does offer real streaming transcription over a WebSocket, and a Swift client is small. Best choice reachable with the existing key: `assemblyai/stt-3.7-realtime-agent`, because it streams, is fast, and takes key terms at no extra cost. Next best: `microsoft/mai-transcribe-2-streaming`, whose non-streaming sibling was the most robust in noise in our own test.

### Cited Findings
**Vercel AI Gateway**
- Streaming works for `scribe-v2-realtime`, `gpt-live-transcribe`, `gemini-3.5-transcribe-live`, `mai-transcribe-2-streaming`, `nova-3`, `flux-general-en`, `stt-3.7-realtime`, `stt-3.7-realtime-agent`, `universal-3.6-pro-realtime` and others — [docs, 14 December 2026](https://vercel.com/docs/ai-gateway/modalities/speech-to-text). The live model list tags them `websocket-transcription` and also has `gemini-transcribe-live-1` and `voxtral-mini-transcribe-realtime-3.1` — [model list](https://ai-gateway.vercel.sh/v1/models)
- The documentation shows it only through the JavaScript SDK, where it is marked experimental. The protocol is readable in the SDK's source (`@ai-sdk/gateway` 4.0.181, `@ai-sdk/provider-utils`):
  - Connect to `wss://ai-gateway.vercel.sh/v4/ai/transcription-model?ai-model-id=<model>`, subprotocols `ai-gateway-transcription.v1` and `ai-gateway-auth.<key>`. The SDK also passes the same headers as for its other calls.
  - First a text frame: `{"type":"transcription-stream.start","inputAudioFormat":{"type":"audio/pcm","rate":16000},"providerOptions":{…}}`.
  - Then binary frames of raw audio, at most 64 KiB each.
  - At the end: `{"type":"transcription-stream.audio-done"}`. Closing without it cancels.
  - Answers are JSON parts such as `transcript-partial`, `transcript-delta`, `transcript-final`, `error`, `finish`. — [npm: @ai-sdk/gateway](https://www.npmjs.com/package/@ai-sdk/gateway)
- Key terms on Vercel's own keys: yes for the two STT-3.7 realtime models (`providerOptions.assemblyai.streaming.keytermsPrompt`) and for Nova-3 and Flux English (`deepgram.keyterm`). No for `scribe-v2-realtime` and `universal-3.6-pro-realtime`, which refuse the session or the option — [docs](https://vercel.com/docs/ai-gateway/modalities/speech-to-text)
- AssemblyAI sessions are billed by open time, silence included — [docs](https://vercel.com/docs/ai-gateway/modalities/speech-to-text)
- `scribe_v3_live` is not in the list — [model list](https://ai-gateway.vercel.sh/v1/models)
- The free tier took five sentences a minute from each model in our own test `[O]` — [repository](https://github.com/ishaangupta-YB/open-dive/blob/main/eval/results/voice-2026-12-26.md)

**Other keys**
- **OpenRouter:** file transcription at `/api/v1/audio/transcriptions` with 40 models, among them `elevenlabs/scribe-v3`, `cohere/transcribe-2-nano`, `assemblyai/universal-3-6-pro` and `microsoft/mai-transcribe-2.5` — [model list](https://openrouter.ai/api/v1/audio/transcriptions/models). Live transcription exists at `wss://openrouter.ai/api/alpha/realtime` (Scribe, STT-3.7, Inworld, Voxtral), but is "in alpha" and may change without notice — [docs](https://openrouter.ai/docs/guides/overview/multimodal/realtime)
- **Sandbase:** its model list, read with the user's key, has 127 models and none for transcription or speech; two "omni" models are the only ones with a name that suggests audio — [models endpoint](https://api.sandbase.ai/v1/models)

**Price and privacy**
- Per hour, from AA's prices `[calc]`: STT-3.7 agent $0.45, MAI streaming $0.54, Gemini Live $0.38, Nova-3 and Flux $0.46, Scribe v3 Live $0.22 — [AA](https://artificialanalysis.ai/speech-to-text/streaming). ElevenLabs lists $0.22 an hour, plus $0.05 for key terms — [ElevenLabs](https://elevenlabs.io/pricing/api)
- MAI Transcribe 2, whole file, on the gateway: $0.00002778 a second, $0.10 an hour `[calc]` — [model list](https://ai-gateway.vercel.sh/v1/models)
- ElevenLabs keeps logs by default; zero retention is for enterprise customers. It has an Indian endpoint — [API reference](https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime)
- Vercel can restrict a request to providers with a zero-retention agreement, for Pro and Enterprise teams, and fails if there is none — [Vercel ZDR](https://vercel.com/docs/ai-gateway/security-and-compliance/zdr). On Vercel's keys Deepgram's use of data for training is always switched off — [docs](https://vercel.com/docs/ai-gateway/modalities/speech-to-text)

### Inferences
- **What to change in the app:** `Gateway.swift` uploads the whole recording after key-up. A session opened at key-down sends sound while the user speaks, so only the last words remain to be done. `Wire` already exists for the conversation mode and can carry this.
- Keep Mac transcription running beside it, as today, for partials, "stop" and the 3-second fallback.
- One hour of actual speech a day would cost about half a dollar. Commands are far less, so accuracy and privacy should decide, not price.
- If the user is willing to add one key, ElevenLabs is the strongest single one: cheapest good streaming, changeable vocabulary, and the best voice.

### Gaps
- The streaming protocol was read, not exercised: the budget was used up. First check once it is raised: that a plain Swift WebSocket is accepted, and that MAI streaming honours a phrase list (documented only for whole files).
- Whether AssemblyAI, Microsoft or ElevenLabs have a zero-retention agreement with Vercel was not found.
- Delay from India to these services was not found. AA's times are from its own location.

## Could a model take the audio directly and skip transcription?

### Takeaway
It works, and it is what Skydive does, but published tests show no reliable accuracy gain over a good transcript plus a strong text model. Keep it as an option for the planner, not as the fix for misheard words.

### Cited Findings
- OpenAI: with Skydive "your voice goes straight into the model as a stream of audio tokens", and it "will often start working on the first step of a task while you're still describing the full request". Audio is not kept, transcripts may be — [OpenAI](https://openai.com/index/meet-skydive/)
- Tool calls from speech, same model with direct audio against transcript first: Gemini 3.1 Flash Live 70.4 vs 71.3, GPT-Realtime-1.5 59.2 vs 58.8, Qwen3-Omni 60.4 vs 58.9. The same requests as text: 73.0, 64.0 and 62.2. Wrong argument values were the largest group of errors `[I, authors at Dialpad]` — [arXiv 2605.15104](https://arxiv.org/html/2605.15104)
- 30,000 synthetic spoken commands: on simple ones Qwen3-Omni 30B reached 92.4% and Whisper plus Gemma 27B 87.9%; on blended requests 41.7% against 50.5%. The authors conclude that direct speech models "do not yet consistently outperform" the two-step way `[I]` — [arXiv 2604.22821](https://arxiv.org/html/2604.22821)
- Our own test: `gpt-realtime-2.1` wrote 95% of commands exactly, level with the transcription services, while the small model answered 8 of 80 sentences itself instead of writing them down `[O]` — [repository](https://github.com/ishaangupta-YB/open-dive/blob/main/eval/results/voice-2026-12-26.md)

### Inferences
- What makes Skydive feel fast is acting on partial speech, not skipping the text. Partial transcripts with stable-prefix rules give the same without tying the planner to one maker.
- Direct audio has one real advantage: the planner hears doubt and emphasis, and can pick between sound-alikes using the screen. A cheap test: attach the audio to the planner's request for models that accept it, *with* the transcript, and compare command success.
- Costs of the switch: only some models take audio, no text to show, log or check before a risky step, and no local "stop" unless a recogniser runs anyway.

### Gaps
- No published test of direct audio against transcripts for controlling a screen, or with Indian accents.

## Which voice should speak?

### Takeaway
Phonon 31M through FluidAudio: about 20 ms to first sound, Apache-2.0, English only, and rated above the other small open voices. In the cloud, move from `eleven-flash-v2.5` to `eleven-v4-turbo` and stream it.

### Cited Findings
| Voice | AA blind rating (Elo) `[I]` | First sound | Price per 1M characters | Where |
|---|---|---|---|---|
| Eleven v4 Turbo | 1344 ± 13 | 163 ms median `[I]` | $40 | Vercel (WebSocket), OpenRouter |
| Speechify Simba 3.5 | 1300 ± 14 | 94 ms `[I]` | $6.58 | OpenRouter |
| Inworld TTS-2 Flash | 1216 ± 11 | 80 ms `[I]` | $10.42 (AA), $15 at Vercel | Vercel, OpenRouter |
| **Phonon 31M English** | **1105 ± 12** | **about 20 ms on M5 Pro `[P]`, 37 ms on iPhone 16 Pro `[V]`** | free | local |
| Eleven Flash v2.5 (used today) | 1075 (24 December) | not found at AA | $40 at Vercel | Vercel |
| Kokoro 82M | 1060 ± 10 | whole clip: 241 ms, or about 80 ms with v3 `[P]` | free | local |

Sources: [AA ratings](https://artificialanalysis.ai/text-to-speech/leaderboard/provider-voice), [AA speed](https://artificialanalysis.ai/text-to-speech), [FluidAudio PocketTTS.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/PocketTTS.md), [Gradium Swift guide](https://github.com/gradium-ai/xn-ptts/blob/main/ios/PhononTTS/README.md), [FluidAudio TTS benchmarks](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/Benchmarks.md), [Vercel model list](https://ai-gateway.vercel.sh/v1/models).

- In FluidAudio: `PocketTtsSmallManager(model: .phonon31m)`, 25 English voices, 80 ms frames, 19 to 25 times real time. A Swift text normaliser reads numbers, currency, e-mail addresses and URLs; it matches the original on 907 test inputs `[P]` — [PocketTTS.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/TTS/PocketTTS.md#phonon-31m-gradium)
- Needs macOS 15, which is the app's minimum already — [Models.md](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/Models.md). Weights Apache-2.0; the 40M and multilingual siblings are non-commercial — [model card](https://huggingface.co/gradium/phonon-31m-en)
- Apple: Siri's voices are not available to other apps, and Premium voices are only slightly better than the standard ones, according to one user discussion `[A]` — [Zotero forum](https://forums.zotero.org/discussion/134971/) (seen in search results). Enhanced and Premium voices must be downloaded by the user in System Settings.

### Inferences
- The present default voice is probably the compact one, because the code names none. As a stopgap choose the best installed voice from `AVSpeechSynthesisVoice.speechVoices()` by quality for the user's language, and offer a "Listen" button.
- **How to speak:** at most one short sentence. "Done", "Which one?" and similar are rendered once and kept, so they start at once. Read a file name, never a path. Never speak while the key is held. Stop within one 80 ms frame at key-down or "stop".
- Use one voice for all replies. Switching between a local and a cloud voice in one session sounds broken. If the cloud voice has not started after 400 ms, show the text and stay silent instead.
- Replies in Hindi or other languages need another model: PocketTTS or the cloud voice.

### Gaps
- No rating of Apple's voices in AA's arena, and no independent Mac timing for Phonon.
- An Indian English voice in Phonon is not listed. Inworld and ElevenLabs offer large voice libraries; not compared.

## Does the audio front end hurt recognition?

### Takeaway
Yes, noise reduction and voice processing can. The app already uses the plain microphone while the key is held, which is right. The remaining risks are the first and last word, and Bluetooth microphones.

### Cited Findings
- A denoiser placed before recognition made results worse for all four systems tested and all nine noise conditions. Whisper with noise bursts at 10 dB: 8.0% became 17.7% errors; Parakeet 10.05% became 13.29%. One denoiser and medical recordings `[I]` — [arXiv 2512.17562](https://arxiv.org/abs/2512.17562). A second study found the same for Whisper with another enhancer — [arXiv 2603.04710](https://arxiv.org/abs/2603.04710) (both read through search results)
- macOS voice processing: on an M1 Max it failed at every start because Spatial Audio shows the speakers as six channels. Each failure blocked sound for about 2 s, and the first words were lost. The team switched it off `[A]` — [Fora Soft, May 2026](https://www.forasoft.com/ship-log/spatial-audio-vpio)
- Our own test with it on, through a loopback device: 0 of 15 sentences understood, level down from 0.70 to 0.0095 `[O]`. The setup makes the voice look like echo, so this is no verdict on a room — [PHASE-3.md](https://github.com/ishaangupta-YB/open-dive/blob/main/plan/PHASE-3.md)
- The microphone opens 165 ms after key-down (median, virtual M4) `[O]` — [PHASE-3.md](https://github.com/ishaangupta-YB/open-dive/blob/main/plan/PHASE-3.md)
- Wispr recommends the built-in or a wired microphone. AirPods "may start slowly" and cause more errors; it advises a brief pause after pressing the key — [Wispr help](https://docs.wisprflow.ai/articles/3566082841-fix-missing-first-words-in-transcriptions)
- Opening an AirPods microphone switches playback to call quality, 16 or 24 kHz `[A]` — [vorssaint #4749](https://github.com/vorssaint/vorssaint-utils/issues/4749)

### Inferences
- **First word.** Key-down to open microphone of 165 ms is long enough to lose "Open" when people press and speak together. Options:
  1. Show the listening sign and play the start sound only when real samples arrive, not at key-down.
  2. Let the user choose to keep the microphone warm for a minute after a command, with a ring buffer of about 500 ms that is put in front. macOS then shows the orange dot all that time, so it needs a clear setting, off by default.
  3. Do not keep it always open: that breaks the promise that the microphone is open only while the key is held.
- **Last word.** The code keeps nothing said after key-up: in `Listener.swift` the sentence ends with the first piece of sound that reaches the moment of release, and the 150 ms there only wait for sound still on its way. People often let go on the last syllable. Record 150 to 250 ms longer, then add about 200 ms of silence for the model. This costs the same time at key-up, so test 0, 150 and 250 ms.
- **After a spoken reply.** `Turn.swift` ignores the first 150 ms of a held key when the app has just spoken (`heldEcho`). With a voice switched on this can cut a first word too.
- **Silence.** Trim only long silence, with 300 ms left on both sides. Reject recordings without speech before the model runs, because models invent words from silence.
- **Sample rate.** Take the device's own rate and convert once to 16 kHz mono. All engines here want 16 kHz. A 16 kHz Bluetooth microphone loses nothing in rate, but its coding does.
- **Microphone.** A setting with "Built-in (recommended)" as default whenever output is Bluetooth. `AVAudioEngine` uses the system's default input, so choosing a device needs Core Audio. With the lid closed the built-in one is unusable: detect silence and say so.
- **Several channels.** `Microphone.swift` averages all channels. With an interface where only one channel is connected this lowers the level. Better take the loudest channel.
- **Open microphone.** Prefer half-duplex (not listening while speaking) over voice processing, unless the bake-off shows no loss.

### Gaps
- No measurement of Apple's voice processing against plain input for word errors was found. The bake-off can include it at no cost.

## How is it settled on the user's own voice in under 30 minutes?

### Takeaway
Record 48 commands once, replay the same files into every engine, and count commands that would have done the right thing. The tool for it, `OpenDiveVoiceBench`, exists and accepts recordings named `<name>-<number>.wav`.

### Cited Findings
- The bench runs every engine through the app's own `Transcriber` and compares in pairs; recordings of people can be dropped into one folder at 16 kHz — [P3-D handoff](https://github.com/ishaangupta-YB/open-dive/blob/main/plan/handoffs/P3-D.md)
- Its 40 commands contain few hard names: GitHub, Visual Studio Code, Priya Sharma, Safari — [commands.json](https://github.com/ishaangupta-YB/open-dive/blob/main/eval/voice/commands.json)
- Measure the whole sentence and not only the listed terms, because term hits nearly always rise `[V]` — [AssemblyAI](https://www.assemblyai.com/blog/when-keyterm-prompting-backfires)

### Inferences
**Minutes 0–3: set up.** Real Mac, built-in microphone, normal room. The page fills the gaps below from the user's own apps, contacts and recent files, and shows one sentence at a time. Hold the key, read, release. Read naturally, no repeats except after a cough.

**Minutes 3–12: 48 recordings**

| Group | Number | Examples |
|---|---|---|
| Apps and code words | 12 | "Open Ghostty." "Open GitHub and show my pull requests." "Switch to Xcode." "Search for FluidAudio in Cursor." |
| People and files, own ones | 12 | "Message <contact> that I'm running late." "Open <recent file>." "Move budget 2026 final to the desktop." |
| Numbers, times, spelling | 8 | "Set the volume to 35 percent." "Create an event on the 13th at 3:15." "Write version 2.6.1." |
| Plain interface commands | 8 | "Scroll down a bit." "Sort the files by size." "Close all windows except Safari." |
| Corrections and stop | 8 | "Open Mail, no wait, open Calendar." "Write ten, no, twelve chairs." "Stop." "Not that one, the blue one." |

Then 12 of them again with music from the Mac or a second person talking, and 6 with AirPods if owned.

**Minutes 12–22: replay** (machine time). Engines:
1. Apple as shipped, whichever engine it picks
2. `SpeechTranscriber` without `.fastResults`
3. `DictationTranscriber` without `.frequentFinalization`, with 25 words, with and without `.atypicalSpeech`
4. Cohere 2.0 Nano
5. Parakeet Unified, 640 ms and offline, with and without 25 words
6. Parakeet Ultra with the same words
7. Cloud, if the budget is raised: STT-3.7 agent with the words, MAI Transcribe 2, Scribe v2 (or v3 through OpenRouter)

Run Apple with both `en-IN` and `en-US`. For every list also run one that contains none of the spoken names, to count false insertions.

**Minutes 22–27: voices.** Eight real replies, blind and in random order: today's voice, best installed Apple voice, Phonon, Eleven v4 Turbo. The user picks the better of two, three times each pair of neighbours.

**What is counted**

| Measure | How |
|---|---|
| **Command success (decides)** | After name lookup: action, target and value all right. Code compares, spelling and capitals ignored. The user settles doubtful ones without seeing the engine's name |
| Dangerous error | Wrong text that would still run: other person, other file, other number, lost "not" or "no" |
| Names right | Share of names, before and after lookup |
| False words | Listed words that were not said |
| Delay | Key-up to final text, median and 95th percentile, after two warm-up runs, on battery too |
| Cost of running | First load, memory, whether the Neural Engine is really used |

**Decision rule**
1. Throw out any engine with more than one dangerous error in 48 over the best, over 1 false word in 48, or 95th percentile above 400 ms locally, 800 ms in the cloud.
2. Highest command success wins. A lead counts only if the disagreements are lopsided: with 6 differing sentences all 6 must favour it, with 9 at least 8, with 12 at least 10 (two-sided sign test, 5%) `[calc]`.
3. Otherwise it is a tie. Then the order is: no download (Apple, repaired), then smaller, then the freer licence. A new dependency must earn its place.
4. Local stays the default unless the cloud leads by the same rule. If it does, offer the user the switch with one sentence on what leaves the Mac.
5. If the best engine has under 90% after lookup, look at the recordings before changing models: clipped starts, wrong microphone and wrong locale come first.

- 48 sentences only show large differences: about 12 points or more. That is enough for "takes lots of words wrong", and too little to rank the top engines finely.
- Afterwards keep a button "That was misheard", which stores the text and, only with consent, the sound on this Mac. Fifty such cases are worth more than any leaderboard.

### Gaps
- The thresholds are engineering judgement.
- The rental Mac cannot replace this: a virtual Mac has no `SpeechTranscriber`, and computer voices are easier than people.
