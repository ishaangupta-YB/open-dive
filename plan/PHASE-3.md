# Phase 3, end to end

The working list of whoever builds the voice. Tick a step with its commit as soon as it is tested and pushed. The measure is `tasks.json` with F-06, F-08, F-30, F-35, F-44, F-45, F-52 and S-23 to S-25; the order is ours. Where code or evidence says otherwise, follow it and write down why.

The user, 2026-12-26: "continue with the voice build perfectly and start with phase 3 as well making sure it's done end to end with proper testing. make no mistakes".

## Steps
- [x] **1. Hold to talk, the default** (P3-A; F-45, S-24, ADR-0005). A global key: hold, speak, let go, and it acts. A pause in speech ends nothing. The microphone also closes when the key-up is lost, the Mac sleeps or locks, or somebody holds it for two minutes. The open microphone stays as a choice, with its indicator, mute and end by itself.
- [x] **2. Echo and other voices** (P3-B; F-30, S-23). Voice processing of macOS for the open microphone, with a way back. While another app plays sound through the speakers, an open microphone obeys nothing but "stop" and "wait".
- [x] **3. Before the end, and corrections** (P3-B; F-08, F-35). An app is opened while the person still speaks, after three partials that agree, through the same gate. "No, the second one" changes the next action. What is dictated is written and not obeyed.
- [x] **4. Speaking and cloud voice** (P3-C; F-44). Replies: off, key updates, full. Cloud voice by choice and with a consent of its own, since then sound leaves the Mac.
- [ ] **5. Bake-off** (P3-D). The harness exists in `eval/voice/`; the real-Mac bake-off has not run. A winner from a virtual Mac is provisional.
- [x] **6. Measure and review.** The gate both ways (key and pause), full runs on Linux and the Mac, planted faults for every new safety rule, pictures in light and dark, a review by somebody else, then board #96 and #97.

## Only the user can settle, on a real Mac
A real microphone, echo in a room, headsets, the questions of macOS for microphone and speech, latency on real hardware. They get a build and a checklist of ten minutes. Until they answer, these are **not proven**, and no task with one of them in its acceptance is `done`.

## Rules that stay
- A spoken yes approves nothing that needs a click. `neverAsks` stays off in every test but its own.
- Name provider and model with each result. No real mail, payments or files in tests.
- One step, its tests, one commit, one push.

## Log
All on `mac-max`, a virtual M4 with macOS 26.6. A sound device that plays into its own microphone (BlackHole) stands in for a microphone: a perfect voice (`say`, Samantha), no room, no distance. Engine: `DictationTranscriber`, because `SpeechTranscriber` does not exist on a virtual Mac. `scripts/mac.py <id> ears`, then `hear LoopbackTests`.

- **Step 1.** Key down to open microphone 165 ms (median of 20, four runs). Key up to instruction **111 to 119 ms** in three runs, 354 ms in the first, right after a build, when some sentences took over 1.5 s. Then the end of a sentence was missing, and it was carried out all the same: now it waits 5 s and does nothing with half a sentence (`cutOff`). 18 or 19 of 20 sentences right to the word ("Ann" becomes "Anne"). The key works over another app and types nothing there; 13 to 15 ms until a key-up arrives. A lost key-up, sleep, lock, Escape and two minutes all close the microphone.
- A tap listens for one sentence, for people who cannot hold a key: 810 ms after the last sound (0.8 s of it is the pause).
- **Step 2.** macOS says which app plays sound (`Loudspeaker`). While another one does, an open microphone obeys nothing but "stop" and "wait"; with the key held everything counts, and the bar says that something else plays. 50 orders from another app: 53 sentences understood, **0 carried out**. 50 sentences of our own voice: **0**. With the voice processing of macOS on top it understood 0 of 15. That took a peak of 0.70 down to 0.0095.
- What stays open: a television or a person in the room is no app of this Mac, and an open microphone obeys them. That is why the key is the default. Bluetooth headphones count as a loudspeaker, because macOS does not say what they are.
- **Step 3.** "Open Notes and write a shopping list": Notes is opened 312 ms before the sentence is over (median of 12). Corrections and dictation: tests on Linux.
- **Step 4.** Everything works with the user's free key at Vercel. Numbers in `plan/handoffs/P3-C.md`. F-52 in the spec is a snap of the fingers and not cloud voice; it is not built.
- **Step 5.** `eval/results/voice-2026-12-26.md`.
- **The gate:** end of speech to first action 126 ms with the key, 1166 ms after a tap, target 700 at the median. 0 self-triggered actions in 100, measured twice.
- **Review:** 14 findings, all repaired (`plan/handoffs/P3-review.md`). 34 planted faults, all caught.
- On the way: Swift 6.4 kept stale objects when a type inside a type grew, which crashed tests on both machines. `Package.swift` prevents it.
- **Last full runs:** Linux 636 tests, all passed. Mac 828, of which 827 passed; the last (`pointsCountFromTheTopLeft`) had a Finder window over it and passes alone. After that only the two repairs below were made, with their own tests and the settings and key tests.
- **The finished app**, installed and started like any other on that Mac: macOS asked for the microphone with our text, the key opened the bar, and "Open Notes and write a shopping list" stood there while it was spoken. It went no further, because that app has neither a key nor Accessibility there. Watching it showed two things that are repaired: an early start that failed cut the person off, and macOS asked in the middle of the first sentence instead of when voice is turned on.
- **Board #96 and #97** did not come up again in four full runs. They stay open, still unexplained.

**What is missing before phase 3 is done:** `plan/VOICE-TEST.md`, by the user on a real Mac. P3-A and P3-B wait for that, P3-D for two Macs and voices of people.
- **Corrected on 2026-12-26:** S-23 with echo cancellation was never measured (see `handoffs/P3-B.md`). The user's first test failed on it, on ⌥Space and on a grey picture for the model; `USABLE.md` has what became of that.
