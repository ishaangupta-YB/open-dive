# P3B-J: it looks right (ready for review; `tasks.json` says todo only because P2-C is not entered as done)

Logo A and Settings A, as the owner chose. One shape in `Logo`, used by tile, sign, menu bar and pointer. Settings: six pages on the system's own form. Home and History in the main window. Contrast is computed by a test.

- Pictures of all steps and pages, light and dark: `OpenDiveAppTests.*everyStepAndPage`, they land in `pictures/`. Looked at on 2026-12-27. The windows are inactive in them, so switches are grey.
- Keyboard alone: walked with Tab through all six pages on the Mac. The field for instructions caught Tab; repaired and walked again.
- Whole suite with the look (d5602e4): 978 tests, 976 passed.

| Acceptance | Result |
|---|---|
| Chosen from pictures before it was built | Logo A, Settings A, 27 December |
| One silhouette; a test compares tile, glyph and pointer | one shape in `Logo` in the code; `ThemeTests` compares glyph and cursor with the pointer of the tile |
| Never claims that the menu bar icon is visible; everything works without it | Home and setup ask ("Do you see this sign?"); Dock and ⌃Space lead to everything; "Show in menu bar" switches it off |
| Six pages on macOS's own controls, by keyboard alone | walked with Tab through all six |
| Contrast computed, light and dark | `ThemeTests` |

Seen as the installed app with the window active (builds 772 and 781): Home, History, Settings → General. Switches and the chosen row are in our colour. Only in light mode.

**Not done:** a Mac with a notch, Increase Contrast on a real screen.

**Looked at by the watching session on 2026-12-28** (pictures of 0.3.1): accepted but for the cards in light mode. Measured: chosen #F5F4F6 on white, real #F7F7F7, macOS's own. Both are faint; about #EFEDF1 is agreed.

**Tried on the Mac and it does not work:** `listRowBackground` on the rows, also through a `Group` around all sections. macOS draws the cards of a grouped form itself and ignores it (build 808, measured #F7F7F7 as before). Setup draws its own cards and has the new tone since 808. What is left: cards of our own instead of the grouped form, which costs the Mac's own keyboard and spacing behaviour, or leaving it. It needs a Mac to look at.
