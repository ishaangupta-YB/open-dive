# P3-A handoff (with the first part of P3-B): voice from the microphone to a task

**Built**
- `Sources/OpenDiveVoice` (no Apple framework): `Contracts.swift` (`AudioSource`, `Transcriber`, `Speaker`, `VoiceParts`), `Turn/Turn.swift` (when a sentence is over and what follows, a value without a clock), `Turn/SpokenControl.swift` ("stop", "wait"), `Listen/Listener.swift` (runs the three parts). `ScriptedVoice` in the test kit plays all three.
- `Sources/OpenDiveMac/Voice`: `Microphone` (AVAudioEngine), `AppleTranscriber`, `SystemSpeaker`, `VoiceAccess`. macOS 26: `SpeechTranscriber`, else `DictationTranscriber`. macOS 15, or neither there: `SFSpeechRecognizer` with `requiresOnDeviceRecognition`.
- `LiveSession`: `.use(.voice)`, `.use(.typing)`, `.finishSpeaking` (letting go of a key; nothing sends it yet). State: `hearing`, `voiceProblem`, `input`. Consent: `Preferences.voiceConsent`, asked again every 250 ms while it listens. Replies aloud: `speaksReplies`, off.

**Rules it keeps:** one sentence, at most one instruction. Only "stop" and "wait" act before the end, and only while a task runs. After "stop" nothing of that sentence counts; after "wait" the rest is a correction. A spoken yes approves nothing, a no refuses. While we speak, and 0.6 s after, no sound reaches the transcriber. It closes after 15 s without a word (60 s in noise), but not while a task runs.

**Proven**
- `scripts/test.sh`: 36 tests in `OpenDiveVoiceTests` and 16 in `OpenDiveSessionTests/VoiceTests`, among them 400 random orders of events. 21 faults planted by hand, all found, four of them only after a better test.
- On the Daytona Mac (`VoiceTests`), with sentences read by `say` in place of the microphone, through `DictationTranscriber`: words right, 7 to 9 partials, last word 30 to 66 ms after the end of the sound, instruction 0.82 to 0.90 s after the last sound (0.8 s of it is the pause), "stop" after 0.25 to 0.54 s (four runs). That is a virtual M4, two sentences, one clean voice.

**Not proven, and why**
- A real microphone, echo, a video on the speakers (S-23 in a room), headsets coming and going: the Mac has no microphone. There is **no echo cancellation**: only our own voice is kept out. What a video or another person says while it listens is an instruction.
- `SpeechTranscriber`: not available on a virtual Mac. `SFSpeechRecognizer`: Dictation is off there, so it only answered "disabled", which is now said in words. So **macOS 15 has never understood a word**.
- The questions of macOS for microphone and speech recognition, and the latency gate (p50 130 ms on real hardware). Core ML fallback and Parakeet: not built, Apple's engines come first.
- F-08 (preparing from partial speech), F-35, S-25: not built.

**Surprises**
- The first sentence after a start waited 20 s for the model. `prepare` now transcribes a moment of silence before it says that it listens; 22 ms when the model is there. Until then `input` is `.voice` and `hearing` is nil.
- The analyzers of macOS 26 worked in a program that never asked for speech recognition. Only the old recognizer needs that permission.
- With the hardened runtime the microphone needs the entitlement `com.apple.security.device.audio-input`: `make-app.sh`.

**Next agent**
- Do not start P3-B's gate without a physical Mac. First try `setVoiceProcessingEnabled(true)` on the input node.
- Escape while the bar does not have the keyboard and no task runs reaches nobody: the takeover monitor runs only during a task. ⌘D and the button work, and it closes by itself.
- `Turn.Timing` holds every number worth tuning.
