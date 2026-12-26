# P3-A handoff: listening

**Built**
- `Sources/OpenDiveVoice` (no Apple framework): `Contracts.swift` (`AudioSource`, `Transcriber`, `Speaker`, `VoiceParts`), `Turn/Turn.swift` (when a sentence is over and what follows, a value without a clock), `Listen/Listener.swift` (runs the parts; a sentence that is over waits for its last word beside the next one). `ScriptedVoice` in the test kit plays all of them.
- `Sources/OpenDiveMac/Voice`: `Microphone` (AVAudioEngine, with macOS's voice processing where no key is held), `AppleTranscriber`, `Loudspeaker` (which apps play), `MacVoice` (puts them together).
- `Sources/OpenDiveApp/Bar/TalkKey.swift`: hold ⌥Space, let go, and it acts. A tap listens for one sentence, or until it is turned off (`Preferences.keepsListening`). `BarPart` closes the microphone when the Mac sleeps, locks or changes user. Settings > Voice.

**Rules it keeps:** one sentence is at most one instruction. Only "stop" and "wait" act before the end. After "stop" nothing of that sentence counts; after "wait" the rest is a correction. A spoken yes approves nothing, a no refuses. **Half a sentence is none:** when the last word does not come in 5 s, or the engine breaks off, nothing is done and the bar says so. Sound is taken up to the moment the key comes up, however late it arrives (`Sound.end`). The microphone opens before the model is loaded, and what is said waits.

**Proven**
- Linux: `OpenDiveVoiceTests` (84 tests) and `OpenDiveSessionTests/VoiceTests`. 34 faults planted by hand, all found, three only after a better test. Review: `P3-review.md`.
- On the Daytona Mac through the real microphone code, with a sound device that plays into its own microphone (`scripts/mac.py <id> ears`, then `hear LoopbackTests`): key up to instruction 111 to 119 ms at the median (target 130), key down to open microphone 165 ms, 18 or 19 of 20 sentences right to the word. `TalkKeyInEveryApp`: the key over another app types nothing there and closes on Escape, lock and a yes taken back.

**Not proven, and why**
- A real microphone, headsets that come and go, macOS 15 (its recognizer has never understood a word here: Dictation is off on that Mac), `SpeechTranscriber` (not on a virtual Mac), the questions of macOS inside the finished app. The user has `plan/VOICE-TEST.md` for that.
- "Detects when Core ML fell back to the CPU": not built. It belongs to Parakeet, and Apple's engines came first (ADR-0005, amendment).

**Surprises**
- macOS knows a function key as a shortcut only when the event says `fn`, as real keyboards do.
- Under load the engine takes over 1.5 s for the last word. A shorter limit once turned "Rename the folder to Holiday Pictures" into "Rename the folder".
- The permission for speech recognition says that Apple gets the sound. We set `requiresOnDeviceRecognition`, but macOS shows that text all the same, on macOS 15 only.
- With the hardened runtime the microphone needs the entitlement `com.apple.security.device.audio-input`: `make-app.sh`.

**Next agent:** `Turn.Timing` holds every number worth tuning. Escape while an open microphone (not the key) listens and no task runs reaches nobody; the key, ⌘D, the button and 15 s of quiet close it.
