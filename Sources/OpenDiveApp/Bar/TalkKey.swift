import AppKit
import Carbon.HIToolbox
import OpenDiveCore
import OpenDiveMac

/// Hold it, speak, let go (F-45). A tap listens without the key.
///
/// The microphone is open for as long as the key is down, so "the key came up" must never get lost (S-24). macOS reports it,
/// and does not when another program swallows the event. So the key itself is looked at too, and whoever locks the Mac or lets
/// it sleep closes the microphone and takes back what was said. After two minutes `Turn` gives up on its own.
@MainActor final class TalkKey {
    /// Shorter is a tap.
    static let tap = Duration.milliseconds(300)

    private let send: (SessionCommand) -> Void, isDownNow: (KeyStroke) -> Bool
    private lazy var key = GlobalShortcut(pressed: { [weak self] in self?.pressed() }, released: { [weak self] in self?.released() })
    private lazy var escape = GlobalShortcut(pressed: { [weak self] in self?.cancel() })
    private var stroke: KeyStroke?, shortcut: Preferences.Shortcut?
    private var began: ContinuousClock.Instant?, wasSeen = false, watch: Timer?

    /// `isDown` asks the keyboard. A key pressed by a program or a macro pad is never seen there, and then only the event counts.
    init(isDown: @escaping (KeyStroke) -> Bool = { CGEventSource.keyState(.hidSystemState, key: $0.code) }, send: @escaping (SessionCommand) -> Void) {
        (self.send, isDownNow) = (send, isDown)
    }

    /// Nil gives the key back to the other apps. False when macOS will not have it.
    func set(_ shortcut: Preferences.Shortcut?) -> Bool {
        guard shortcut != self.shortcut else { return true }
        cancel()
        self.shortcut = shortcut
        guard let shortcut else { stroke = nil; key.clear(); return true }
        stroke = KeyboardLayout.stroke(for: shortcut.key, modifiers: shortcut.modifiers)
        return key.set(shortcut)
    }

    var isDown: Bool { began != nil }

    func pressed() {
        guard began == nil else { return }
        (began, wasSeen) = (.now, false)
        send(.talk)
        // With the same modifiers, because those are down as well.
        if let shortcut { _ = escape.set(.init(key: .escape, modifiers: shortcut.modifiers)) }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        RunLoop.main.add(timer, forMode: .common)
        watch = timer
    }

    func released() {
        guard let began else { return }
        end()
        send(.now - began < Self.tap ? .letGoOfKey : .finishSpeaking)
    }

    /// Nothing of what was said counts.
    func cancel() {
        guard began != nil else { return }
        end()
        send(.use(.typing))
    }

    func look() {
        guard began != nil, let stroke else { return }
        if isDownNow(stroke) { wasSeen = true } else if wasSeen { released() }
    }

    private func end() {
        watch?.invalidate()
        (began, watch) = (nil, nil)
        escape.clear()
    }
}
