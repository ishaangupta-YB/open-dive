# Phase 3, end to end

The working list of whoever builds the voice. Tick a step with its commit as soon as it is tested and pushed. The measure is `tasks.json` with F-06, F-08, F-30, F-35, F-44, F-45, F-52 and S-23 to S-25; the order is ours. Where code or evidence says otherwise, follow it and write down why.

The user, 2026-12-26: "continue with the voice build perfectly and start with phase 3 as well making sure it's done end to end with proper testing. make no mistakes".

## Steps
- [ ] **1. Hold to talk, the default** (P3-A; F-45, S-24, ADR-0005). A global key: hold, speak, let go, and it acts. A pause in speech ends nothing. The microphone also closes when the key-up is lost, the Mac sleeps or locks, or somebody holds it for two minutes. The open microphone stays as a choice, with its indicator, mute and end by itself.
- [ ] **2. Echo and other voices** (P3-B; F-30, S-23). Voice processing of macOS for the open microphone, with a way back. While another app plays sound through the speakers, an open microphone obeys nothing but "stop" and "wait".
- [ ] **3. Before the end, and corrections** (P3-B; F-08, F-35). An app is opened while the person still speaks, after three partials that agree, through the same gate. "No, the second one" changes the next action. What is dictated is written and not obeyed.
- [ ] **4. Speaking and cloud voice** (P3-C; F-44, F-52). Replies: off, key updates, full. Cloud voice by choice and with a consent of its own, since then sound leaves the Mac.
- [ ] **5. Bake-off** (P3-D). A harness in `eval/voice/` after `research/notes/06`. A winner from a virtual Mac is provisional.
- [ ] **6. Measure and review.** The gate both ways (key and pause), full runs on Linux and the Mac, planted faults for every new safety rule, pictures in light and dark, a review by somebody else, then board #96 and #97.

## Only the user can settle, on a real Mac
A real microphone, echo in a room, headsets, the questions of macOS for microphone and speech, latency on real hardware. They get a build and a checklist of ten minutes. Until they answer, these are **not proven**, and no task with one of them in its acceptance is `done`.

## Rules that stay
- A spoken yes approves nothing that needs a click. `neverAsks` stays off in every test but its own.
- Name provider and model with each result. No real mail, payments or files in tests.
- One step, its tests, one commit, one push.

## Log
