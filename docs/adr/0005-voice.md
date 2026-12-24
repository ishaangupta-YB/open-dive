# ADR-0005: On-device transcription, hold-to-talk by default, silent replies

**Status:** Accepted. Engine choice is provisional until the bake-off on real Macs (P3-D) · **Evidence:** research/notes/01, 06; research/spikes.md

## Decision

| Slot | Default | Fallback | Best cloud option |
|---|---|---|---|
| Live transcription | Parakeet Unified 0.6B through FluidAudio | Apple SpeechTranscriber; Nemotron for other languages | ElevenLabs `scribe_v3_live` |
| Final transcript | Second offline pass with vocabulary correction | The live transcript | Same session |
| End of turn | Key release | Silero v6 with Smart Turn v3.2 | Scribe or Deepgram Flux |
| Speaking | Off. Phonon-31m-en when on | AVSpeechSynthesizer | Simba 3.5 or Eleven v4 Turbo |
| Echo | None needed while silent | WebRTC AEC3 | Same |
| Speech-to-speech | Opt-in: GPT-Live or Gemini Live calling **our** planner | | |

## Why
- **We tested the riskiest pick**, which had no independent benchmark: 3.48% word error rate at 640 ms on 100 files of LibriSpeech test-other.
- **Hold-to-talk beats every end-of-turn detector.** The best detector waits 810 ms; a key release waits none. Open mic stays available, as in Skydive.
- **Skydive's own replies are visual.** Silence by default also removes most echo and self-triggering problems.
- **Speech-to-speech models are unproven at controlling a GUI**, and Gemini Live caps video at 1 frame per second.

## Rules
- Partial speech may only prepare or do reversible things, after three identical partials.
- Every engine sits behind a protocol, because this field changes monthly.
- Not bundled, for licence reasons: espeak-ng (GPL), TEN VAD (non-compete), LiveKit turn weights, openWakeWord pretrained models and Phonon 40M (non-commercial).
