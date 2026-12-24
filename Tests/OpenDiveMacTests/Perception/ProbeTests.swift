import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import Testing

extension Live { @Suite struct PerceptionProbe {
    /// What each attribute costs on the speed test's window.
    @Test func attributeCost() async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("grid", in: MacDesktop())
        let app = AXUIElementCreateApplication(fixture.processID)
        var nodes = [AXHandle(ref: try #require(AXTree.element(app, "AXFocusedWindow")))], next = 0
        while next < nodes.count { nodes += (AXTree.copy(nodes[next].ref, "AXChildren") as? [AXUIElement] ?? []).map(AXHandle.init); next += 1 }
        let all = nodes, texts = nodes.filter { AXTree.copy($0.ref, "AXRole") as? String == "AXStaticText" }
        func time(_ handles: [AXHandle], _ names: [String], _ threads: Int) -> Double {
            var times: [Double] = []
            for _ in 0..<9 {
                let t = ContinuousClock.now
                DispatchQueue.concurrentPerform(iterations: threads) { k in
                    for i in stride(from: k, to: handles.count, by: threads) { var raw: CFArray?; AXUIElementCopyMultipleAttributeValues(handles[i].ref, names as CFArray, [], &raw) }
                }
                times.append(milliseconds(since: t))
            }
            return (p50(times) * 10).rounded() / 10
        }
        print("METRIC cost nodes=\(all.count) texts=\(texts.count)")
        for names in [["AXRole"], ["AXSubrole"], ["AXFrame"], ["AXPosition"], ["AXSize"], ["AXChildren"], ["AXTitle"], ["AXDescription"], ["AXEnabled"], ["AXValue"], ["AXHelp"], ["AXIdentifier"],
                      ["AXRole", "AXSubrole", "AXFrame", "AXChildren", "AXTitle", "AXDescription"], ["AXRole", "AXSubrole", "AXFrame", "AXChildren"], ["AXTitle", "AXDescription", "AXEnabled", "AXHelp", "AXIdentifier", "AXValue"]] {
            print("METRIC cost \(names.map { $0.dropFirst(2) }.joined(separator: "+")) one=\(time(all, names, 1)) three=\(time(all, names, 3)) six=\(time(all, names, 6)) texts3=\(time(texts, names, 3))")
        }
    }
} }
