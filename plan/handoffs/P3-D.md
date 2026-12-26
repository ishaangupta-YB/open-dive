# P3-D handoff: the voice bake-off

*The plan still says "todo", because this task may only begin when P3-A is done, and that waits for a real Mac.*

**Built:** `eval/voice` (`OpenDiveVoiceBench`): 40 commands, any voices of macOS, clean or with four people talking in the background, every engine through the same `Transcriber`. Code compares the words; engines are compared in pairs with resampling.

**Proven:** a first run over nine engines, `eval/results/voice-2026-12-26.md`. Provisional winner in ADR-0005: Apple's engine on the Mac, MAI Transcribe 2 where somebody chooses a service.

**Not done, and why:** the protocol asks for ten people with accents, two physical Macs, other models running beside it and five runs. We have computer voices, one virtual Mac and one run. Parakeet and other local models were not tried.

**Next agent:** run `eval/voice/speak.sh` on a real Mac, or put recordings of people named `<name>-<number>.wav` (16 kHz) into one folder. `SpeechTranscriber` will be used there by itself.
