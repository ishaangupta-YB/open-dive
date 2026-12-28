import Foundation
@testable import OpenDiveApp
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveTestKit

// Lines about the overlay:
//   cursor <x> <y> <gesture>            the agent acts there; its task is running
//   reply <words>                       what it says
//   mark <shape> <color> <x> <y> <width> <height> <words>
//   draw <drawing as JSON>              on what is in front now, and from then on it is followed
//   alone                               from now on these lines go to an overlay with nothing else beside it
//   nothing                             an empty session again
// While following it says "at <x> <y>" whenever a mark is somewhere else.

@MainActor private var tracker = MarkTracker()
@MainActor private var following: Task<Void, Never>?
@MainActor private let desktop = MacDesktop()

@MainActor private var alone: (engine: ScriptedSession, app: AppContext)?

@MainActor func obeyOverlay(_ line: String, _ whole: ScriptedSession) -> Bool {
    let engine = alone?.engine ?? whole
    let words = line.split(separator: " ").map(String.init), numbers = words.compactMap(Double.init)
    switch words.first {
    case "alone":
        let own = ScriptedSession { command, _ in say("command \(command)") }
        let app = AppContext(session: Session(own), preferences: PreferenceStore(UserDefaults(suiteName: "stage-overlay")!), keys: KeyStore())
        app.launch([OverlayPart.self])
        alone = (own, app)
    case "cursor" where numbers.count == 2:
        guard let gesture = words.last.flatMap(SessionState.Cursor.Gesture.init) else { return false }
        engine.change { $0.phase = .working; $0.cursor = .init(at: Point(x: numbers[0], y: numbers[1]), gesture: gesture, step: ($0.cursor?.step ?? 0) + 1) }
    case "reply": engine.change { $0.phase = .working; $0.reply = Reply(answer: words.dropFirst().joined(separator: " "), isComplete: false) }
    case "mark" where words.count >= 7 && numbers.count >= 4:
        guard let shape = Mark.Shape(rawValue: words[1]), let color = Mark.Color(rawValue: words[2]) else { return false }
        let frame = Rect<ScreenSpace>(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]), text = words.dropFirst(7).joined(separator: " ")
        engine.change { $0.marks.append(Mark(id: $0.marks.count + 1, shape: shape, text: text, number: shape == .step ? $0.marks.count + 1 : nil, frame: frame, color: color)) }
    case "draw":
        guard let drawing = try? JSONDecoder().decode(Drawing.self, from: Data(line.dropFirst(5).utf8)) else { return false }
        follow(drawing, engine)
    case "nothing":
        following?.cancel()
        tracker.startTask()
        engine.show(SessionState())
    default: return false
    }
    return true
}

/// What the engine does: a look about four times a second, as long as a mark hangs on something.
@MainActor private func follow(_ drawing: Drawing, _ engine: ScriptedSession) {
    following?.cancel()
    following = Task {
        do {
            say("drawn \(tracker.draw(drawing, on: try await desktop.observe(.elements)))")
            var last: [Mark] = []
            while !Task.isCancelled {
                if tracker.marks != last, let frame = tracker.marks.first?.frame { say("at \(Int(frame.minX)) \(Int(frame.minY))") }
                last = tracker.marks
                engine.change { [marks = tracker.marks] in if $0.marks != marks { $0.marks = marks } }
                guard tracker.needsLooks else { return }
                try await Task.sleep(for: .milliseconds(250))
                tracker.look(try await desktop.observe(.elements))
            }
        } catch { say("looking failed: \(error)") }
    }
}
