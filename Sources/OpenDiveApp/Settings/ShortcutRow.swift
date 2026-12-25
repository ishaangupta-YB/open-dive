import OpenDiveCore
import SwiftUI

/// Seam: P2-A owns recording and checking (`ShortcutCheck`). Until that is merged this only shows the shortcut.
enum ShortcutText {
    static func text(_ shortcut: Preferences.Shortcut) -> String { "⌃Space" }
}

struct ShortcutRow: View {
    let store: PreferenceStore
    var body: some View { LabeledContent("Shortcut", value: ShortcutText.text(store.value.shortcut)) }
}
