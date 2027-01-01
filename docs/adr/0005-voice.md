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

## Amendment, 2026-12-26: what was built
- **One key.** The default is now fn (globe); ⌥Space was the earlier shortcut. Hold to speak, let go and it acts. A tap listens for one sentence without the key, for people who cannot hold one, or until it is turned off if they choose that. A custom shortcut is not registered before the user agrees to voice.
- **Apple's engines first**, not Parakeet: `SpeechTranscriber`, else `DictationTranscriber`, else the old recognizer on this Mac. They are there, need no 600 MB download, and hold the latency target on a virtual M4 (below). FluidAudio stays the challenger until both have run on two real Macs.
- **Half a sentence is no instruction.** If the last word does not come within 5 s, nothing is done. Under load the engine once took longer than 1.5 s, and "Rename the folder" would have been carried out without its end.
- **Other sound.** macOS names the apps that are playing. While one is, an open microphone obeys only "stop" and "wait"; its voice processing takes the echo out besides. The held key counts always. No AEC3 and no process tap: the rule is stricter than any filter, and needs no permission to record other apps.
- **Before the end** only an app is opened, after three partial results that agree and once the sentence has gone on.
- **A service is a choice**, asked for by itself, at Vercel's AI Gateway only. This Mac listens along: its partial results are shown, it hears "stop", and its text counts when the service fails or takes over 3 s.
- **Speech to speech** has one tool, which hands the person's words to our own planner. A model made up words nobody had said ("No, the second one" became a request to clarify), so its instruction counts only if it agrees with what this Mac heard.

**Not built:** Parakeet and the Core ML check that goes with it, a check of who speaks (S-25, optional: it needs a model for voices, and voiceprints are biometric data), a wake word, and reacting to a snap (F-52: a false one would end a sentence early).
