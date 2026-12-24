import AppKit

/// The window described in `Sources/OpenDiveTestKit/Conformance.swift`.
@MainActor func conformanceScene(_ arguments: [String]) {
    var count = 0
    let counter = NSTextField(labelWithString: "Count 0"), slow = NSTextField(labelWithString: "")
    let name = NSTextField(), secret = NSSecureTextField(), canvas = NSView()
    name.setAccessibilityLabel("Name")
    secret.setAccessibilityLabel("Secret")
    secret.stringValue = arguments.first ?? "canary-7Q2x"
    canvas.wantsLayer = true
    canvas.layer?.backgroundColor = NSColor.white.cgColor
    canvas.setAccessibilityElement(false)
    for (view, height) in [(name, 24.0), (secret, 24.0), (canvas, 100.0)] as [(NSView, Double)] {
        view.translatesAutoresizingMaskIntoConstraints = false
        view.widthAnchor.constraint(equalToConstant: 400).isActive = true
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
    }
    window("Conformance", [
        button("Add one") { count += 1; counter.stringValue = "Count \(count)"; log("count \(count)") }, counter, name, secret,
        button("Slow") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { slow.stringValue = "Slow done" } }, slow,
        button("Paint") { canvas.layer?.backgroundColor = NSColor.black.cgColor }, canvas,
    ])
}
