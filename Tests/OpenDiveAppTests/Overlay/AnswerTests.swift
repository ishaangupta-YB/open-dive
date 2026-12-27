import AppKit
import OpenDiveCore
import OpenDiveTestKit
import SwiftUI
import Testing
@testable import OpenDiveApp

extension Live {
    /// Answers as they are drawn. Pictures to look at: `dist/answer-*.png`.
    @MainActor @Suite struct AnswerTests {
        static let everything = """
        ## Three invoices are open

        The **newest** one is from `Acme GmbH`, and it is *four days* late. Pay it first:

        1. Open **Mail** and find the invoice
           - the number is `2026-118`
           - the sum is in euros
        2. Pay it in your bank
        3. Tell Ann

        | Firm | Sum | Due |
        |:-----|----:|:---:|
        | Acme GmbH | 84.20 | **23 Dec** |
        | Blue Whale Ltd | 1,240.00 | 4 Jan |

        > Please pay within 14 days, and quote the number.

        ```swift
        let sum = invoices.map(\\.total).reduce(0, +)
        print(sum) // 1324.2
        ```

        ### And then
        - [x] scan the letters
        - [ ] ask for a receipt
        """
        /// 1,500 words with everything in them.
        static let long = (1...13).map { "# Part \($0)\n\n" + everything + "\n\nThis part ends here, with a few more words so that it is long enough to be a page of text that somebody would really read from its beginning to its end. " }.joined(separator: "\n")

        private func picture(_ view: some View, width: Double = 340) throws -> NSBitmapImageRep {
            let host = NSHostingView(rootView: view.frame(width: width).padding(12).foregroundStyle(.theme(.popoverForeground)).background(.theme(.popover)))
            host.appearance = NSApp.appearance
            host.frame.size = host.fittingSize
            host.layoutSubtreeIfNeeded()
            let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: image)
            return image
        }

        @Test(arguments: [false, true]) func everythingAnAnswerMayHold(isDark: Bool) throws {
            _ = NSApplication.shared
            NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { NSApp.appearance = nil }
            let image = try picture(AnswerView(Self.everything))
            try save(try #require(image.cgImage), "answer-\(isDark ? "dark" : "light").png")
            // Nothing in it is a link, and nobody made it load one.
            for case .paragraph(let line) in Markdown("[a](https://x.example) ![b](https://x.example/b.png)").blocks { #expect(line.styled.runs.allSatisfy { $0.link == nil }) }
        }

        /// What has been read does not change: the picture of the beginning is the same, dot for dot, however much is added.
        @Test func aFinishedLineNeverChanges() throws {
            _ = NSApplication.shared
            NSApp.appearance = NSAppearance(named: .aqua)
            defer { NSApp.appearance = nil }
            var before: NSBitmapImageRep?, compared = 0
            for n in stride(from: 3, through: Self.everything.count, by: 7) {
                let now = try picture(AnswerView(String(Self.everything.prefix(n)), isOpen: n < Self.everything.count))
                if let before, let a = before.bitmapData, let b = now.bitmapData {
                    // The last two lines of the one before may still have been growing.
                    let rows = before.pixelsHigh - Int(56 * Double(before.pixelsHigh) / before.size.height)
                    if rows > 0 {
                        #expect(memcmp(a, b, rows * before.bytesPerRow) == 0, "at \(n): …\(Self.everything.prefix(n).suffix(24))")
                        compared += 1
                    }
                }
                before = now
            }
            #expect(compared > 50)
        }

        /// 1,500 words into the real card: it hangs where it is, takes its size at once, and each piece costs little.
        @Test func theCardGrowsDownwardsAndNeverMoves() async throws {
            _ = NSApplication.shared
            let card = ReplyCard(isMacAsking: { false })
            defer { card.panel.close() }
            card.panel.sharingType = .readOnly
            card.show(CardContent(activity: "Reading the invoice in Preview", isOpen: true), at: .bottomRight, canClose: false, cursor: nil)
            try await eventually("the card") { card.panel.isThere ? true : nil }
            try await Task.sleep(for: .milliseconds(600))
            #expect(Self.long.split(whereSeparator: \.isWhitespace).count >= 1_400)
            var tops: Set<Double> = [], heights: [Double] = [], n = 0, slowest = Duration.zero
            let start = ContinuousClock.now
            while n < Self.long.count {
                n += 40
                let began = ContinuousClock.now
                card.show(CardContent(activity: "Writing the answer", answer: String(Self.long.prefix(n)), isOpen: true), at: .bottomRight, canClose: false, cursor: nil)
                card.panel.contentView?.layoutSubtreeIfNeeded()
                await Task.yield()
                slowest = max(slowest, ContinuousClock.now - began)
                try await Task.sleep(for: .milliseconds(8))
                #expect(card.panel.goal == card.panel.frame, "it is where it wants to be, and not on its way there")
                tops.insert(card.panel.frame.maxY)
                heights.append(card.panel.frame.height)
                if n == 400 { try save(try await picture().image, "answer-card-growing.png") }
            }
            print("METRIC answer_words=\(Self.long.split(whereSeparator: \.isWhitespace).count) pieces=\(heights.count) all=\(ContinuousClock.now - start) slowest=\(slowest)")
            // The first piece hangs the card up. From then on its upper edge stays.
            #expect(tops.count <= 2, "\(tops)")
            #expect(zip(heights.dropFirst(), heights.dropFirst(2)).allSatisfy { $1 >= $0 })
            #expect(slowest < .milliseconds(100))
            let top = card.panel.frame.maxY
            card.show(CardContent(answer: Self.long, ending: .completed(Self.long)), at: .bottomRight, canClose: true, cursor: nil)
            try await Task.sleep(for: .milliseconds(300))
            #expect(card.panel.frame.maxY == top && !card.panel.ignoresMouseEvents)
            try save(try await picture().image, "answer-card.png")
        }
    }
}
