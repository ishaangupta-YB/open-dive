# P3-B handoff: conversation

**Built**
- **Other sound (S-23).** `Turn.others`: while another app plays, or for 0.6 s after, or when nobody knows, a sentence heard without the key is no instruction. "Stop" and "wait" still act. The held key always counts, and the bar says that something else plays. On top of it the voice processing of macOS takes out the echo, and gives way when it refuses or is silent. While we speak nothing is heard; taking the key silences us.
- **Before the end (F-08).** `Speech.swift`, `EarlyStart`: "open Notes and …" opens Notes after three reports that agree and once the sentence has gone on. A task of its own (`Job.isEarly`) through the same gate, with no model behind it and no question. The whole sentence follows, with a note of what was done.
- **Corrections.** "No, the second one" goes to the running task as a correction. Reaching for the key pauses the agent, and saying nothing lets it go on.
- **Dictation (F-35).** "Type …" and "dictate …" write where the caret is, without a model. For everything else the model is told that it was spoken, that names may be misspelt and that what follows "write" is text.

**Proven**
- Through the real microphone code, with the worst echo there can be: 50 orders from another app, 54 sentences understood, **0 carried out**; 50 sentences of our own voice, **0**; both again after the review. With echo cancellation it understood 0 of 15.
- The gate, `VoiceGateTests`: end of speech to first action **126 ms** at the median with the key (12 rounds, worst 145), 303 ms **before** the end for "Open Notes and write a shopping list", 1166 ms after a tap (0.8 s of it is the pause). The desktop was a pretended one, so opening the app itself is not in it.

**Not proven:** a room, real loudspeakers, a television. An open microphone obeys whoever is near: that is why the key is the default. First action where a model has to decide: the model's own 1 to 2 s come on top.

**Not built:** S-25, a check of who speaks. It is optional, needs a model for voices, and voiceprints are biometric data. A wake word. F-52, a snap: a false one would end a sentence early.

**Next agent:** all headphones count as a loudspeaker, because macOS does not say what hangs on a socket. `kAudioStreamPropertyTerminalType` may help on a real Mac; the virtual one says "spkr".
