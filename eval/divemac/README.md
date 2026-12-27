# DiveMac: the measuring stick for real Mac apps

Three layers, from cheap to dear (plan: `plan/PHASE-3B.md`, part D).

| Layer | What | Needs |
|---|---|---|
| 1. `screens/` | Saved screens of real apps: the element list as our driver read it, and the picture at full size. Questions and targets on them are in `items.json` | Nothing but a model |
| 2. actions | One action each, live, with wrong neighbours on purpose | The Mac |
| 3. tasks | Whole tasks, end state read by code: `eval/mac` | The Mac |

**Recording.** `scripts/mac.py <id> record <folder there>` runs `OpenDiveRecorder` on the Mac: it opens each app of `scenes.json`, waits until it is still, and saves what `MacDesktop.observe` gives, together with the picture at the size of the display. All content is made up. Nothing of a person is ever recorded.

**The truth** of an item is never what a model said: a target is the element's own frame, an answer is text that we put there or that stands in the element list.

**Kinds of items.** `named`: the only control with its name. `twin`: several have the name, the row says which. `sign`: a small button with only a sign on it, and for these the names of all small buttons are taken out of the list (`*-blind`, made by `items.py`, not in the repository), so the picture decides. `nameless`: only a help text. `question`: an answer in words.

**Another way to send the same screen:** `variant.py`, one switch at a time. **Noise:** ask the same set twice before believing a difference.

**Layer 2:** `actions.py`. On the Mac: `OpenDiveMacGate act 1 <model>`, or `act:mail` for one page, or `act:mail-3` for one action.
