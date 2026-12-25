#!/usr/bin/env python3
"""Runs the macOS tests of the current commit on a Daytona Mac.

  pip install daytona                               once; DAYTONA_API_KEY has to be set
  scripts/mac.py <sandbox id> setup                 once per Mac: installs the test app and asks for its permissions
  scripts/mac.py <sandbox id> screen shot.png       what the Mac shows, for instance a question nobody answered
  scripts/mac.py <sandbox id> run <filter> [full] [mutate] [package]     see scripts/mac-tests.sh

Use only a Mac the user has named: the account holds machines of other projects. Everything stays in ~/od there.
The tests take over the screen for as long as they run.

macOS gives permissions to the app that starts a process, and nobody can grant them from a script while System
Integrity Protection is on. So a small app of our own starts the tests, and is allowed once, by hand or through
Daytona's computer use, in System Settings > Privacy & Security under Accessibility and Screen & System Audio
Recording. macOS shows one question at a time and drops the second, so run `setup` again after the first.
"""
import base64, pathlib, shlex, subprocess, sys, time

ROOT = pathlib.Path(__file__).resolve().parent.parent
LAUNCHER = """import ApplicationServices
import CoreGraphics
import Foundation
// Runs one command as this app, so that macOS gives the permissions to it and to nothing else.
let command = CommandLine.arguments.dropFirst().joined(separator: " ")
if command == "ask" {
    print("accessibility:", AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary))
    print("events:", CGPreflightPostEventAccess(), CGPreflightListenEventAccess())
    print("screen:", CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess())
    exit(0)
}
let p = Process()
p.executableURL = URL(filePath: "/bin/bash")
p.arguments = ["-lc", command]
try p.run()
p.waitUntilExit()
exit(p.terminationStatus)
"""
PLIST = """<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>OpenDiveTests</string><key>CFBundleIdentifier</key><string>dev.opendive.tests</string>
<key>CFBundleName</key><string>Open Dive Tests</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/></dict></plist>"""
APP = "~/od/OpenDiveTests.app"


class Mac:
    def __init__(self, id):
        from daytona import Daytona
        self.box = Daytona().v2.get(id)
        self.home = self.sh("echo $HOME").strip()

    def sh(self, command, timeout=90):
        r = self.box.exec(command, login=True, timeout=timeout)
        if r.exit_code != 0: sys.exit(f"on the Mac: {command[:80]}\n{r.stdout}{r.stderr}")
        return r.stdout

    def put(self, data, path): self.box.fs.write_bytes(path.replace("~", self.home), data)

    def as_app(self, command, log):
        self.sh(f"rm -f {log}; open -n --stdout {log} --stderr {log} {APP} --args {shlex.quote(command)}")

    def setup(self):
        # Built once: a new build is a new app to macOS, and would have to be allowed again.
        if "no" in self.sh(f"[ -x {APP}/Contents/MacOS/OpenDiveTests ] || echo no"):
            self.sh(f"mkdir -p {APP}/Contents/MacOS")
            self.put(LAUNCHER.encode(), "~/od/launcher.swift")
            self.put(PLIST.encode(), f"{APP}/Contents/Info.plist")
            self.sh(f"cd ~/od && xcrun swiftc -O -o {APP}/Contents/MacOS/OpenDiveTests launcher.swift && codesign --force --sign - {APP}")
        self.as_app("ask", "~/od/ask.log")
        time.sleep(4)
        print(self.sh("cat ~/od/ask.log"))

    def screen(self, path):
        image = self.box.computer_use.screen.screenshot().screenshot
        pathlib.Path(path).write_bytes(base64.b64decode(image) if isinstance(image, str) else image)

    def run(self, filter, *wanted):
        if subprocess.run(["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True).stdout: sys.exit("commit first: the Mac gets the current commit")
        commit = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
        source = subprocess.run(["git", "archive", "--format=tar.gz", "HEAD"], cwd=ROOT, capture_output=True, check=True).stdout
        self.put(source, "~/od/source.tgz")
        # Keeps .build, so only what changed is compiled again. mutate.sh applies its patches with git.
        self.sh("rm -rf ~/od/new && mkdir -p ~/od/new ~/od/open-dive && cd ~/od && tar xzf source.tgz -C new && rsync -rlpc --delete --exclude .build --exclude .git --exclude dist new/ open-dive/"
                " && cd open-dive && ([ -d .git ] || git init -q)")
        log = "~/od/run.log"
        self.as_app(f"cd ~/od/open-dive && rm -f test.log stacks.txt app.png; ./scripts/mac-tests.sh '{filter}' {' '.join(wanted)}; echo mac-tests: exit $?", log)
        done = 0
        while "mac-tests: exit" not in (text := self.sh(f"cat {log}")):
            for line in text[done:].splitlines():
                if any(m in line for m in ("error:", "✘", "METRIC", "MUTATION", "Test run with")): print(line[:300], flush=True)
            done = text.rfind("\n") + 1
            time.sleep(10)
        print(text[done:][-1500:])
        out = ROOT / "dist" / f"mac-{commit}"
        out.mkdir(parents=True, exist_ok=True)
        (out / "run.log").write_text(text)
        for name in ("stacks.txt", "app.png"):
            if "yes" in self.sh(f"[ -f ~/od/open-dive/{name} ] && echo yes || true"): (out / name).write_bytes(self.box.fs.read_bytes(f"{self.home}/od/open-dive/{name}"))
        print(f"log: {out}/run.log")
        sys.exit(0 if text.rstrip().endswith("exit 0") else 1)


if len(sys.argv) < 3 or sys.argv[2] not in ("setup", "screen", "run"): sys.exit(__doc__)
getattr(Mac(sys.argv[1]), sys.argv[2])(*sys.argv[3:])
