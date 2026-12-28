#!/usr/bin/env python3
"""Types a request into the installed app on the Mac and takes pictures: ask.py <sandbox id> <name> <request> <pictures> <pause>.

It presses ⌃Space. While no app has that key, macOS takes it to change the keyboard layout: the Mac was left on Dvorak once, and
tests with ⌘D failed. Afterwards always look with keyboard.swift, and go back to com.apple.keylayout.ABC."""
import base64, sys, time
from daytona import Daytona

id, name, ask, n, pause = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), float(sys.argv[5])
c = Daytona().v2.get(id).computer_use
c.keyboard.hotkey(keys="ctrl+space"); time.sleep(0.8); c.keyboard.type(text=ask); time.sleep(0.3); c.keyboard.key(key="Return")
for k in range(n):
    image = c.screen.screenshot().screenshot
    open(f"{name}-{k}.png", "wb").write(base64.b64decode(image) if isinstance(image, str) else image)
    time.sleep(pause)
