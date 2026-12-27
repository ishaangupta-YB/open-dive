import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

/// Dragging files: exactly the named ones, whatever is chosen on the screen.
@Suite struct FileDragTests {
    /// 0 the row of Images (there because it is chosen), 1 Images, 2 a.csv, 3 b.csv, 4 Tables, 5 Tables in the sidebar, 6 the folder on the way in a column
    private func screen(chosen: Set<Int>) -> Snapshot {
        let names = ["", "Images", "a.csv", "b.csv", "Tables", "Tables", "To sort"], here = "To sort"
        let entries: [FileEntry?] = [nil, .folder(in: here), .file(in: here), .file(in: here), .folder(in: here), .sidebar, .folder(in: "ann")]
        return Snapshot(generation: 3, app: AppInfo(bundleID: "com.apple.finder", name: "Finder"), elements: names.indices.map { i in
            UIElement(id: ElementID(generation: 3, index: i), parent: i == 1 ? 0 : nil, role: i == 0 ? "Row" : "TextField", label: names[i], isSelected: chosen.contains(i), entry: entries[i])
        })
    }
    private func e(_ i: Int) -> Target { .element(ElementID(generation: 3, index: i)) }
    private func decode(_ args: JSON, chosen: Set<Int>) -> [Decision] { ToolDecoder(screen: screen(chosen: chosen), convention: nil).decode { try $0.ours("drag_element", args) ?? [] } }

    @Test func aFileAloneGoesAlone() {
        #expect(decode(["id": "e2", "to": "e4"], chosen: []) == [.action(.drag(from: e(2), to: e(4)))])
        #expect(decode(["id": "e2", "to": "e4"], chosen: [2, 6]) == [.action(.drag(from: e(2), to: e(4)))])
        #expect(decode(["id": "e2", "to": "e4"], chosen: [0, 1]) == [.action(.drag(from: e(2), to: e(4)))], "Finder takes what is not chosen by itself")
    }

    /// The gate's worst run: Images was still chosen, and went along into Tables.
    @Test func whatIsChosenDoesNotGoAlong() {
        guard case .reject(let why)? = decode(["id": "e2", "to": "e4"], chosen: [0, 1, 2]).first else { Issue.record("Images would go along"); return }
        #expect(why.contains("\"e1\""))
        // Three selected files and a drag of one: the model meant all of them, was refused four times, and gave up.
        #expect(decode(["id": "e2", "to": "e4"], chosen: [2, 3]) == [.action(.drag(from: e(2), to: e(4)))])
        #expect(decode(["id": "e2", "to": "e4", "with": "e3"], chosen: [0, 1, 2]) == [.action(.click(e(2))), .action(.click(e(3), modifiers: .command)), .action(.drag(from: e(2), to: e(4)))])
    }

    @Test func theNamedOnesAreChosenFirst() {
        let drag = Decision.action(.drag(from: e(2), to: e(4))), more = Decision.action(.click(e(3), modifiers: .command))
        #expect(decode(["id": "e2", "to": "e4", "with": "e3"], chosen: []) == [.action(.click(e(2))), more, drag])
        #expect(decode(["id": "e2", "to": "e4", "with": "e3, e2"], chosen: [0, 1, 2, 3]) == [.action(.click(e(2))), more, drag])
        #expect(decode(["id": "e2", "to": "e4", "with": "e3"], chosen: [2, 3]) == [drag])
        #expect(decode(["id": "e2", "to": "e4", "with": "e3"], chosen: [2]) == [more, drag], "clicking the only chosen name would rename it")
    }

    @Test func aRowMeansItsName() {
        #expect(decode(["id": "e0", "to": "e4"], chosen: [0, 1]) == [.action(.drag(from: e(1), to: e(4)))])
    }

    @Test func nonsenseIsNotDone() {
        for args in [["id": "e2", "to": "e4", "with": "e5"], ["id": "e2", "to": "e4", "with": "e4"], ["id": "e1", "to": "e1"], ["id": "e2", "to": "e4", "with": "e99"]] as [JSON] {
            guard case .reject? = decode(args, chosen: []).first else { Issue.record("accepted \(args)"); continue }
        }
    }

    /// Off by one row, a letter went among the downloads.
    @Test func filesAreNotDraggedByCoordinates() {
        let viewport = Viewport(screen: Rect(x: 0, y: 0, width: 100, height: 100), image: Size(width: 100, height: 100))!
        var s = screen(chosen: [])
        s.screenshot = Screenshot(data: Data([1]), mimeType: "image/png", viewport: viewport)
        s.elements[2].frame = Rect(x: 0, y: 40, width: 50, height: 20)
        s.elements[4].frame = Rect(x: 0, y: 80, width: 50, height: 20)
        func drag(_ y: Double) -> [Decision] { ToolDecoder(screen: s, convention: .imagePixels).decode { try $0.ours("drag", ["from_x": 10, "from_y": .double(y), "to_x": 10, "to_y": 90]) ?? [] } }
        guard case .reject(let why)? = drag(50).first else { Issue.record("dragged a file by a point"); return }
        #expect(why.contains("e2") && why.contains("e4"))
        guard case .action? = drag(10).first else { Issue.record("refused to drag something else"); return }
    }
}
