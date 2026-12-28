# P3B-H handoff: what may begin while somebody speaks

**Built** (earlier commits): repair words drop all early work; the next step waits while they speak during a task; added words do not cancel; a log of times per sentence without content (`TimesTests`). **Now:** 300 sentences (`eval/voice/sentences.py`), the bench keeps the words as they arrived (`PARTIALS=1`), `partials.json`, `EarlyTests`.

| Acceptance | Result |
|---|---|
| No click, key, scroll or address before the final words | holds: early there is only `NoModel` and "open app" (`VoiceTests`) |
| A repair word anywhere drops all early work | yes |
| Speech during a task holds the next step; added words do not cancel | yes |
| Times per sentence, no content | yes |
| Drafts: shadow mode, live only if it pays | **not built, because it cannot pay:** all words are there 15 ms before the end is confirmed (median); 1 of 281 drafts usable. ADR-0012, last part |
| Unwanted early steps at most 1% on ordinary sentences | 0 of 200 |
| At most 3% on hard ones | **not reached: 21 of 100.** Each was taken back after the app's name had stood. What happens then: the app is in front, nothing else |
| Early sending is a switch, off | there is nothing that sends early, so no switch |

**For the owner to decide:** keep opening apps early (0.5 s sooner, and an app in front that nobody wanted when they change their mind), or not. Recommended: keep.

**Not proven:** voices of macOS are no people. They speak evenly, never stammer, and let nothing stand between the last word and the end.
