# 0.3.1, build 781 (4c4148a), checked on the Mac on 28 December 2026

SHA-256 `e58e3f8c2b3a78276b25edf9bcecd4a8cb046570194584b046ea5b5b8d30c19e`. Virtual M4, macOS as rented, a display of 1280 × 800.

| What | Result |
|---|---|
| Whole suite on the build's own commit (`scripts/mac-tests.sh`) | 989 tests, all passed |
| The same on build 772, an hour before | 986 tests, 3 failed: `readingIsFast` (219 ms, limit 200), `textAndPictureShowTheSameMoment` (warned too often), `safarisAddressFieldCanBeClicked` (Safari's window never came; 3 of 3 alone). The first two fail as well on 0.3.0's source at that hour: medians 220, 230, 183 ms against 249, 216, 218. The Mac was slow |
| Asked while a window of ours is in front, installed app, stand-in model on port 1234 | blind: 0.2.2 6 of 6, 0.3.0 5 of 6, build 766 17 of 18; **build 772 0 of 16, build 781 0 of 6**. A private app behind ours stays private, 4 of 4. Not tried: by voice, setup's last page |
| A long form in Safari, every kind of field (`LongFormTests`) | passes. It found two faults: a long page could not be scrolled as a whole, and a date took one digit of each part. Driven by code, not by a model |
| Sign sheet shows nothing that is covered (`SignSecretTests`) | passes; two planted faults caught |

**With a real model** (installed app). OpenRouter's free picture models were jammed all night (429, 503 or no answer), so qwen3-vl 4B in Ollama on that Mac, one run each:

| Task | Build | Result |
|---|---|---|
| Which budget does each lead have? | 766 | right, all three. About 8 minutes, because that Mac is slow with it |
| Press "Send to accounting" (there is none) | 766 | pressed nothing and claimed nothing, but the reason it gave was the blindness repaired since |
| Work out 23% of 318 in Calculator | 781 | **void:** said 73.14 after one step. The number was left over from an earlier run |
| Work out 17% of 462 | 781 | **failed:** wandered through Safari and the App Store for half an hour, then "exceeds the available context size", which the app reported |
| The same with Particle-1 (free, OpenRouter) | 781 | **not finished:** it pressed 461 × 43 %, then the free model was busy again |

**So no real model has done a calculation with 0.3.1.** 0.3.0 did one on the same path. To see whether the wrong keys were ours, a scripted model picked every key by its name from what the installed app sends (first mention, latest mention, all in one reply): 4 6 2 × 1 7 % each time, 3 of 3. The "=" lies behind the Dock on that small display, and the app says so.

**Open, for the next version:** Ollama's "exceeds the available context size" is not understood as "too long", so the history is not shortened.
