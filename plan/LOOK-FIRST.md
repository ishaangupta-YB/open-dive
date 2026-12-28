# Look first: checks on your own Mac

**For version 0.3.1, build 781** (Home shows the number). If you still have 0.3.0: with one of Open Dive's own windows in front it mostly sees nothing, so click into the app you mean before you ask. 0.3.1 repairs that.

Part 0 first, then the others in any order, about 40 minutes. Nobody but you can do them: the rented Mac has no notch, no microphone and not your voice. Nothing here changes a setting unless it says so. Write the answers under each part, or tell them to Claude. Please leave out names, addresses and anything private.

## 0. Five minutes with the new version
1. Open Open Dive, leave its Home window in front, press ⌃Space and ask something about the page or app behind it. **Did it see it?** yes / no
2. Look through Settings and Home. **Do you like the new look?** ______ **Anything hard to read, in light or dark?** ______
3. Let it do one thing with several steps, for example: `Open Calculator and work out 17% of 462`. (It is 78.54.) **Right?** yes / no. No real model has done this with 0.3.1 on our side: the free ones were not to be had that night.

4. **Does it see Chrome?** (one minute, from version 0.3.3 on) Open Chrome with a page you use every day. Ask five things about it, one after the other, such as `What is this page about?` Then open Settings → Advanced. **What stands at "Looks with a picture"?** ____ of ____. Do the same in Safari: ____ of ____. On our rented Mac Chrome held the pictures back for seconds; nobody has measured a real one.

## 1. The icon in the menu bar (10 minutes)
1. Apple menu  → About This Mac. **Which macOS?** ______ **Which Mac?** ______
2. Open Open Dive. Look at the top right for its icon, a small arrow. Home and setup show it and ask the same. **There?** yes / no. If yes, go to part 2.
3. Only on macOS 27: click the small arrow at the left end of the icons. **Is it among the hidden ones?** yes / no
4. System Settings → Menu Bar. Find Open Dive in the list. **How often is it there?** ____ **Is its switch on?** yes / no. If it is off, switch it on. **Is the icon there now?** yes / no
5. Quit three other apps that have an icon at the top right. Quit Open Dive (⌘Q) and open it again. **There now?** yes / no. If yes, there was no room beside the notch.
6. Still nothing? Open Terminal, paste this line and press Return. It only reads:
   `defaults read group.com.apple.controlcenter trackedApplications | grep -i -B 3 -A 3 opendive`
   **What does it print?** (Nothing and an error are answers too. We have not tried this line on a real Mac with the problem.)
7. In Finder → Applications, **is there more than one Open Dive?** yes / no

## 2. How it hears you (2 minutes)
1. Open Dive → Settings → Voice. Switch on "Let me speak".
2. Under "Who understands you" stands a line that begins with "On this Mac:". **What does it say?** ______________
3. System Settings → General → Language & Region. **The first language in the list?** ______________
4. Back in Settings → Voice, set "Answer aloud" to "Important updates". Under "Which voice" choose one after the other; each says a sentence. **Which do you like?** ______ If it says that only small voices are there: they are free to download, and the button beside it leads there.

## 3. A question answered in text (5 minutes)
1. Open a web page with some text, for example a news article.
2. Press ⌃Space and type: `What does this page say? Give me the main points as a list.`
3. **Did the answer grow without changing what stood there?** yes / no **Was it easy to read?** yes / no
4. Leave it for a minute. **Is it still there?** yes / no. Copy it with the button and paste it into Notes. **Complete?** yes / no
5. If it was not good, press ⌘⇧5, record it once more, and keep the film. We ask before anybody looks at it.

## 4. Your voice, 48 sentences (10 minutes, and 10 for the Mac alone)
1. In the folder of Open Dive, open `eval/voice/record.html` in **Chrome** (right-click → Open With). It asks for the microphone. The page has no way to connect to anything, so nothing is sent.
2. Put in a few names of your own apps, people and files, or leave the made-up ones. Then hold the space bar, read, let go, 48 times.
3. It saves `open-dive-voice.zip` in Downloads. Unpack it.
4. In Terminal, in the folder of Open Dive (this needs Xcode): `swift run OpenDiveVoiceBench ~/Downloads/open-dive-voice mac,mac:names,mac:india`
5. **Tell us the table that it prints at the end.** It holds counts and times, no names. The recordings stay on your Mac, and you can delete them afterwards.

If you have no Xcode, do steps 1 to 3 and say so. We then build a small app that does step 4.

## Failed tasks
When something goes wrong in daily use, that one case helps us more than any benchmark. Tell us in one sentence what you asked and what happened. If you want us to see more, we will ask for each case by itself.
