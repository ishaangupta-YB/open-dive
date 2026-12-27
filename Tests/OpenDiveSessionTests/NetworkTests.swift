import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveSession

/// S-32: nothing is sent to anybody but the model that was chosen. There is no telemetry and no crash upload to turn off.
@Suite(.timeLimit(.minutes(1))) struct NetworkTests {
    /// One file of the app can open a connection, and it only goes where a `Provider` says. Another one listens, on this Mac only and
    /// only while the person signs in to their ChatGPT plan in the browser (ADR-0004).
    @Test func onlyTheModelClientCanConnect() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardizedFileURL
        let networking = #"URLSession|URLConnection|NWConnection|NWBrowser|NWListener|import Network\b|CFSocket|CFStream|\bsocket\s*\(|\bconnect\s*\(|MetricKit|MXMetric|(?i)\b(telemetry|analytics|sentry|crashlytics)\b"#
        var using: Set<String> = [], count = 0
        for target in ["OpenDiveCore", "OpenDiveSession", "OpenDiveModels", "OpenDiveMac", "OpenDiveApp", "OpenDiveLauncher"] {
            for case let url as URL in FileManager.default.enumerator(at: root.appending(path: target), includingPropertiesForKeys: nil)! where url.pathExtension == "swift" {
                count += 1
                let code = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
                if code.range(of: networking, options: .regularExpression) != nil { using.insert(url.lastPathComponent) }
            }
        }
        let listener = try String(contentsOf: root.appending(path: "OpenDiveMac/Plan/SignInListener.swift"), encoding: .utf8)
        #expect(listener.contains(#"requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)"#) && !listener.contains("NWConnection("))
        #expect(count > 80 && using == ["HTTPStream.swift", "SignInListener.swift"])
    }

    #if os(Linux)
    /// The same, seen from outside: every connection this process has during a session, with the real client.
    @Test func aSessionTalksOnlyToItsModel() async throws {
        guard let server = LocalModel(port: 11_434) else { return } // somebody here runs Ollama; CI does not
        let bench = Bench(items: LiveSessionTests.page) { $0.model = "ollama:claude-haiku-5.5"; $0.consent = .init(provider: "ollama") }
        bench.shelf.models.withLock { $0["ollama:claude-haiku-5.5"] = try? ModelFactory.client("ollama:claude-haiku-5.5", keys: KeyStore()) }
        let watch = Task.detached { () -> Set<String> in
            var seen: Set<String> = []
            while !Task.isCancelled {
                seen.formUnion(Self.connections())
                try? await Task.sleep(for: .milliseconds(1))
            }
            return seen
        }
        let end = await bench.run("write a list")
        #expect(end.ending == .completed("ok") && end.sendingTo == nil && server.requests.withLock { $0 } == 1)
        try await Task.sleep(for: .milliseconds(200)) // whatever might be sent afterwards
        watch.cancel()
        let seen = await watch.value
        #expect(seen.contains { $0.hasSuffix("> 127.0.0.1:11434") })
        // Foundation's `Process`, which another test uses, talks to itself: both ends are ours.
        let elsewhere = seen.filter { !seen.contains($0.components(separatedBy: " > ").reversed().joined(separator: " > ")) }
        #expect(elsewhere.isEmpty, "\(elsewhere)")
    }

    /// "from > to" for each socket of this process that has another end.
    static func connections() -> Set<String> {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: "/proc/self/fd")) ?? []
        let mine = Set(files.compactMap { try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/fd/\($0)") }.filter { $0.hasPrefix("socket:[") }.map { String($0.dropFirst(8).dropLast()) })
        func address(_ hex: Substring) -> String {
            let parts = hex.split(separator: ":"), port = Int(parts[1], radix: 16)!
            guard parts[0].count == 8 else { return "\(parts[0]):\(port)" }
            return stride(from: 6, through: 0, by: -2).map { i in String(Int(parts[0].dropFirst(i).prefix(2), radix: 16)!) }.joined(separator: ".") + ":\(port)"
        }
        var out: Set<String> = []
        for table in ["tcp", "tcp6", "udp", "udp6"] {
            for line in ((try? String(contentsOfFile: "/proc/self/net/\(table)", encoding: .utf8)) ?? "").split(separator: "\n").dropFirst() {
                let fields = line.split(separator: " ")
                guard fields.count > 9, mine.contains(String(fields[9])), !fields[2].hasSuffix(":0000") else { continue }
                out.insert("\(address(fields[1])) > \(address(fields[2]))")
            }
        }
        return out
    }
    #endif
}

#if os(Linux)
/// Ollama, as far as one task needs it: every request is answered with "finish".
private final class LocalModel: Sendable {
    let requests = Mutex(0)
    private let listener: Int32

    init?(port: UInt16) {
        listener = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        var on: Int32 = 1, address = sockaddr_in()
        setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &on, 4)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let fd = listener
        guard withUnsafePointer(to: &address, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) == 0 } }), listen(fd, 4) == 0 else {
            close(fd)
            return nil
        }
        Thread.detachNewThread { [weak self] in
            while case let client = accept(fd, nil, nil), client >= 0 {
                self?.serve(client)
                close(client)
            }
        }
    }

    deinit { shutdown(listener, Int32(SHUT_RDWR)); close(listener) }

    private func serve(_ client: Int32) {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536), wanted = Int.max
        while data.count < wanted {
            let n = recv(client, &buffer, buffer.count, 0)
            guard n > 0 else { return }
            data += buffer[..<n]
            if wanted == .max, let head = data.range(of: Data("\r\n\r\n".utf8)) {
                let text = String(decoding: data[..<head.lowerBound], as: UTF8.self).lowercased()
                wanted = head.upperBound + (text.components(separatedBy: "content-length: ").dropFirst().first.flatMap { Int($0.prefix { $0.isNumber }) } ?? 0)
            }
        }
        requests.withLock { $0 += 1 }
        Thread.sleep(forTimeInterval: 0.1) // long enough to be seen
        let call = #"{"choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"c1","type":"function","function":{"name":"finish","arguments":"{\"summary\":\"ok\"}"}}]},"finish_reason":null}]}"#
        let body = "data: \(call)\n\ndata: {\"choices\":[{\"index\":0,\"delta\":{},\"finish_reason\":\"tool_calls\"}]}\n\ndata: [DONE]\n\n"
        let reply = Array("HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\ncontent-length: \(body.utf8.count)\r\nconnection: close\r\n\r\n\(body)".utf8)
        _ = send(client, reply, reply.count, Int32(MSG_NOSIGNAL))
    }
}
#endif
