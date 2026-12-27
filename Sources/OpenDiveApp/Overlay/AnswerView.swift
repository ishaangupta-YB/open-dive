import OpenDiveCore
import SwiftUI

/// An answer as it is read: in the card, in the bar and in the history. Whatever stands there stays as it is while more is
/// added, because every block but the last is the same value as before. Nothing in it can be pressed, and nothing is loaded.
struct AnswerView: View {
    let blocks: [Markdown.Block]
    init(_ text: String, isOpen: Bool = false) { blocks = Markdown(text, isOpen: isOpen).blocks }
    fileprivate init(blocks: [Markdown.Block]) { self.blocks = blocks }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, block in
                BlockView(block: block).equatable().padding(.top, i == 0 ? 0 : gap(blocks[i - 1], block))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .transaction { $0.animation = nil }
    }

    private func gap(_ a: Markdown.Block, _ b: Markdown.Block) -> Double {
        switch (a, b) {
        case (.item, .item): 4
        case (_, .heading): 14
        case (.heading, _): 5
        default: 9
        }
    }
}

private struct BlockView: View, Equatable {
    let block: Markdown.Block

    var body: some View {
        switch block {
        case .heading(let level, let line):
            Text(line.styled).font(.system(size: level == 1 ? 17 : level == 2 ? 15 : 14, weight: .semibold)).whole().accessibilityAddTraits(.isHeader)
        case .paragraph(let line): Text(line.styled).font(.result).lineSpacing(3).whole()
        case .item(let marker, let depth, let line):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(verbatim: marker).font(.result.monospacedDigit()).foregroundStyle(.theme(.mutedForeground)).frame(minWidth: 14, alignment: .trailing)
                Text(line.styled).font(.result).lineSpacing(3).whole()
            }
            .padding(.leading, Double(depth) * 18)
            .accessibilityElement(children: .combine)
        case .code(let language, let text):
            VStack(alignment: .leading, spacing: 5) {
                if !language.isEmpty { Text(verbatim: language).font(.small).foregroundStyle(.theme(.mutedForeground)) }
                // Wrapped: a second way to scroll inside the first would swallow the wheel.
                Text(verbatim: text).font(.system(size: 12, design: .monospaced)).lineSpacing(2).whole()
            }
            .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
            .background(.theme(.muted), in: .rect(cornerRadius: Theme.Radius.medium))
            .accessibilityElement(children: .combine).accessibilityLabel("Code: \(text)")
        case .quote(let blocks):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5).fill(.theme(.border)).frame(width: 3).accessibilityHidden(true)
                AnswerView(blocks: blocks).foregroundStyle(.theme(.mutedForeground))
            }
            .fixedSize(horizontal: false, vertical: true)
        case .table(let sides, let header, let rows):
            Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 6) {
                GridRow { cells(header, sides, isHeader: true) }
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    Line().gridCellUnsizedAxes(.horizontal)
                    // Read with the name of its column, or a cell means nothing to the ear.
                    GridRow { cells(row, sides) }.accessibilityElement(children: .ignore)
                        .accessibilityLabel(zip(header, row).map { "\(Markdown.plain($0)): \(Markdown.plain($1))" }.joined(separator: ", "))
                }
            }
        case .rule: Line().padding(.vertical, 3)
        }
    }

    private func cells(_ row: [Markdown.Line], _ sides: [Markdown.Side], isHeader: Bool = false) -> some View {
        ForEach(Array(row.enumerated()), id: \.offset) { i, cell in
            Text(cell.styled).font(.system(size: 13, weight: isHeader ? .semibold : .regular)).whole()
                .multilineTextAlignment(sides[i] == .right ? .trailing : sides[i] == .center ? .center : .leading)
                .gridColumnAlignment(sides[i] == .right ? .trailing : sides[i] == .center ? .center : .leading)
        }
    }
}

extension View { fileprivate func whole() -> some View { fixedSize(horizontal: false, vertical: true) } }

extension Markdown.Line {
    /// Without a link in it, whatever the text was.
    var styled: AttributedString {
        reduce(into: AttributedString()) { all, span in
            var part = AttributedString(span.text), how: InlinePresentationIntent = []
            if span.isBold { how.insert(.stronglyEmphasized) }
            if span.isItalic { how.insert(.emphasized) }
            if span.isStruck { how.insert(.strikethrough) }
            if span.isCode { how.insert(.code); part.backgroundColor = .theme(.muted) }
            if !how.isEmpty { part.inlinePresentationIntent = how }
            all += part
        }
    }
}

/// As tall as the answer, up to a height from which it scrolls. It never follows the end: whoever reads decides where.
struct AnswerScroll<Content: View>: View {
    let tallest: Double
    @ViewBuilder let content: Content
    @State private var height = 0.0
    var body: some View {
        ScrollView {
            content.frame(maxWidth: .infinity, alignment: .leading).onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(max(height, 16), tallest))
        .transaction { $0.animation = nil }
    }
}

/// Puts the answer on the clipboard as it was written, in Markdown.
struct CopyButton: View {
    let text: String
    var size = 24.0
    var body: some View {
        RoundButton(symbol: "doc.on.doc", name: "Copy", size: size) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}
