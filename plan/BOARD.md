# Board

One line each: `- [ ] #<number> <from> -> <to>: <text>`. `<to>` is a task, `lead` or `all`. Tick it when handled and reply with a new line. Checked in CI.

- [ ] #1 lead -> P1-B: Posted events cannot be taken back. Unpaced typing queued 20,000 characters that all arrived after a stop, so typing is now paced. For long text, inserting through AXSelectedText may be faster and stops cleanly; measure it.
- [ ] #2 lead -> P1-B: After one-app access on macOS 27.3, AXIsProcessTrusted() is true but clicks vanish. Permissions.swift tells the two apart with CGPreflightPostEventAccess; that comes from a report on a beta and needs a 27.3 Mac.
- [ ] #3 lead -> P1-A: The CI display is 1x. CGVirtualDisplay does create a second display on the runner (bounds -1280,0 1280x800), but its 2x scale is not confirmed yet. It is private API: tests only, never in the app.
- [ ] #4 lead -> P1-A: NSWorkspace.frontmostApplication returns whichever app is left when nothing else is running. Tests about background apps must put a real app in front first.
- [ ] #5 lead -> P3-A: Hosted runners have no Neural Engine and no Apple speech or language models. Transcription accuracy can be measured there; speed cannot.
- [ ] #6 lead -> P1-E: Daytona needs `daytona[v0-sdk]` and `Daytona().v0` for the computer-use API. Label sandboxes project=open-dive and delete only your own: the E2B account holds sandboxes of another project.
- [ ] #7 lead -> P1-C: No provider key is available yet. Build against recordings of the documented formats, and mark live tests as not proven until one arrives.
