import Foundation
import OpenDiveCore
import OpenDiveTestKit
@testable import OpenDiveModels

/// A small notes window with one red button that only the picture shows.
func notes(_ generation: Int, title: String = "", body: String? = nil, screenshot: Screenshot? = nil) -> Snapshot {
    func id(_ i: Int) -> ElementID { ElementID(generation: generation, index: i) }
    return Snapshot(generation: generation, app: AppInfo(bundleID: "com.example.notes", name: "Notes", windowTitle: "Groceries"), elements: [
        UIElement(id: id(1), role: "Button", label: "New Note", frame: Rect(x: 20, y: 20, width: 80, height: 24)),
        UIElement(id: id(2), role: "TextField", label: "Title", value: title, frame: Rect(x: 20, y: 60, width: 400, height: 24)),
        UIElement(id: id(3), role: "TextArea", label: "Body", value: body, frame: Rect(x: 20, y: 100, width: 400, height: 300)),
        UIElement(id: id(4), role: "Button", label: "Bold", frame: Rect(x: 120, y: 20, width: 60, height: 24)),
    ], screenshot: screenshot)
}

func collect(_ stream: AsyncThrowingStream<ModelEvent, any Error>) async throws -> [ModelEvent] {
    var all: [ModelEvent] = []
    for try await event in stream { all.append(event) }
    return all
}

extension [ModelEvent] {
    var actions: [Action] { compactMap { if case .action(let a, _) = $0 { a } else { nil } } }
    var rejections: [String] { compactMap { if case .rejected(let s) = $0 { s } else { nil } } }
    var summary: String? { compactMap { if case .finished(let s) = $0 { s } else { nil } }.last }
    var text: String { compactMap { if case .text(let s) = $0 { s } else { nil } }.joined() }
    var lastTurn: ProviderTurn? { compactMap { if case .turn(let t) = $0 { t } else { nil } }.last }
    var usage: TokenUsage { reduce(TokenUsage()) { if case .usage(let u) = $1 { $0 + u } else { $0 } } }
}
