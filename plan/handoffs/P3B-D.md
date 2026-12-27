# P3B-D: the measuring stick (layers 1 and 2 stand, layer 3 is the old Mac gate)

**Layer 1, saved screens.** 45 screens of real apps at 1280 × 800 are in `eval/divemac/screens` (every picture was looked at, twice). 355 items: 221 named, 16 twins, 5 nameless, 68 signs, 45 questions; 231 on busy screens, 124 on sparse ones, always counted apart. `items.py` makes them, the same input gives the same items. `compare.py` holds ways of sending against each other, paired. `variant.py` makes the ways. Books and Maps were recorded and left out: their pictures belong to others.
16 scenes at 1512 × 982 Retina and 10 at 5K are recorded as well (330 items, 92 signs). They are 17 MB and **not in the repository**: `scripts/mac.py <id> record` makes them again, with `1512x982@2` as last argument of `OpenDiveRecorder`.

**Layer 2, 100 single actions**, `eval/divemac/actions.py`: seven made-up pages with look-alike neighbours, which write down what was really hit. `OpenDiveMacGate act 1 <model>`, `act:mail` for one page. `eval/mac/summary.py` counts a log. Only the drawing page was run (7 of 10, before the sheet).

**Layer 3:** `eval/mac`, seven whole tasks and a spreadsheet. The 40 whole tasks of the plan are **not** built.

**Results:** `eval/results/divemac-2026-12-27.md`.

**Learned while measuring**
- Four runs were thrown away: a box of macOS stood in 34 of 43 pictures; nine old tabs; a page that had not loaded; a screenshot frame that a model had opened itself. The recorder and the gate now end or tidy up at each of these.
- Items can be unfair: "File" is in the menu bar too, a dialog is open that anybody would close first, a row took the words of the sidebar. Look at every miss before believing a number.
- A file of results that is rewritten while a run still appends to it gets a hole of zeros.
- Sybil allows about 10 requests a minute and, it turned out, a certain number a day: at 23:42 UTC on 27 December it said "again in about 21 hours".
- macOS remembers the mode of a virtual display by its serial number.

**Not done:** noise of the set against itself (second runs are queued), other models, the large screens, layer 3.
