# P3-C handoff: speaking and cloud voice

**Built**
- **Replies (F-44):** never (default), important updates (how a task ended, a step that needs an OK, a problem), or everything it says. The newest waits, what matters cuts in, and the person is never talked over.
- **A service**, only at Vercel's AI Gateway and only after a yes of its own (`Preferences.cloudVoice`): `Cloud/Gateway.swift` (text from sound, sound from text, a conversation), `CloudEars`, `CloudMouth`, `Conversation`. Settings > Voice; the bar shows who gets the sound.
- This Mac always listens along: its words are shown, it hears "stop", and its text counts when the service fails, is busy or takes over 3 s. Settings says why.
- **Speech to speech** has one tool, which hands the words to our planner. Its instruction counts only if this Mac heard about the same, with the same "no" and the same grave words; its answer counts for small talk only.

**Proven**
- Tests on answers recorded on 2026-12-26, and live with the user's free key: `VoiceGateTests/withAServiceToo` on the Mac, key up to first action 492 ms with MAI Transcribe 2 and 648 ms with gpt-realtime-2.1 (5 rounds each).
- First sound of a reply: this Mac 145 to 170 ms at the median (target 150), the way through the sound device and back included, also right after a launch; ElevenLabs Flash 2.5 about 420 ms.

**Not proven:** other keys and providers. Nothing here has called OpenAI, ElevenLabs or Google directly.

**Surprises**
- The voice of macOS takes 2 s to load the first time. `SystemSpeaker.warmUp` does that at launch.
- The gateway's free tier takes five sentences a minute from each model. Google's models, Deepgram's and Flux need paid credit.
- WebSockets do not work in Foundation on Linux behind the proxy of our containers; the conversation is tested live on the Mac only.

**Next agent:** an answer with sound is played once it is complete, not as it arrives. Each sentence is a conversation of its own.
