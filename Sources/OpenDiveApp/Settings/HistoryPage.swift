import OpenDiveCore
import OpenDiveSession
import SwiftUI

struct HistoryPage: View {
    @Bindable var model: SettingsModel
    @State private var isAsking = false

    /// The steps of one request, as they followed each other.
    private struct Entry: Identifiable { var id: UUID, instruction: String, date: Date, steps: [ActionRecord]
        /// A line of it says how the task ended already.
        var answer: String? { steps.lazy.compactMap(\.answer).last.flatMap { $0.count > 120 || $0.contains("\n") ? $0 : nil } }
    }

    var body: some View {
        Form {
            Section {
                Choice("Keep the history for", selection: $model.preferences.logDays, Set([0, 7, 30, 90, model.preferences.logDays]).sorted().map { ($0, $0 == 0 ? "Keep none" : "\($0) days") })
                LabeledContent("On this Mac only, without pictures and typed text. Addresses and numbers are left out") {
                    Button("Clear History…", role: .destructive) { isAsking = true }.disabled(model.records.isEmpty && !model.preferences.recordsForDebugging)
                }
                if let problem = model.historyProblem { Notice(problem, .warning) }
            }
            if !model.grants.isEmpty {
                Section("Always allowed") {
                    ForEach(model.grants) { grant in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(grant.words)
                                Text("Since \(grant.created.formatted(date: .abbreviated, time: .shortened))").font(.small).foregroundStyle(.theme(.mutedForeground))
                            }
                            Spacer()
                            Button("Ask Again") { Task { await model.revoke(grant) } }.accessibilityLabel("Ask again before: \(grant.words)")
                        }
                    }
                }
            }
            if model.records.isEmpty {
                Section {
                    VStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath").font(.title).foregroundStyle(.theme(.mutedForeground)).accessibilityHidden(true)
                        Text("Nothing yet").font(.heading)
                        Text(model.preferences.logDays == 0 ? "No history is kept." : "What \(Brand.name) does for you is listed here.").font(.second).foregroundStyle(.theme(.mutedForeground))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 28).accessibilityElement(children: .combine)
                }
            } else {
                ForEach(entries) { entry in
                    Section {
                        ForEach(entry.steps) { step in
                            HStack(alignment: .firstTextBaseline) {
                                Text(step.date.formatted(date: .omitted, time: .standard)).font(.second.monospacedDigit()).foregroundStyle(.theme(.mutedForeground))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(step.step).font(.step).lineLimit(3)
                                    if !step.app.isEmpty { Text(step.app).font(.small).foregroundStyle(.theme(.mutedForeground)) }
                                }
                                .layoutPriority(1)
                                Spacer(minLength: 12)
                                Text(step.outcome).font(.second).foregroundStyle(.theme(.mutedForeground)).multilineTextAlignment(.trailing).lineLimit(3).frame(maxWidth: 190, alignment: .trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if let answer = entry.answer { AnswerRow(text: answer) }
                    } header: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.instruction).lineLimit(2)
                            Spacer()
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.small).foregroundStyle(.theme(.mutedForeground))
                        }
                    }
                }
            }
        }
        .task { await model.loadHistory() }
        .onChange(of: model.app.session.state.hasTask) { Task { await model.loadHistory() } }
        .confirmationDialog("Delete the whole history?", isPresented: $isAsking) {
            Button("Delete", role: .destructive) { Task { await model.clearHistory() } }
        } message: { Text("Also everything that was kept for finding bugs. This cannot be undone.") }
    }

    /// The latest 400 lines, by request. Newest request first, its steps in the order they happened.
    private var entries: [Entry] {
        var all: [Entry] = []
        for record in model.records.prefix(400) {
            if all.last?.instruction == record.instruction { all[all.count - 1].steps.insert(record, at: 0) } else { all.append(Entry(id: record.id, instruction: record.instruction, date: record.date, steps: [record])) }
        }
        return all
    }
}

/// What a task answered, folded away until somebody wants to read it again.
private struct AnswerRow: View {
    let text: String
    @State private var isOpen = false
    var body: some View {
        DisclosureGroup(isExpanded: $isOpen) {
            VStack(alignment: .trailing, spacing: 8) {
                AnswerView(text).textSelection(.enabled)
                CopyButton(text: text)
            }
            .padding(.top, 6)
        } label: { Text("Answer").font(.step) }
    }
}

extension Grant {
    /// "Send a message to ann@example.com, in Mail"
    var words: String {
        let what = switch scope.kind { case .send: "Send a message"; case .upload: "Upload a file"; default: "\(scope.kind)" }
        return what + (scope.recipients.isEmpty ? "" : " to " + scope.recipients.sorted().joined(separator: ", ")) + (scope.site.map { " on \($0)" } ?? "") + ", in \(appName)"
    }
}
