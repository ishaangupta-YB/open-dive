# Make it usable

What the user met on their MacBook with test build 81df99a, 2026-12-26. Their verdict: not usable; voice "never worked for once". Typing worked. This comes before every other phase. Tick a line with its commit.

**Owners:** **A** = the session on `claude/practical-davinci-2w9vg1` (windows, overlay, voice on the Mac, scripts). **B** = the session on `claude/beautiful-cray-9l26jd` (Core policy and runner, Models, Session). **C** = the Finder session. Nobody edits files of another owner; ask with a message.

| | What they said | Cause, where known | Owner | Done when |
|---|---|---|---|---|
| 1 | No Dock icon, not in ⌘Tab, "I can't even see whether this app is running" | `LSUIElement` and `.accessory`, on purpose. Wrong | A | A normal app: Dock, ⌘Tab, a menu of its own. Clicking the Dock icon opens a window. The bar still never takes the focus from the app that is worked on |
| 2 | No icon in the menu bar | Not known. A full menu bar hides new items behind the notch, or the picture is not drawn | A | Seen in a screenshot of the installed app, light and dark. The state shows in it |
| 3 | ⌥Space does nothing. Wants **fn**, as Wispr Flow | Other apps like that shortcut too | A | `Preferences.talkKey`, `globe` by default: hold fn, speak, let go; a tap listens for one sentence. Keycode 63 and `flagsChanged`; arrow and function keys carry the same flag and are no fn. Another key while fn is down cancels. Says in words when macOS uses the key itself (System Settings > Keyboard > "Press 🌐 key to") or another dictation app is running. Right ⌥, right ⌘ and a shortcut of their own as choices |
| 4 | "Another app is playing sound" all the time, and it is not true | `Loudspeaker.look` asks whether an app has its output *running*. Browsers and dictation apps keep it running in silence | A | **Never throws away what a person says after they pressed a key or the microphone, held or tapped.** For the microphone that stays open: echo cancellation decides, and that message goes. Test with an app that holds its output open in silence. S-23 stays measured for the open microphone |
| 5 | "Voice never worked for once" | 3 and 4 together, perhaps more | A | The installed app, started from Finder, does ten spoken orders in a row through BlackHole with a real model, with silent output running in another app |
| 6 | The bar is far too large while speaking | | A | `voiceLook`: `small` by default, a small soft (neumorphic) sign with the logo: listening (moves with the voice), thinking, working, done, needs you. No text field, no transcript. A click opens the bar. `bar` and `hidden` as choices. A question always shows |
| 7 | No animations, "looks so ugly" | | A | Opening, closing, growing and changing state with soft springs, 60 fps, still with Reduce Motion. A film of each looked at |
| 8 | Text beside the pointer covers things | `OverlayLayout` puts the reply near the cursor | A | `replyPlace`: a card in the lower right corner by default, or left, or hidden. Marks that point at something stay where they point |
| 9 | Asks at every step, even while searching in Chrome | Models of `strict` trust (DeepSeek, Qwen, Gemma) ask before every "Next" or unnamed button, and never offer "Always Allow" | B rules, A windows | `Preferences.approvals`: `important` by default, `everything`, `never` ("Autonomous"). "Always Allow" becomes "Always Allow in This Session" and is offered whenever `mayRemember`. Settings and the bar's menu show the three; `never` still needs Touch ID once |
| 10 | The agent has to keep context, memory and cache, survive errors, and never loop | | B | See the list below |
| 11 | A Permissions page | | A | Settings > Permissions: each permission, why, whether it is given (live), and a button to the right pane. Accessibility, Screen Recording, Microphone, Speech where needed |
| 12 | Versions, and never two of the same | | A | One `VERSION` file and a build number that only grows. Two different builds can never carry the same version: the script refuses. Starting a second copy brings the first to the front, or a newer one replaces it. Other copies on the Mac are named, with an offer to move them to the Trash |
| 13 | An About page | | A | Name, logo, version, build, commit. "Developed by ishaangupta1201", with a link to https://www.linkedin.com/in/ishaangupta1201 |
| 14 | Sorting in Finder | rows in Finder's list have no names in the outline (`plan/README.md`) | C | 10 of 10 on the Mac, and never "done" when it is not |

## What became of it (A)

Seen in the installed app, started from Finder on the rented Mac (macOS 27), unless it says otherwise.

- [x] **1** (c3ec411, 7d1a9de): in the Dock and in ⌘Tab, with menus of its own. A window opens at the start and by a click in the Dock; it says that the app runs, how to speak and type, and what is missing. It makes room when a task begins.
- [x] **2** (c3ec411): the picture was a thin outline, and macOS puts new items to the far left, where the notch hides them first. Now a filled tile, asking for the far right. If it has no room, the window says so. **Not seen on a Mac with a notch.**
- [x] **3** (4df176f, dfd7b91 and the commit "only the key itself says that fn is down"): fn, right ⌥, right ⌘ or a shortcut. macOS can hand out a key listener that hears nothing, so the state of the key is asked for as well. **Pressed by a program only; a real fn key is the user's to try.**
- [x] **4** (4e9021d): nothing said after a press is thrown away. See `handoffs/P3-B.md`, also for what was wrong in our own measurements.
- [x] **5**: ten orders in a row by voice, in the installed app started from Finder with its own permissions, held and tapped, a silent program holding the sound output open, DeepSeek V4.1 Flash at Vercel: ten of ten, no question. Single apps opened after 0.3 to 2 s; a sum in Calculator took 11 s, a search in Chrome 14 to 25 s, a new TextEdit document with words in it 8 s, Safari to a page 7 to 12 s, and "stop" in the middle of a poem ended it. The runs before showed two things that are repaired: a question before Return in Calculator, whose key for a wrong digit is called "Delete" (policy, `EverydayTests`), and "open that" while another app was still opening (5878465). Again on the released file of 0.2.2, installed from the image, with the same model at Sandbase (Vercel's budget was used up): ten of ten, but slower, 42 s for the sum and 46 s for the search. On 0.2.1 it had been nine: Safari's address field could not be clicked (113d2c9). **The voice was the Mac's own, through a loopback: no real microphone, no room.**
- [x] **6** (c3ec411, c3485cb), **7** (same, fc6b780): filmed and looked at. **8** (c3ec411, 42501a4): only the newest words, and out of the way of the agent's pointer.
- [x] **9** (windows: c3ec411), **11**, **13** (c3ec411, eae6d83).
- [x] **12** (d7b73b4): an older copy steps aside, a newer one takes over, the same build from another place steps aside; tried with the real app. `make-dmg.sh` refuses a version twice.

Found on the way, by using the app instead of testing its parts:

- **The model was blind.** From the moment our pointer showed, its picture was plain grey: what covers private windows covered our own overlay, which is as large as the screen. True for every build before 0.2.0 (5d627c4, 431b01c).
- **Chrome's address bar** did not take our text for typed, so Return did nothing (ec4b8a3).
- **Google's own search field** still asked before Return (9e0183d).
- **After an update** macOS asks for the Keychain password. The app waited for that before it opened anything, and would have asked for every request to a model (258e2d9).

## 10, in detail (B)
- [x] A request that is too long is sent again with fewer old screens, instead of ending the task (441982c)
- [x] A look at the screen that fails once is tried again; only a lost permission ends the task at once
- [x] The same step again and again is noticed, also while the screen changes by itself: the model hears of it after 5 rounds, and the task ends after 20 turns
- [x] The model that helps out also takes over when the first provider fails for good
- [x] The cache is measured live, not assumed. Ten turns, 2026-12-26: DeepSeek V4.1 Flash at Vercel 73 to 91% from turn 2 (one miss in nine, probably another machine behind the gateway), Claude Haiku 5.5 at OpenRouter 75 to 91%, no miss. `CACHE_MODEL=<spec>` runs `CacheTests`
- [x] What was said and done in earlier tasks is kept: the last 8 instead of 5, and twice as much of how each ended

**The rules of line 9 are done** (2732df6, ADR-0006). Left there: the windows.

## The end
A merges B and C, runs everything on Linux and the Mac, installs the app from the `.dmg` like a user, and tries every line of the table there. Then the `.dmg` goes to GitHub.
