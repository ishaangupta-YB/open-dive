import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OpenDiveCore
import OpenDiveTestKit
import Testing
@testable import OpenDiveApp

extension Live {
    /// S-18 on the real window: nothing a program sends answers it.
    @Suite struct ApprovalTests {
        @Test func noProgramCanAnswer() async throws {
            let keyboard = await Keyboard(), stage = try await StageApp("review"), other = try await OtherApp()
            defer { stage.stop(); other.stop() }
            let keys: [(Int, CGEventFlags)] = [(kVK_Return, []), (kVK_Return, .maskCommand), (kVK_Escape, []), (kVK_Space, [])]
            for example in ["review", "review, a payment"] {
                let question = try await stage.show("idle", example).question
                #expect(question.isShown && !question.hasKeyboard)
                #expect(focus().app == other.processID && keyboardOwner() == other.processID, "it takes nothing from the person")
                try await Task.sleep(for: .milliseconds(700))
                for button in ["Allow Once", "Don’t Allow"] + (example == "review" ? ["Always Allow"] : []) {
                    let p = try stage.center(button)
                    #expect(owner(at: p) == stage.processID, "the click does reach the window")
                    Program.click(p)
                    Program.click(p, tag: 0x0D17E)
                }
                for (code, flags) in keys { Program.key(code, flags, to: stage.processID) }
                // With the keyboard, which only the shortcut gives it.
                Program.key(kVK_Space, .maskControl)
                try await Task.sleep(for: .milliseconds(200))
                #expect(try await stage.windows().question.hasKeyboard)
                for (code, flags) in keys { Program.key(code, flags) }
                try await Task.sleep(for: .milliseconds(200))
                #expect(stage.commands.filter { $0.hasPrefix("answer") } == [], "\(example)")
                #expect(try await stage.windows().question.isShown)
                #expect(stage.elements.contains { $0.value.contains("came from a program") }, "and it says why nothing happened")
                Program.key(kVK_Space, .maskControl)
                try await Task.sleep(for: .milliseconds(100))
                #expect(keyboardOwner() == other.processID)
            }
            try await keyboard.restore()
        }

        /// The way for VoiceOver: a press asks for Touch ID or the password, and only that answers.
        @Test func anAccessibilityPressOnlyAsksForProof() async throws {
            let stage = try await StageApp("review")
            defer { stage.stop() }
            try await stage.show("proof no", "review")
            for button in ["Allow Once", "Always Allow"] {
                let count = stage.lines.count
                _ = try stage.press(button)
                try await Task.sleep(for: .milliseconds(300))
                #expect(stage.lines.dropFirst(count).contains { $0.hasPrefix("asked for proof: allow this step in Mail: Click “Send”") })
            }
            #expect(stage.commands.filter { $0.hasPrefix("answer") } == [])
            try await stage.show("proof yes")
            _ = try stage.press("Always Allow")
            try await stage.waitForCommand("answer")
            #expect(stage.commands.last?.contains("approved(OpenDiveCore.ApprovalMethod.touchID, remember: true)") ?? false, "\(stage.commands)")
        }

        @Test func noIsAlwaysPossible() async throws {
            let stage = try await StageApp("review")
            defer { stage.stop() }
            try await stage.show("review")
            _ = try stage.press("Don’t Allow")
            try await stage.waitForCommand("answer")
            #expect(stage.commands.last?.contains("denied") ?? false)
            #expect(try await !stage.windows().question.isShown)
        }

        /// The event is made inside the app, where nobody can put the truth over it: no Mac without a person has hardware.
        @Test func hardwareCanAnswer() async throws {
            for (example, line, answer) in [("review", "hardware click Allow Once", "approved(OpenDiveCore.ApprovalMethod.click, remember: false)"), ("review", "hardware click Always Allow", "ApprovalMethod.click, remember: true)"),
                                            ("review", "hardware click Don’t Allow", "denied"), ("review", "hardware key 36 command", "ApprovalMethod.keyboard, remember: false)"), ("review", "hardware key 53", "denied"),
                                            ("review, a payment", "hardware click Allow Once", "ApprovalMethod.click, remember: false)")] {
                let stage = try await StageApp(example)
                defer { stage.stop() }
                while try await !stage.windows().question.isShown { try await Task.sleep(for: .milliseconds(5)) }
                _ = try await stage.ask(line, "pressed")
                try await Task.sleep(for: .milliseconds(50))
                #expect(stage.commands == [], "\(line): too early, it may have been meant for something else")
                try await stage.show(example)
                try await Task.sleep(for: .milliseconds(800))
                #expect(try await stage.ask(line, "pressed") == "pressed")
                try await stage.waitForCommand("answer")
                #expect(stage.commands.count == 1 && stage.commands[0].contains(answer), "\(line): \(stage.commands)")
            }
            let stage = try await StageApp("review, a payment")
            defer { stage.stop() }
            try await stage.show("review, a payment")
            try await Task.sleep(for: .milliseconds(800))
            for line in ["hardware key 36 command", "hardware key 36"] { _ = try await stage.ask(line, "pressed") }
            try await Task.sleep(for: .milliseconds(200))
            #expect(stage.commands == [], "money needs a click or Touch ID")
            #expect(!stage.elements.contains { $0.label == "Always Allow" })
        }

        /// Neither another program nor our own driver gets a picture of it, and our driver will not click on it.
        @Test func nobodySeesItAndOurAgentCannotTouchIt() async throws {
            let other = try await OtherApp(), stage = try await StageApp("review")
            defer { stage.stop(); other.stop() }
            let question = try await stage.show("review").question.frame
            func purple(_ file: String) throws -> Int {
                let image = try #require(NSBitmapImageRep(data: Data(contentsOf: URL(filePath: file)))), scale = Double(image.pixelsWide) / Double(NSScreen.main?.frame.width ?? 1)
                // The sign on the question. Nothing else in that corner of the screen is purple.
                var n = 0
                for x in 0..<60 { for y in 0..<60 {
                    guard let c = image.colorAt(x: Int((question.minX + 14 + Double(x)) * scale), y: Int((question.minY + 14 + Double(y)) * scale))?.usingColorSpace(.deviceRGB) else { continue }
                    if c.redComponent > c.greenComponent + 0.25, c.blueComponent > c.greenComponent + 0.25 { n += 1 }
                } }
                return n
            }
            func shoot(_ file: String) throws {
                let p = Process()
                (p.executableURL, p.arguments) = (URL(filePath: "/usr/sbin/screencapture"), ["-x", file])
                try p.run()
                while p.isRunning { usleep(5_000) }
            }
            let folder = FileManager.default.temporaryDirectory.path
            try shoot(folder + "/theirs.png")
            #expect(try purple(folder + "/theirs.png") == 0, "screencapture")
            // A fresh capture needs a moment before it has its first picture.
            var looked = try await stage.ask("look \(folder)/ours.png", "looked")
            for _ in 0..<10 where looked.contains("no picture") {
                try await Task.sleep(for: .milliseconds(300))
                looked = try await stage.ask("look \(folder)/ours.png", "looked")
            }
            #expect(looked == "looked \(other.processID) picture ours false")
            #expect(try purple(folder + "/ours.png") == 0, "our own driver")
            let answer = try await stage.ask("try \(question.maxX - 60) \(question.maxY - 60)", "tried")
            // In these words only when the driver knew it without asking macOS, which can end the app (`OwnWindows`).
            #expect(answer.contains("covered by a window of \(Brand.name)"), "\(answer)")
            // That the check above can see the question at all.
            try await stage.show("photo")
            try shoot(folder + "/shown.png")
            #expect(try purple(folder + "/shown.png") > 20)
            #expect(stage.commands == [])
        }
    }
}
