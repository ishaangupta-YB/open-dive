import AppKit
import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveApp

extension Live {
    /// Takes the pictures that somebody has to look at: `dist/overlay-*.png`.
    @MainActor @Suite struct OverlayPictures {
        /// Everything that makes marks hard to see: text, colours, stripes.
        final class Busy: NSView {
            let isDark: Bool
            init(_ frame: NSRect, isDark: Bool) { self.isDark = isDark; super.init(frame: frame) }
            required init?(coder: NSCoder) { nil }
            override var isFlipped: Bool { true }
            override func draw(_ dirtyRect: NSRect) {
                (isDark ? NSColor(white: 0.12, alpha: 1) : .white).setFill()
                bounds.fill()
                let words = "The quick brown fox jumps over the lazy dog and then writes a long report about it. "
                for y in stride(from: 40.0, to: 800, by: 17) {
                    String(repeating: words, count: 3).draw(at: NSPoint(x: 20, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: isDark ? NSColor(white: 0.85, alpha: 1) : .black])
                }
                let hues: [NSColor] = [.systemRed, .systemYellow, .systemGreen, .systemBlue, .systemPurple, .systemOrange]
                for i in 0..<24 { hues[i % 6].setFill(); NSRect(x: 880 + i % 6 * 60, y: 60 + i / 6 * 60, width: 60, height: 60).fill() }
                for i in 0..<40 where i % 2 == 0 { (isDark ? NSColor.white : .black).setFill(); NSRect(x: 880.0 + Double(i) * 9, y: 340, width: 9, height: 120).fill() }
            }
        }

        static let marks: [Mark] = [
            Mark(id: 1, shape: .arrow, text: "Start here", frame: Rect(x: 100, y: 140, width: 90, height: 24), color: .blue),
            Mark(id: 2, shape: .circle, text: "", frame: Rect(x: 300, y: 130, width: 40, height: 36), color: .red),
            Mark(id: 3, shape: .circle, text: "This total is wrong", frame: Rect(x: 420, y: 150, width: 180, height: 20), color: .yellow),
            Mark(id: 4, shape: .box, text: "The whole form", frame: Rect(x: 80, y: 280, width: 260, height: 90), color: .green),
            Mark(id: 5, shape: .underline, text: "", frame: Rect(x: 440, y: 260, width: 200, height: 18), color: .red),
            Mark(id: 6, shape: .step, text: "Choose a file", number: 1, frame: Rect(x: 300, y: 460, width: 110, height: 24), color: .blue),
            Mark(id: 7, shape: .step, text: "Pick the colour", number: 2, frame: Rect(x: 300, y: 510, width: 110, height: 24), color: .blue),
            Mark(id: 8, shape: .step, number: 12, frame: Rect(x: 300, y: 560, width: 110, height: 24), color: .blue),
            Mark(id: 9, shape: .bubble, text: "Turning this off stops the backup. Your files stay where they are.", frame: Rect(x: 960, y: 385, width: 60, height: 24), color: .white),
            Mark(id: 10, shape: .badge, text: "3 : 2", color: .black),
            Mark(id: 11, shape: .badge, text: "New", frame: Rect(x: 560, y: 440, width: 120, height: 60), color: .red),
            Mark(id: 12, shape: .line, frame: Rect(x: 900, y: 560, width: 200, height: 90),
                 points: (0...24).map { Point(x: 900 + Double($0) * 8.3, y: 605 + sin(Double($0) / 2.4) * 40) }, color: .yellow),
            Mark(id: 13, shape: .arrow, text: "", frame: Rect(x: 1_000, y: 130, width: 40, height: 40), color: .white),
            Mark(id: 14, shape: .bubble, text: "Kürzer geht es nicht 👍", frame: Rect(x: 620, y: 640, width: 100, height: 22), color: .black),
        ]

        @Test(arguments: [false, true]) func everyShapeOnABusyScreen(isDark: Bool) async throws {
            _ = NSApplication.shared
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            let screen = NSScreen.screens[0].frame, window = NSWindow(contentRect: screen, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .popUpMenu // above notifications
            window.contentView = Busy(screen, isDark: isDark)
            window.orderFrontRegardless()
            let overlay = Overlay(sharing: .readOnly) { _ in }
            defer { overlay.close(); window.orderOut(nil) }
            var content = OverlayContent()
            content.marks = Self.marks
            content.reply = .init(text: "I am filling in the form now. The address comes from your last order, please check it when I am done.", color: .blue)
            content.cursor = .init(at: Point(x: 820, y: 560), gesture: .press, step: 1)
            overlay.show(content)
            try await Task.sleep(for: .milliseconds(900))
            try save(try await picture().image, "overlay-\(isDark ? "dark" : "light").png")

            // Every gesture in the middle of its movement, slowed down, because a picture can be half a second old.
            let hand = try #require(overlay.panels[CGMainDisplayID()]).scene.cursor.layer
            hand.speed = 0.1
            var strip: [CGImage] = []
            for (i, gesture) in [SessionState.Cursor.Gesture.move, .press, .type, .scroll, .drag].enumerated() {
                content = OverlayContent()
                content.cursor = .init(at: Point(x: 640, y: 400), gesture: gesture, step: i + 2)
                overlay.show(content)
                try await Task.sleep(for: .milliseconds(gesture == .press ? 1_300 : 2_600))
                strip.append(try #require(try await picture().image.cropping(to: CGRect(x: 560, y: 340, width: 160, height: 120))))
            }
            hand.speed = 1
            content.isWaiting = true
            overlay.show(content)
            try await Task.sleep(for: .milliseconds(400))
            strip.append(try #require(try await picture().image.cropping(to: CGRect(x: 560, y: 340, width: 160, height: 120))))
            let context = try #require(CGContext(data: nil, width: 160 * strip.count, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            for (i, image) in strip.enumerated() { context.draw(image, in: CGRect(x: i * 160, y: 0, width: 160, height: 120)) }
            try save(try #require(context.makeImage()), "overlay-gestures-\(isDark ? "dark" : "light").png")
        }

        /// A film of the pointer at work: `dist/pointer.mov`. Whether it moves pleasantly no test can tell.
        @Test func aFilmOfThePointer() async throws {
            _ = NSApplication.shared
            NSApp.appearance = NSAppearance(named: .aqua)
            let screen = NSScreen.screens[0].frame, window = NSWindow(contentRect: screen, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .popUpMenu
            window.backgroundColor = NSColor(white: 0.96, alpha: 1)
            window.orderFrontRegardless()
            let overlay = Overlay(sharing: .readOnly) { _ in }
            defer { overlay.close(); window.orderOut(nil) }
            Hand.move(to: CGPoint(x: 640, y: 700))
            let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../dist").standardizedFileURL, film = Process()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            film.executableURL = URL(filePath: "/usr/sbin/screencapture")
            film.arguments = ["-v", "-V", "9", folder.appending(path: "pointer.mov").path]
            try film.run()
            try await Task.sleep(for: .seconds(2))
            let places: [(Double, Double, SessionState.Cursor.Gesture)] = [(260, 180, .press), (980, 240, .press), (1_020, 300, .press), (420, 560, .type), (900, 520, .scroll), (300, 330, .press)]
            var content = OverlayContent()
            for (i, (x, y, gesture)) in places.enumerated() {
                content.cursor = .init(at: Point(x: x, y: y), gesture: gesture, step: i + 1)
                overlay.show(content)
                try await Task.sleep(for: .milliseconds(1_050))
            }
            film.waitUntilExit()
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: "pointer.mov").path))
        }

        private func save(_ image: CGImage, _ name: String) throws {
            let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../dist").standardizedFileURL
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: folder.appending(path: name))
        }
    }
}
