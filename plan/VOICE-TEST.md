> For 0.2.2 and no longer needed: `LOOK-FIRST.md` has its points for the current version.

# Try 0.2.2 on a real Mac: ten minutes

For the user, on their own MacBook. A rented Mac has no fn key, no microphone, no room, no loudspeaker and no notch, so only this can prove the points below. Nothing here sends, pays or deletes anything.

**Before:** quit Open Dive if it runs. Open the `.dmg`, drag Open Dive over the old one, start it. After an update macOS asks once for the Keychain: enter the password of the Mac and choose **Always Allow**. Quit Wispr Flow for this test, since it listens to fn as well, or choose another key in Settings > Voice.

| # | Do | Should happen |
|---|---|---|
| 1 | Start it | A window opens. It is in the Dock, in ⌘Tab, and a small tile with an arrow is in the menu bar. If the menu bar is full, the window says so |
| 2 | Hold **fn**, say "Open Notes", let go | A small round sign at the top moves with your voice, then says Thinking, Working, Done. Notes opens within a second |
| 3 | Hold fn, say slowly "Open Notes and write a shopping list" | Notes opens before you have finished |
| 4 | Tap fn, say "Open the Calculator", wait | It listens for one sentence and closes by itself, also with a browser or music running |
| 5 | Start a longer task. Hold fn and say "stop" | It stops at once, before you let go |
| 6 | Say or type "Search for ishaangupta1201 in Chrome" | It finishes without a question. What it says stands in the lower right corner |
| 7 | Click the small sign while it works | It opens into the whole bar |
| 8 | Settings > Voice > After a tap: "Listen until I turn it off". Tap fn. Play a video from the loudspeaker in which people talk, for two minutes | It does nothing with what the video says |
| 9 | Hold fn and lock the screen. Unlock | No orange dot, and nothing was done |
| 10 | Settings > Permissions, Approvals, About | Every switch shows its real state; three ways of asking; version 0.2.2 and no other copy |
| 11 | Say "Open the Calculator and work out eighteen times twenty four" | 432 stands in Calculator, and nothing asked for your OK |
| 12 | Make a folder with a few **copies** of files, open it in Finder, and type: "Sort the files in this window into folders: Images, Documents, Tables" | It makes the folders and moves the files. Nothing is deleted; ⌘Z in Finder takes it back |

A screenshot and the number of the row are enough. The pointer, the card in the corner and the question before a risky step do not appear in screenshots, on purpose: the model must not see them either.
