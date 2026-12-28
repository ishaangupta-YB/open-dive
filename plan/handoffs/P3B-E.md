# P3B-E: it sees (begun)

**What the baseline says:** with DeepSeek, what has a name is found nearly always (named 219 of 220, questions 44 of 45). Signs without a name: 42 of 68. So the outline is good enough, and the picture of small signs is not.

**Done, in the app**
- **The sheet of signs** (`SignSheet`, drawn in `SignSheet+Draw.swift`, sent by all four formats): 63 of 68. The runner asks for it after the elements have their numbers. It is made from the picture that is sent anyway, so nothing can be on it that was covered.
- **A word from the page's code** for web controls without name and help (`WebHint`): classes, ID, the last part of a link, only words of a fixed list. Browsers do not show what is inside a button, so the name of a picture in it cannot be had.
- Pictures of minimised windows in the Dock are covered (board #106).

**A switch, off:** `MacDesktop(isSharp: true)` captures at full size and cuts the signs from that. Its cost on a 2x display, median per look: 1512 × 982 points: 80 → 99, 94 → 96, 46 → 85, 97 → 86, 100 → 94 ms; 2560 × 1440: 87 → 114, 82 → 109, 42 → 138, 147 → 152, 95 → 115 ms (five apps, recorder with `times`). Whether it helps is not measured.

**What is covered in the picture is covered on the sheet:** `SignSecretTests`, two tests, live. Signs lie over a password field and over a private window, with the normal and the full-size picture, and also with macOS's own hiding off. Passed on the Mac (fb246a4). With a planted fault, a full-size picture taken before the covering, both fail on 4 of 4 looks.

**Tried, not better or not finished:** see the results. Number beside the sign: the neighbour's number is read.

**Not done:** front window alone, outline order, a zoom the model can ask for, picture limits per model, "cover instead of withhold" (somebody else reviews that first).

## Added on 28 December
- **Pictures in Chrome:** `SightTests`. macOS gives the first one late while Chrome draws. A look waits up to 3 s (not after two in vain, and anew for every task), the capture stays for 10 s between looks. 7 of 30 → 22 of 30 on the rented Mac. `gaps` in `AXTree.Tree` says why a reading was not whole.
- **Scrolled out of a box inside a page** is not listed: `hideScrolledOut`. A password field there stays known and covered.
- **Long pages** are scrolled where they can be seen: `Snapshot.scrollPlace`.
- The sheet's real test is still to come: `eval/divemac/fresh/README.md`.
