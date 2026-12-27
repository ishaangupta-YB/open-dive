# Finder handoff (USABLE line 14)

**What was wrong**
- In a list the name of a file is the *value* of a field without a label, and the row around it has no name. The model saw `TextField "" = "Documents"`, once in the list and once more or less alike in the sidebar, and `Row "" selected`.
- Finder takes everything along that is chosen when one of it is dragged. Nothing said what would travel, and nothing looked afterwards.
- "Done" meant that the screen had changed. At the end the summary was held only against the last step.

**Built**
- `UIElement.entry`: file, folder (each with the folder it is in) or sidebar, from Finder's own `AXURL` and `AXFilename`, in all four views. The outline says so. `Thing.app` is shown as "Thing" and has its real name as its value, which the policy reads. (`AXTree`, `Finder`)
- `drag_element` has `with`: the named ones travel, and what else is chosen is let go of first. Without `with`, files that are selected together travel together; if a folder is among them, it is asked back. Files are not dragged by coordinates. (`Tools.swift`)
- `FileDrag`: right before the button goes down Finder itself is asked what is chosen. More than expected, a target that is a file, or a folder dropped on itself is refused. Afterwards the disk is asked, and the drag ends when the window shows it too.
- `FileMoves`: where every file that we moved is now, by its number on the disk (`fsgetpath`), so also after its folder was renamed or moved, or after ⌘Z. It opens no folder, so macOS has nothing to ask. Also for ⌘C and ⌥⌘V.
- `Snapshot.moves` lists it for the model, in the screen part. Before a task with moved files ends, the runner sends the finish back once for every state of the files: compare. (`Ledger.question`)
- A drop on the sidebar is asked about, also with the default `important`: AirDrop and iCloud stand there too.

**Why dragging and not cut and paste:** ⌘C replaces what the person had on the clipboard, and it takes four steps per folder. It stays possible, for a folder that is not on the screen. A drag needs no question for every file; what replaces a file is still Finder's own question, and "Replace" is judged like any such button.


## Numbers
DeepSeek V4.1 Flash (`vercel:deepseek/deepseek-v4.1-flash-1214`), macOS 26.6 on the rented Mac, `gate sortlist,sorticons`. Ten files of four kinds, folders called Documents and Downloads, names that are alike, a folder that must stay. The judge reads the disk. At most $0.08 a run.

**10 of 10 in a row in both views was not reached.**

| | List | Icons | Wrongly claimed success |
|---|---|---|---|
| 644b0c4, counted from zero | 7 of 7 | 6 of 7 | 0 |
| 0e7e477, counted from zero (the last product code) | 3 of 4 | 4 of 4 | 0 |
| Both | 10 of 11 | 10 of 11 | 0 of 22 |
| Before, while faults were being mended | 12 of 18 | 12 of 16 (one of them changed to the list first) | **1 of 34** |

- The longest row: 13 runs, on 644b0c4. The two failures since then both ended at the $0.08: once two files were left (it copied and pasted), once all files were in place and it went on checking.
- The one wrong "done": it dragged by coordinates, was off by a row, and put notes.txt among the downloads. Mended by refusing such drags and by the lines "look closely".
- Not counted: 3 rounds in which somebody took the mouse or their input could not be seen; and rounds 5 to 10 of the last series, 12 runs, because the $3.00 budget of the Vercel team was used up in the middle of round 5 (11 of them never got an answer). One round under a question box of macOS is counted as failed above, among the earlier ones.
- What a run costs is mostly luck with the provider's cache: $0.01 to $0.08 for the same steps. `screenTokens: 30_000` made a late miss cheaper.

**Proven:** `scripts/test.sh` passes. On the Mac on 0e7e477, 18 tests of `FinderTests|MenuTests` pass, and the three planted faults in `Tests/OpenDiveMacTests/Mutations` are caught. On Linux four planted faults were caught (no question at the end, what is chosen goes along, the sidebar as easy as a folder, moves of an earlier task).

## Not proven
- 10 of 10, see above. To go on: raise the Vercel budget, then `scripts/mac.py <id> gate sortlist,sorticons 10 vercel:deepseek/deepseek-v4.1-flash-1214`.
- Any other model. Claude Haiku 5.5, which had 5 of 7, was not run again.
- Columns and gallery with a real model. The driver's tests cover their names, and dragging in columns.
- Lists longer than the window, files on another disk (Finder copies there), iCloud, aliases.
- `ListenerTests.lettingGoClosesTheMicrophoneBeforeTheLastWordIsThere` fails now and then on Linux, also before any change of mine.

## What will bite you
- Finder says that a file arrived on the disk after 60 ms and in its window after 420 to 560.
- A click on one of several chosen files lets go of the others late or not at all. `AXSelectedRows` and `AXSelectedChildren` can be set, and are exact in every view.
- ⇧⌘N and ⌥⌘V sent as keys are ignored now and then in a folder that has just been opened. Pressing the menu entry works. Why is not known.
- Now and then a row in a list has no `AXURL` for many seconds. Seen twice, never made to happen; the address is then taken from its neighbours if the disk knows the file.
- ⌥⌘V moves into the folder that is open, not into one that is selected.
- Files that were left selected by an earlier step travel along with a drag of one of them. The list of moves shows it afterwards.
