# P3B-E: it sees (begun)

**What the baseline says:** with DeepSeek, what has a name is found nearly always (named 219 of 220, questions 44 of 45). Signs without a name: 42 of 68. So the outline is good enough, and the picture of small signs is not.

**Done, in the app**
- **The sheet of signs** (`SignSheet`, drawn in `SignSheet+Draw.swift`, sent by all four formats): 63 of 68. The runner asks for it after the elements have their numbers. It is made from the picture that is sent anyway, so nothing can be on it that was covered.
- **A word from the page's code** for web controls without name and help (`WebHint`): classes, ID, the last part of a link, only words of a fixed list. Browsers do not show what is inside a button, so the name of a picture in it cannot be had.
- Pictures of minimised windows in the Dock are covered (board #106).

**A switch, off:** `MacDesktop(isSharp: true)` captures at full size and cuts the signs from that. Its cost and its use on Retina are not measured.

**Tried, not better or not finished:** see the results. Number beside the sign: the neighbour's number is read.

**Not done:** front window alone, outline order, a zoom the model can ask for, picture limits per model, "cover instead of withhold" (somebody else reviews that first).
