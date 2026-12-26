# Review of phase 3, 2026-12-26

By another agent, which had not written any of it, at 9747b8a, in a copy of its own on Linux. Mac-only code was read, not run. It wrote 14 small tests to prove its points, and all 14 failed. They are now `Tests/OpenDiveVoiceTests/VoiceReviewTests.swift` and `Tests/OpenDiveSessionTests/VoiceReviewTests.swift`, and pass.

| # | Found | Now |
|---|---|---|
| 1 | A second sentence right after the first was lost, or a tap cancelled the first | Every sentence waits for its last word by itself (`Listener.Pending`); the key opens a new microphone meanwhile |
| 2 | A yes to a service, taken back, did not count for the sentence that was already waited for; the bar could hide who gets the sound | Asked again before connecting, before sending and ten times a second; the bar follows |
| 3 | "Stop" in the next sentence waited up to 3 s for the service | The next sentence is heard at once, and this Mac's last word is acted on too |
| 4 | A model's words counted when this Mac had heard nothing, or the opposite; its answer could replace an order | Without this Mac's words there are none; "no" and words such as "delete" have to be in both; an answer counts for small talk only |
| 5 | Taking the key turned a video's words into an order | The sentence begins anew |
| 6 | Speakers in the headphone socket counted as headphones | No exception any more; no answer means "somebody plays" |
| 7 | Locking the Mac could wait 5 s behind another sentence | Waits for nothing |
| 8 | An answer with sound talked over a held key | It stays text |
| 9 | Words said before the key came up could vanish | As 1 |
| 10 | A model that hangs kept a tapped microphone open | Closes after a minute and says so |
| 11 | A video during a hang of the sound system was not marked | It is |
| 12 | Smaller: no echo cancellation after a tap; the small bar did not show who gets the sound; "stays here" was said with a service still chosen; a late cancel could silence the next reply | All changed |

**Left as it is:** after a tap, Escape closes the microphone only when the bar has the keyboard. To take Escape from every other app for that long would be worse; the key, ⌘D, the button and 15 s of quiet close it.

**Not reviewed by anybody else:** the repairs themselves, `eval/voice`, and the behaviour on a Mac.
