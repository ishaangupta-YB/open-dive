import AppKit
import ApplicationServices
import Foundation
import Network
import OpenDiveCore
import Synchronization
import Testing
@testable import OpenDiveApp

/// The real app from its first launch to the end of its first task, pressed through as a person would. Only the model is a
/// stand-in on this Mac: it ends every task at once. The permissions are there already, so their questions are not part of it.
extension Live { @Suite struct FirstRunTests {
    /// Speaks as LM Studio does.
    private final class Model: Sendable {
        let requests = Mutex<[String]>([])
        private let listener: NWListener
        init() async throws {
            let listener = try NWListener(using: .tcp, on: 1234), ready = AsyncStream<Bool>.makeStream()
            self.listener = listener
            listener.stateUpdateHandler = { switch $0 { case .ready: ready.continuation.yield(true); case .failed: ready.continuation.yield(false); default: break } }
            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: .global())
                self?.read(connection, Data())
            }
            listener.start(queue: .global())
            guard await ready.stream.first(where: { _ in true }) == true else { throw StageFailure(description: "port 1234 is taken") }
        }
        deinit { listener.cancel() }

        private func read(_ connection: NWConnection, _ sofar: Data) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isOver, error in
                let all = sofar + (data ?? Data())
                if let end = all.range(of: Data("\r\n\r\n".utf8)) {
                    let head = String(decoding: all[..<end.lowerBound], as: UTF8.self).lowercased()
                    let length = head.split(separator: "\r\n").first { $0.hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
                    if all.count - end.upperBound >= length { self?.answer(connection, all[end.upperBound...]); return }
                }
                if error == nil, !isOver { self?.read(connection, all) }
            }
        }

        private func answer(_ connection: NWConnection, _ body: Data) {
            requests.withLock { $0.append(String(decoding: body, as: UTF8.self)) }
            let call = #"{"choices":[{"index":0,"delta":{"role":"assistant","tool_calls":[{"index":0,"id":"c1","type":"function","function":{"name":"finish","arguments":"{\"summary\":\"All is done.\"}"}}]}}]}"#
            let events = [call, #"{"choices":[{"index":0,"delta":{},"finish_reason":"tool_calls"}]}"#, "[DONE]"].map { "data: \($0)\n\n" }.joined()
            let head = "HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\ncontent-length: \(events.utf8.count)\r\nconnection: close\r\n\r\n"
            connection.send(content: Data((head + events).utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    private struct Window {
        let process: pid_t
        private func copy(_ e: AXUIElement, _ name: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil }
        private func all(_ e: AXUIElement, _ depth: Int = 0) -> [AXUIElement] { depth > 14 ? [] : [e] + (copy(e, "AXChildren") as? [AXUIElement] ?? []).flatMap { all($0, depth + 1) } }
        private var elements: [AXUIElement] { (copy(AXUIElementCreateApplication(process), "AXWindows") as? [AXUIElement] ?? []).filter { (copy($0, "AXTitle") as? String)?.hasPrefix("Set Up") == true }.flatMap { all($0) } }
        private func words(_ e: AXUIElement) -> [String] { ["AXTitle", "AXDescription", "AXValue"].compactMap { copy(e, $0) as? String } }
        var text: [String] { elements.flatMap(words) }

        func press(_ title: String) async throws {
            for _ in 0..<400 {
                if let button = elements.first(where: { copy($0, "AXRole") as? String == "AXButton" && words($0).contains { $0.hasPrefix(title) } && copy($0, "AXEnabled") as? Bool == true }) {
                    AXUIElementPerformAction(button, "AXPress" as CFString)
                    return
                }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw StageFailure(description: "no button \"\(title)\" to press, only \(text)")
        }

        func wait(for words: String) async throws {
            for _ in 0..<400 { if text.contains(where: { $0.contains(words) }) { return }; try await Task.sleep(for: .milliseconds(50)) }
            throw StageFailure(description: "never read \"\(words)\", only \(text)")
        }
    }

    @Test func fromTheFirstLaunchToAFinishedTask() async throws {
        let model = try await Model(), app = Process(), start = ContinuousClock.now
        app.executableURL = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../.build/debug/OpenDiveLauncher").standardizedFileURL
        var first = Preferences()
        first.model = "lmstudio:stand-in"
        first.strongerModel = nil
        func argument(_ data: Data) -> String { "<\(data.map { String(format: "%02x", $0) }.joined())>" }
        // Arguments win over what an earlier run has left behind.
        app.arguments = ["-preferences", argument(try JSONEncoder().encode(first)), "-setup", argument(Data("{}".utf8)), "-keyChecks", argument(Data("{}".utf8))]
        app.standardOutput = FileHandle.nullDevice
        app.standardError = FileHandle.nullDevice
        try app.run()
        defer { kill(app.processIdentifier, SIGKILL) }
        let window = Window(process: app.processIdentifier)

        try await window.wait(for: "sees your screen, and sends it to a model")
        #expect(model.requests.withLock { $0.isEmpty }, "something was sent before the yes")
        try await window.press("Agree and Continue")
        // The model is tested by itself, and the permissions are there.
        try await window.press("Take the Picture")
        try await window.press("Open Calculator")
        try await window.wait(for: "That was your first task")
        try await window.wait(for: "All is done.")
        let requests = model.requests.withLock { $0 }, seconds = (ContinuousClock.now - start) / .seconds(1)
        print("METRIC first_run seconds=\(seconds) presses=3 requests=\(requests.count)")
        #expect(requests.first?.contains("only tests the connection") == true || requests.first?.contains("test picture") == true)
        #expect(requests.last?.contains("work out 18% of 249") == true)
    }
} }
