import OpenDiveCore
import SwiftUI

/// The pieces of our ordinary windows. They are macOS's own controls, so the keyboard, VoiceOver and the person's
/// settings for them work without us. Ours are only the words and the few colours of `Pane`.

/// A window with a list of pages at its left.
struct Pages<Page: Hashable, Content: View>: View {
    let pages: [(page: Page, name: String, symbol: String)]
    @Binding var page: Page
    @ViewBuilder let content: Content
    /// macOS gives nil for a click beside the list. Some page is always chosen.
    private var choice: Binding<Page?> { Binding(get: { page }, set: { if let new = $0 { page = new } }) }

    var body: some View {
        HStack(spacing: 0) {
            List(selection: choice) {
                ForEach(pages, id: \.page) { item in
                    let isChosen = item.page == page
                    Label(item.name, systemImage: item.symbol).font(.words).foregroundStyle(.pane(isChosen ? .onFill : .ink)).lineLimit(1)
                        .listItemTint(.fixed(.pane(isChosen ? .onFill : .link))).tag(item.page)
                        .listRowBackground(RoundedRectangle(cornerRadius: Theme.Radius.medium, style: .continuous).fill(Color.pane(.fill).opacity(isChosen ? 1 : 0)).padding(.horizontal, 10))
                }
            }
            .listStyle(.sidebar).scrollContentBackground(.hidden).safeAreaPadding(.top, 44)
            .frame(width: 204).background(.pane(.side)).overlay(alignment: .trailing) { Color.pane(.line).frame(width: 1) }
            .accessibilityLabel("Pages")
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: pages.first { $0.page == page }?.name ?? "").font(.title).padding(.leading, 22).padding(.top, 18).accessibilityAddTraits(.isHeader)
                content.paned().id(page)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.pane(.ground))
        }
        .frame(minWidth: 660, minHeight: 420).foregroundStyle(.pane(.ink)).ignoresSafeArea()
    }
}

/// A form whose cards have our tone. macOS's own is #F7F7F7, which can hardly be told from the white behind it.
struct PaneForm<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { Form { Group { content }.listRowBackground(Color.pane(.group)) } }
}

extension View {
    /// The Mac's own form and controls, on our ground, with our pink where something is on.
    func paned() -> some View { formStyle(.grouped).scrollContentBackground(.hidden).tint(.pane(.control)).toggleStyle(.switch) }
    /// The one thing to do here. Return does it too where there is only one.
    func isMainButton() -> some View { buttonStyle(.borderedProminent).tint(.pane(.fill)) }
    /// A link reads like words, not like a button.
    func asLink() -> some View { buttonStyle(.plain).foregroundStyle(.pane(.link)).pointerStyle(.link) }
}

/// A name on the left and what can be done on the right, outside of a form. Inside of one macOS does this.
struct Spread: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) { configuration.label }.fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            configuration.content.foregroundStyle(.pane(.second))
        }
    }
}

/// A name with a short explanation under it. The label of a control in a form.
struct Explained: View {
    let title: String, hint: String
    init(_ title: String, _ hint: String) { (self.title, self.hint) = (title, hint) }
    var body: some View {
        Text(title)
        // macOS would take a grey that is too light for words of this size.
        Text(hint).font(.second).foregroundStyle(.pane(.second))
    }
}

/// A short explanation of a whole section.
struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.second).foregroundStyle(.pane(.second)).lineSpacing(1).fixedSize(horizontal: false, vertical: true) }
}

/// One of several, in the Mac's own menu.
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

    var body: some View {
        Picker(selection: $selection) {
            ForEach(parts) { part in
                // With a name it stands as a heading over its items.
                if part.name.isEmpty { items(part) } else { Section(part.name) { items(part) } }
            }
        } label: { if let hint { Explained(title, hint) } else { Text(verbatim: title) } }
            .pickerStyle(.menu)
    }

    private func items(_ part: Part) -> some View { ForEach(part.items, id: \.value) { Text(verbatim: $0.name).tag($0.value) } }
}

/// A number with the two small arrows beside it.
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
            HStack(spacing: 8) {
                Text(verbatim: value).monospacedDigit().foregroundStyle(.pane(.ink)).accessibilityHidden(true)
                Stepper(title, onIncrement: isMost ? nil : { change(1) }, onDecrement: isLeast ? nil : { change(-1) }).labelsHidden().accessibilityValue(value)
            }
        }
    }
}
