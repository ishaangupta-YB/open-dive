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

    /// What is held. macOS knows shortcuts, and reports them. A modifier alone has to be watched.
    enum Key: Hashable {
        case modifier(ModifierKey.Kind), shortcut(Preferences.Shortcut)
        init(_ p: Preferences) {
            self = switch p.talkKey {
            case .globe: .modifier(.globe)
            case .rightOption: .modifier(.rightOption)
            case .rightCommand: .modifier(.rightCommand)
            case .shortcut: .shortcut(p.talkShortcut)
            }
        }
    }

    private let send: (SessionCommand) -> Void, isDownNow: @MainActor (Key) -> Bool
    private lazy var key = GlobalShortcut(pressed: { [weak self] in self?.pressed() }, released: { [weak self] in self?.released() })
    private lazy var modifier = ModifierKey(pressed: { [weak self] in self?.pressed() }, released: { [weak self] in self?.released() }, mixed: { [weak self] in self?.cancel() })
    private lazy var escape = GlobalShortcut(pressed: { [weak self] in self?.cancel() })
    private var held: Key?
    private var began: ContinuousClock.Instant?, wasSeen = false, watch: Timer?

    /// `isDown` asks the keyboard. A key pressed by a program or a macro pad is never seen there, and then only the event counts.
    init(isDown: @escaping @MainActor (Key) -> Bool = TalkKey.isDownNow, send: @escaping (SessionCommand) -> Void) { (self.send, isDownNow) = (send, isDown) }

    static func isDownNow(_ key: Key) -> Bool {
        switch key {
        case .modifier(let kind): kind.isDownNow
        case .shortcut(let s): KeyboardLayout.stroke(for: s.key, modifiers: s.modifiers).map { CGEventSource.keyState(.hidSystemState, key: $0.code) } ?? false
        }
    }

    /// Nil gives the key back to the other apps. False when macOS will not have it.
    func set(_ new: Key?) -> Bool {
        guard new != held else { return true }
        cancel()
        held = new
        key.clear()
        switch new {
        case .shortcut(let shortcut):
            modifier.set(nil)
            return key.set(shortcut)
        case .modifier(let kind): modifier.set(kind)
        case nil: modifier.set(nil)
        }
        return true
    }

    var isDown: Bool { began != nil }

    func pressed() {
        guard began == nil else { return }
        (began, wasSeen) = (.now, false)
        send(.talk)
        // With the same modifiers, because those are down as well. fn is none for a shortcut.
        let modifiers: Modifiers = switch held { case .shortcut(let s): s.modifiers; case .modifier(.rightOption): .option; case .modifier(.rightCommand): .command; default: [] }
        _ = escape.set(.init(key: .escape, modifiers: modifiers))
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
        guard began != nil, let held else { return }
        if isDownNow(held) { wasSeen = true } else if wasSeen { released() }
    }

    private func end() {
        watch?.invalidate()
        (began, watch) = (nil, nil)
        escape.clear()
    }
}
