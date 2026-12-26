import AppKit
import OpenDiveCore
import SwiftUI

/// Shows a shortcut and records another one. `ShortcutCheck` decides which can be used.
struct ShortcutRow: View {
    let store: PreferenceStore
    var title = "Shortcut", hint = "Opens the bar from any app.", key: WritableKeyPath<Preferences, Preferences.Shortcut> & Sendable = \.shortcut
    @State private var recorder = ShortcutRecorder()

    var body: some View {
        let now = store.value[keyPath: key]
        LabeledContent {
            Button(recorder.isRecording ? "Press the new keys…" : ShortcutCheck.text(now)) { recorder.isRecording ? recorder.stop() : recorder.start(store, key) }
                .accessibilityLabel(recorder.isRecording ? "Press the new shortcut, or Escape to keep the old one" : "\(title), \(ShortcutCheck.text(now)). Press to change")
        } label: { Explained(title, recorder.isRecording ? "Esc keeps the one you have." : hint) }
        .onDisappear { recorder.stop() }
        if let problem = recorder.problem {
            Notice(problem.text, .warning)
            if let other = ShortcutCheck.suggestion(besides: store.value.shortcut, store.value.talkShortcut) { Button("Use \(ShortcutCheck.text(other))") { recorder.take(other, store) } }
        }
    }
}

@MainActor @Observable final class ShortcutRecorder {
    private(set) var isRecording = false
    private(set) var problem: ShortcutCheck.Problem?
    @ObservationIgnored private var monitor: Any?

    @ObservationIgnored private var key: WritableKeyPath<Preferences, Preferences.Shortcut> & Sendable = \.shortcut

    func start(_ store: PreferenceStore, _ key: WritableKeyPath<Preferences, Preferences.Shortcut> & Sendable = \.shortcut) {
        stop()
        self.key = key
        (isRecording, problem) = (true, nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // AppKit calls this on the main thread.
            nonisolated(unsafe) let event = event
            return MainActor.assumeIsolated { self?.hear(event, store) ?? false } ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        (monitor, isRecording) = (nil, false)
    }

    /// True when the key was for us.
    func hear(_ event: NSEvent, _ store: PreferenceStore) -> Bool {
        guard isRecording else { return false }
        guard let new = ShortcutCheck.read(event) else { return true }
        if new == .init(key: .escape, modifiers: []) { stop() } else { take(new, store) }
        return true
    }

    func take(_ new: Preferences.Shortcut, _ store: PreferenceStore) {
        let other = key == \.shortcut ? store.value.talkShortcut : store.value.shortcut
        problem = new == other && store.value.voiceConsent != nil && (store.value.talkKey == .shortcut || key == \.talkShortcut) ? key == \.shortcut ? .talk : .bar : ShortcutCheck.problem(with: new, current: store.value[keyPath: key])
        guard problem == nil else { return }
        store.value[keyPath: key] = new
        stop()
    }
}
