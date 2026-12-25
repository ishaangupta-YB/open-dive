import OpenDiveCore
import OpenDiveSession
import SwiftUI

struct HistoryPage: View {
    @Bindable var model: SettingsModel
    @State private var isAsking = false

    /// The steps of one request, as they followed each other.
    private struct Entry: Identifiable { var id: UUID, instruction: String, date: Date, steps: [ActionRecord] }

    var body: some View {
        Form {
            Section {
                Picker("Keep the history for", selection: $model.preferences.logDays) {
                    ForEach(Set([0, 7, 30, 90, model.preferences.logDays]).sorted(), id: \.self) { Text($0 == 0 ? "Keep none" : "\($0) days").tag($0) }
                }
                LabeledContent("On this Mac only, without pictures and typed text") {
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
                                Text("Since \(grant.created.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Ask Again") { Task { await model.revoke(grant) } }.accessibilityLabel("Ask again before: \(grant.words)")
                        }
                    }
                }
            }
            if model.records.isEmpty {
                Section { ContentUnavailableView("Nothing yet", systemImage: "clock.arrow.circlepath", description: Text(model.preferences.logDays == 0 ? "No history is kept." : "What \(Brand.name) does for you is listed here.")) }
            } else {
                ForEach(entries) { entry in
                    Section {
                        ForEach(entry.steps) { step in
                            HStack(alignment: .firstTextBaseline) {
                                Text(step.date.formatted(date: .omitted, time: .standard)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(step.step).lineLimit(3)
                                    if !step.app.isEmpty { Text(step.app).font(.caption).foregroundStyle(.secondary) }
                                }
                                Spacer(minLength: 12)
                                Text(step.outcome).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.trailing).lineLimit(3).frame(maxWidth: 190, alignment: .trailing)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } header: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.instruction).lineLimit(2)
                            Spacer()
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.caption).foregroundStyle(.secondary)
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

extension Grant {
    /// "Send a message to ann@example.com, in Mail"
    var words: String {
        let what = switch scope.kind { case .send: "Send a message"; case .upload: "Upload a file"; default: "\(scope.kind)" }
        return what + (scope.recipients.isEmpty ? "" : " to " + scope.recipients.sorted().joined(separator: ", ")) + (scope.site.map { " on \($0)" } ?? "") + ", in \(appName)"
    }
}
