#!/usr/bin/env python3
"""Runs the macOS tests of the current commit on a Daytona Mac.

  pip install daytona                               once; DAYTONA_API_KEY has to be set
  scripts/mac.py <sandbox id> setup                 once per Mac: installs the test app and asks for its permissions
  scripts/mac.py <sandbox id> screen shot.png       what the Mac shows, for instance a question nobody answered
  scripts/mac.py <sandbox id> build                 compiles the current commit, tests included
  scripts/mac.py <sandbox id> run <filter> [full] [mutate] [package]     see scripts/mac-tests.sh
  scripts/mac.py <sandbox id> gate <task,...> [runs] [provider:model] [guides]     see eval/mac/main.swift. Needs the model's key here
  scripts/mac.py <sandbox id> firstrun [seconds] [press]     builds the app, opens it and writes down when each step of setup
                                                    is on show, while somebody at its screen goes through it. With "press" it does that
                                                    itself, with the permissions of the test app
  scripts/mac.py <sandbox id> record [scene,...]    saves screens of real apps for eval/divemac in dist/screens there
  scripts/mac.py <sandbox id> ears                  once per Mac: a sound device that plays into its own microphone (BlackHole, needs
                                                    sudo there), and a second app that may use it. Answer its questions, then again
  scripts/mac.py <sandbox id> hear <filter>         the tests that listen to that device
  scripts/mac.py <sandbox id> get <file> <to>       copies a file, such as a screenshot, out of this branch's folder there

Use only a Mac the user has named: the account holds machines of other projects. Everything stays in ~/od there,
in a folder for each branch, so agents can compile at the same time. The tests take over the screen for as long as
they run, so they take turns: a run waits until the one before it is over.

macOS gives permissions to the app that starts a process, and nobody can grant them from a script while System
Integrity Protection is on. So a small app of our own starts the tests, and is allowed once, by hand or through
Daytona's computer use, in System Settings > Privacy & Security under Accessibility and Screen & System Audio
Recording. macOS shows one question at a time and drops the second, so run `setup` again after the first.
"""
import base64, os, pathlib, shlex, subprocess, sys, threading, time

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
# A rented Mac has no microphone. This app is signed with the certificate of scripts/make-identity.sh, so it may be built again.
EARS = "~/od/OpenDiveEars.app"
EARS_LAUNCHER = """
import AVFoundation
import Speech
let command = CommandLine.arguments.dropFirst().joined(separator: " ")
if command == "ask" {
    print("device:", AVCaptureDevice.default(for: .audio)?.localizedName ?? "none")
    let done = DispatchSemaphore(value: 0)
    AVCaptureDevice.requestAccess(for: .audio) { print("microphone:", $0); done.signal() }
    done.wait()
    SFSpeechRecognizer.requestAuthorization { print("speech:", $0 == .authorized); done.signal() }
    done.wait()
    exit(0)
}
let p = Process()
p.executableURL = URL(filePath: "/bin/bash")
p.arguments = ["-lc", command]
try p.run()
p.waitUntilExit()
exit(p.terminationStatus)
"""


class Mac:
    def __init__(self, id):
        from daytona import Daytona
        self.box = Daytona().v2.get(id)
        self.home = self.sh("echo $HOME").strip()

    def sh(self, command, timeout=90):
        from daytona.v2.errors import ProcessStartFailedError
        for wait in (3, 6, 12, 24, 0):
            # Its service there may have 256 files open, and agents working at the same time reach that. Nothing ran then.
            try: r = self.box.exec(command, login=True, timeout=timeout); break
            except ProcessStartFailedError:
                if not wait: raise
                time.sleep(wait)
        if r.exit_code != 0: sys.exit(f"on the Mac: {command[:80]}\n{r.stdout}{r.stderr}")
        return r.stdout

    def read(self, path):
        """None when there is no such file. Not by a command: the service there keeps a file open for every command of the
        last minutes, may have 256 of them, and then starts nothing any more, for nobody."""
        from daytona.v2.errors import DaytonaError
        try: return self.box.fs.read_bytes(path.replace("~", self.home))
        except DaytonaError: return None

    def put(self, data, path): self.box.fs.write_bytes(path.replace("~", self.home), data)

    def as_app(self, command, log, app=APP):
        self.sh(f"rm -f {log}; open -n --stdout {log} --stderr {log} {app} --args {shlex.quote(command)}")

    def ears(self):
        if "no" in self.sh("[ -d /Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver ] || echo no"):
            self.sh("HOMEBREW_NO_AUTO_UPDATE=1 NONINTERACTIVE=1 brew install --cask blackhole-2ch && sudo -n killall coreaudiod; sleep 4", timeout=300)
        plist = PLIST.replace("OpenDiveTests", "OpenDiveEars").replace("dev.opendive.tests", "dev.opendive.ears").replace("Open Dive Tests", "Open Dive Ears").replace(
            "<key>LSUIElement</key>", "<key>NSMicrophoneUsageDescription</key><string>Tests of Open Dive</string><key>NSSpeechRecognitionUsageDescription</key><string>Tests of Open Dive</string><key>LSUIElement</key>")
        self.sh(f"mkdir -p {EARS}/Contents/MacOS")
        self.put(EARS_LAUNCHER.encode(), "~/od/ears.swift")
        self.put(plist.encode(), f"{EARS}/Contents/Info.plist")
        self.sh(f"cd ~/od && xcrun swiftc -O -swift-version 5 -o {EARS}/Contents/MacOS/OpenDiveEars ears.swift && K=~/Library/Keychains/open-dive-signing.keychain-db"
                " && security unlock-keychain -p \"$(cat ~/Library/Application\\ Support/open-dive-signing)\" $K && codesign --force --sign \"$(security find-identity $K | awk '/Open Dive Local/ { print $2; exit }')\" " + EARS)
        self.as_app("ask", "~/od/ears-ask.log", EARS)
        time.sleep(5)
        print(self.sh("cat ~/od/ears-ask.log"))

    def hear(self, filter):
        commit, folder = self.copy(), self.folder()
        self.follow(f"cd {folder} && swift build --build-tests && OPENDIVE_LOOPBACK=1 swift test --skip-build --filter '{filter}'", commit, app=EARS)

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

    def get(self, name, to):
        pathlib.Path(to).write_bytes(self.box.fs.read_bytes(f"{self.home}/{self.folder().removeprefix('~/')}/{name}"))

    def folder(self):
        branch = subprocess.run(["git", "rev-parse", "--abbrev-ref", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
        return "~/od/open-dive" if branch in ("main", "HEAD") else "~/od/" + "".join(c if c.isalnum() else "-" for c in branch)

    def build(self):
        self.copy()
        self.follow(f"cd {self.folder()} && swift build --build-tests && echo built")

    def copy(self):
        if subprocess.run(["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True).stdout: sys.exit("commit first: the Mac gets the current commit")
        # A cloud session clones only the last commits. The number of a build would then be lower than the one before, and nobody notices.
        if subprocess.run(["git", "rev-parse", "--is-shallow-repository"], cwd=ROOT, capture_output=True, text=True).stdout.strip() == "true": sys.exit("this clone is shallow: git fetch --unshallow")
        commit = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
        count = subprocess.run(["git", "rev-list", "--count", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip() # make-app.sh numbers its builds with it
        folder = self.folder()
        source = subprocess.run(["git", "archive", "--format=tar.gz", "HEAD"], cwd=ROOT, capture_output=True, check=True).stdout
        self.sh("mkdir -p " + folder)
        self.put(source, folder + ".tgz")
        # Keeps .build, so only what changed is compiled again. mutate.sh applies its patches with git.
        self.sh(f"rm -rf {folder}.new && mkdir -p {folder}.new && tar xzf {folder}.tgz -C {folder}.new && echo '{count} {commit}' > {folder}.new/BUILT_FROM && rsync -rlpc --delete --exclude .build --exclude .git --exclude dist {folder}.new/ {folder}/"
                f" && rm -rf {folder}.new {folder}.tgz && cd {folder} && ([ -d .git ] || git init -q)")
        return commit

    def run(self, filter, *wanted):
        commit, folder = self.copy(), self.folder()
        self.follow(f"cd {folder} && rm -f test.log stacks.txt app.png; ./scripts/mac-tests.sh '{filter}' {' '.join(wanted)}", commit)

    def gate(self, tasks, runs="1", model="openrouter:anthropic/claude-haiku-5.5", guides=""):
        commit, folder = self.copy(), self.folder()
        # The key goes through a pipe: into no file and no list of arguments.
        name = {"sybil": "SYBIL_KEY"}.get(model.split(":")[0], model.split(":")[0].upper() + "_API_KEY")
        if not os.environ.get(name): sys.exit(f"{name} is not set")
        pipe = f"{folder}.key"
        self.follow(f"cd {folder} && swift build --product OpenDiveMacGate < /dev/null && ./scripts/with-screen.sh .build/debug/OpenDiveMacGate {tasks} {runs} {model} {guides} < {pipe}", commit, pipe,
                    feed=lambda: self.box.exec(f'printf %s "$K" > {pipe}; rm -f {pipe}', login=True, env={"K": os.environ[name]}, timeout=600))

    def record(self, only=""):
        commit, folder = self.copy(), self.folder()
        self.follow(f"cd {folder} && /usr/bin/python3 eval/divemac/content.py /tmp/divemac && (/usr/sbin/cupsfilter /tmp/divemac/Letter.txt > /tmp/divemac/Letter.pdf 2>/dev/null; true) && swift build --product OpenDiveRecorder && ./scripts/with-screen.sh .build/debug/OpenDiveRecorder eval/divemac/scenes.json dist/screens {only} && tar czf dist/screens.tgz -C dist screens", commit)

    def firstrun(self, seconds="600", press=""):
        commit, folder = self.copy(), self.folder()
        pipe = f"{folder}.key"
        self.follow(f"cd {folder} && (swift build --product OpenDiveMacGate && ./scripts/make-app.sh) < /dev/null && ./scripts/with-screen.sh .build/debug/OpenDiveMacGate firstrun \"$PWD/dist/\"*.app {seconds} {press} < {pipe}", commit, pipe,
                    feed=lambda: self.box.exec(f'printf %s "$K" > {pipe}; rm -f {pipe}', login=True, env={"K": os.environ["OPENROUTER_API_KEY"]}, timeout=900))

    def follow(self, command, commit="build", pipe=None, feed=None, app=APP):
        """Runs it there as the test app and shows what matters while it runs. Exits like the command."""
        folder = self.folder()
        log = folder + ".log"
        # Read by our own script only: `open --stdin` with a pipe hangs LaunchServices, and with it every other app.
        if pipe: self.sh(f"rm -f {pipe}; mkfifo -m 600 {pipe}")
        if feed: threading.Thread(target=feed, daemon=True).start()
        self.as_app(f"({command}); echo mac-tests: exit $?", log, app)
        done = 0
        while "mac-tests: exit" not in (text := (self.read(log) or b"").decode(errors="replace")):
            for line in text[done:].splitlines():
                if any(m in line for m in ("error:", "✘", "↳", "METRIC", "MUTATION", "RUN", "GATE", "SCENE", "Test run with", "waiting for the screen")): print(line[:300], flush=True)
            done = text.rfind("\n") + 1
            time.sleep(6)
        print(text[done:][-1500:])
        out = ROOT / "dist" / f"mac-{commit}"
        out.mkdir(parents=True, exist_ok=True)
        (out / "run.log").write_text(text)
        for name in ("stacks.txt", "app.png"):
            if data := self.read(f"{folder}/{name}"): (out / name).write_bytes(data)
        print(f"log: {out}/run.log")
        sys.exit(0 if text.rstrip().endswith("exit 0") else 1)


if len(sys.argv) < 3 or sys.argv[2] not in ("setup", "screen", "build", "run", "gate", "record", "firstrun", "ears", "hear", "get"): sys.exit(__doc__)
getattr(Mac(sys.argv[1]), sys.argv[2])(*sys.argv[3:])
