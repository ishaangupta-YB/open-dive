import OpenDiveCore
import SwiftUI

/// Groups of rows on cards, in our colours. macOS draws its own grouped form in greys that nobody can change.
struct ThemedForm: FormStyle {
    func makeBody(configuration: Configuration) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Group(sections: configuration.content) { sections in
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 8) {
                            if !section.header.isEmpty { section.header.font(.strong).foregroundStyle(.theme(.foreground)).padding(.leading, 2).accessibilityAddTraits(.isHeader) }
                            Group(subviews: section.content) { rows in
                                VStack(alignment: .leading, spacing: 0) {
                                    ForEach(rows) { row in
                                        if row.id != rows.first?.id { Line() }
                                        row.padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    }
                                }
                            }
                            .onCard()
                        }
                    }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollContentBackground(.hidden)
        .font(.words).labeledContentStyle(ThemedRow()).toggleStyle(ThemedToggle()).buttonStyle(WordStyle())
    }
}

/// A name on the left, with an explanation under it if there is one, and on the right what can be chosen.
struct ThemedRow: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            RowLabel { configuration.label }
            Spacer(minLength: 0)
            configuration.content.foregroundStyle(.theme(.mutedForeground))
        }
    }
}

private struct RowLabel<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Group(subviews: content) { parts in
                ForEach(parts) { part in
                    let isName = part.id == parts.first?.id
                    part.font(isName ? .words : .second).foregroundStyle(.theme(isName ? .cardForeground : .mutedForeground)).lineSpacing(isName ? 0 : 1).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct ThemedToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 14) {
                RowLabel { configuration.label }
                Spacer(minLength: 0)
                Switch(isOn: configuration.isOn)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

/// How a switch looks. Only a picture of one in setup.
struct Switch: View {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Capsule().fill(.theme(isOn ? .primary : .input)).frame(width: 36, height: 21)
            .overlay(alignment: isOn ? .trailing : .leading) { Circle().fill(.theme(isOn ? .primaryForeground : scheme == .dark ? .foreground : .background)).padding(2.5) }
            .overlay { Capsule().strokeBorder(.theme(.border), lineWidth: isOn ? 0 : 1) }
            .opacity(isEnabled ? 1 : 0.5)
            .animation(isStill ? nil : .snappy(duration: 0.2), value: isOn)
    }
}

/// One of several, behind a button that shows which.
struct Choice<Value: Hashable>: View {
    struct Part: Identifiable {
        var id: String { name }
        var name = ""
        var items: [(value: Value, name: String)]
    }
    let title: String
    var hint: String?
    @Binding var selection: Value
    let parts: [Part]

    init(_ title: String, hint: String? = nil, selection: Binding<Value>, _ items: [(Value, String)]) {
        self.init(title, hint: hint, selection: selection, parts: [Part(items: items.map { (value: $0.0, name: $0.1) })])
    }
    init(_ title: String, hint: String? = nil, selection: Binding<Value>, parts: [Part]) {
        self.title = title
        self.hint = hint
        _selection = selection
        self.parts = parts
    }

    /// So that a long name leaves room for what is explained beside it. The menu has all of it.
    private static func short(_ s: String) -> String { s.count > 38 ? s.prefix(22) + "…" + s.suffix(14) : s }

    private var now: String { parts.lazy.flatMap(\.items).first { $0.value == selection }?.name ?? "" }

    var body: some View {
        LabeledContent {
            Menu {
                ForEach(parts) { part in
                    // With a name it stands as a heading over its items.
                    Section { Picker(part.name, selection: $selection) { ForEach(part.items, id: \.value) { Text(verbatim: $0.name).tag($0.value) } }.pickerStyle(.inline).labelsHidden() } header: { if !part.name.isEmpty { Text(verbatim: part.name) } }
                }
            } label: {
                HStack(spacing: 7) { Text(verbatim: Self.short(now)); Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .medium)) }
            }
            .menuStyle(.button).buttonStyle(WordStyle()).menuIndicator(.hidden).fixedSize().help(now)
            .accessibilityLabel(title).accessibilityValue(now)
        } label: {
            Text(verbatim: title)
            if let hint { Text(verbatim: hint) }
        }
    }
}

/// A few choices that are all in sight.
struct Segments<Value: Hashable>: View {
    let title: String, items: [(value: Value, name: String)]
    @Binding var selection: Value
    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.value) { item in
                let isChosen = item.value == selection
                Button { selection = item.value } label: {
                    Text(verbatim: item.name).font(.system(size: 13, weight: .medium)).foregroundStyle(.theme(isChosen ? .primaryForeground : .mutedForeground))
                        .padding(.horizontal, 11).frame(height: 24).background(Color.theme(.primary).opacity(isChosen ? 1 : 0), in: .rect(cornerRadius: Theme.Radius.small)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
        .padding(2).background(.theme(.muted), in: .rect(cornerRadius: Theme.Radius.medium)).overlay { RoundedRectangle(cornerRadius: Theme.Radius.medium).strokeBorder(.theme(.border), lineWidth: 1) }
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

/// A number with a button on each side.
struct Count: View {
    let title: String, value: String, isLeast: Bool, isMost: Bool, change: (Int) -> Void

    init(_ title: String, _ number: Binding<Int>, in range: ClosedRange<Int>, step: Int) {
        (self.title, value, isLeast, isMost) = (title, "\(number.wrappedValue)", number.wrappedValue <= range.lowerBound, number.wrappedValue >= range.upperBound)
        change = { number.wrappedValue = min(max(number.wrappedValue + $0 * step, range.lowerBound), range.upperBound) }
    }
    init(_ title: String, dollars: Double, step: Double, most: Double, set: @escaping (Double) -> Void) {
        (self.title, value, isLeast, isMost) = (title, dollars.formatted(.currency(code: "USD").presentation(.narrow)), dollars <= step, dollars >= most)
        change = { set(min(max(dollars + Double($0) * step, step), most)) }
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                RoundButton(symbol: "minus", name: "Less", size: 24) { change(-1) }.disabled(isLeast)
                Text(verbatim: value).monospacedDigit().foregroundStyle(.theme(.cardForeground)).frame(minWidth: 48)
                RoundButton(symbol: "plus", name: "More", size: 24) { change(1) }.disabled(isMost)
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityValue(value)
            .accessibilityAdjustableAction { change($0 == .increment ? 1 : -1) }
        }
    }
}

extension View {
    /// A link reads like words, not like a button.
    func asLink() -> some View { buttonStyle(.plain).foregroundStyle(.theme(.link)).pointerStyle(.link) }
}
