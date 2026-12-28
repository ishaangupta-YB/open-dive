import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// A web server on this machine that answers from a script, so that streaming, dropped connections and
/// redirects are tested through the real network stack.
final class MiniServer: @unchecked Sendable {
    enum Step: Sendable { case send(Data), pause(milliseconds: Int), hang }
    struct Reply: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var steps: [Step]
        /// Sends `body` in pieces of `size` bytes.
        static func stream(_ body: Data, pieces size: Int = 700) -> Reply {
            Reply(steps: stride(from: 0, to: body.count, by: size).map { .send(Data(body.dropFirst($0).prefix(size))) })
        }
        static func error(_ status: Int, _ body: String = "", headers: [String: String] = [:]) -> Reply { Reply(status: status, headers: headers, steps: [.send(Data(body.utf8))]) }
    }
    struct Request: Sendable { var line = ""; var headers: [String: String], body: Data }

    let port: UInt16
    private let listener: Int32
    private let lock = NSLock()
    private var script: [Reply]
    private var _requests: [Request] = []
    private var _hangUps = 0
    var requests: [Request] { lock.withLock { _requests } }
    /// Replies that ended because the client closed the connection.
    var hangUps: Int { lock.withLock { _hangUps } }

    /// The last reply repeats.
    init(_ script: [Reply]) throws {
        self.script = script
        #if canImport(Glibc)
        listener = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        listener = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let fd = listener
        let ok = withUnsafeMutablePointer(to: &address) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) == 0 && listen(fd, 16) == 0 && getsockname(fd, $0, &size) == 0 }
        }
        guard ok else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        port = UInt16(bigEndian: address.sin_port)
        Thread.detachNewThread { [weak self] in
            while true {
                let client = accept(fd, nil, nil)
                guard client >= 0, let server = self else { return }
                Thread.detachNewThread { server.serve(client); close(client) }
            }
        }
    }

    deinit { shutdown(listener, Int32(SHUT_RDWR)); close(listener) }

    private func serve(_ client: Int32) {
        #if !canImport(Glibc)
        var on: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
        guard let request = read(client) else { return }
        let reply: Reply = lock.withLock {
            _requests.append(request)
            return script.count > 1 ? script.removeFirst() : script[0]
        }
        var head = "HTTP/1.1 \(reply.status) Test\r\ncontent-type: text/event-stream\r\nconnection: close\r\ntransfer-encoding: chunked\r\n"
        for (name, value) in reply.headers { head += "\(name): \(value)\r\n" }
        guard write(client, Data((head + "\r\n").utf8)) else { return }
        for step in reply.steps {
            switch step {
            case .send(let data): guard write(client, Data("\(String(data.count, radix: 16))\r\n".utf8) + data + Data("\r\n".utf8)) else { return hungUp() }
            case .pause(let ms): Thread.sleep(forTimeInterval: Double(ms) / 1000)
            case .hang:
                var byte: UInt8 = 0
                _ = recv(client, &byte, 1, 0) // returns when the client goes away
                return hungUp()
            }
        }
        _ = write(client, Data("0\r\n\r\n".utf8))
    }

    private func hungUp() { lock.withLock { _hangUps += 1 } }

    private func read(_ client: Int32) -> Request? {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
        var headers: [String: String]?, line = ""
        while true {
            if headers == nil, let end = data.range(of: Data("\r\n\r\n".utf8)) {
                let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
                line = lines.first ?? ""
                headers = Dictionary(lines.dropFirst().compactMap { line in
                    line.firstIndex(of: ":").map { (line[..<$0].lowercased(), line[line.index(after: $0)...].trimmingCharacters(in: .whitespaces)) }
                }) { a, _ in a }
                data = Data(data[end.upperBound...])
            }
            if let headers, data.count >= Int(headers["content-length"] ?? "") ?? 0 { return Request(line: line, headers: headers, body: data) }
            let n = recv(client, &buffer, buffer.count, 0)
            guard n > 0 else { return nil }
            data += buffer[..<n]
        }
    }

    private func write(_ client: Int32, _ data: Data) -> Bool {
        #if canImport(Glibc)
        let flags = Int32(MSG_NOSIGNAL)
        #else
        let flags: Int32 = 0
        #endif
        return data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let n = send(client, bytes.baseAddress! + sent, bytes.count - sent, flags)
                guard n > 0 else { return false }
                sent += n
            }
            return true
        }
    }
}
