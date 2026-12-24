import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Something outside the task went wrong: the network, the sandbox or the helper inside it.
public struct RemoteError: Error, Sendable, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

/// The few parts of Daytona's REST API a test desktop needs, taken from the source of the `daytona` Python package.
public struct Daytona: Sendable {
    private let key: String
    /// Replaced in tests, which must not create anything.
    private let send: @Sendable (URLRequest) async throws -> Data
    private static let api = URL(string: "https://app.daytona.io/api")!
    /// On every sandbox we create. Other projects share the account, so nothing without them may be touched.
    public static let labels = ["project": "open-dive", "task": "P1-E"]

    public init?(environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard let key = environment["DAYTONA_API_KEY"], !key.isEmpty else { return nil }
        self.init(key: key, send: HTTP.send)
    }

    init(key: String, send: @escaping @Sendable (URLRequest) async throws -> Data) {
        self.key = key
        self.send = send
    }

    struct Sandbox: Decodable, Sendable { var id: String, state: String?, toolboxProxyUrl: String? }
    struct Link: Decodable, Sendable { var url: String, token: String? }

    /// The smallest snapshot, with one core and 1 GiB. The account may use 10 GiB at once, so bigger ones cost parallel runs.
    func create(snapshot: String = "daytona-small", minutes: Int = 30) async throws -> Sandbox {
        struct Body: Encodable { var snapshot: String, labels: [String: String], autoStopInterval: Int, autoDeleteInterval: Int }
        // Deleted as soon as it stops, so a crash here cannot leave one running up a bill.
        let body = Body(snapshot: snapshot, labels: Self.labels, autoStopInterval: minutes, autoDeleteInterval: 0)
        // Not cancelled along with us: a request given up halfway may still create one, and nobody would know its name.
        var box: Sandbox = try await Task { try await call("POST", "sandbox", body) }.value
        do {
            let deadline = ContinuousClock.now + .seconds(60)
            while box.state != "started" {
                guard ContinuousClock.now < deadline else { throw RemoteError("the sandbox did not start") }
                try await Task.sleep(for: .milliseconds(200))
                box = try await call("GET", "sandbox/\(box.id)")
            }
            try Task.checkCancellation()
            return box
        } catch {
            try? await delete(box.id)
            throw error
        }
    }

    /// Finishes even when the caller has been cancelled, or the sandbox would run on.
    func delete(_ id: String) async throws {
        _ = try await Task { try await send(request("DELETE", Self.api.appending(path: "sandbox/\(id)"))) }.value
    }

    func link(_ id: String, port: Int) async throws -> Link { try await call("GET", "sandbox/\(id)/ports/\(port)/preview-url") }

    func toolbox(_ box: Sandbox, _ path: String) -> URL {
        URL(string: box.toolboxProxyUrl ?? "https://proxy.app.daytona.io/toolbox")!.appending(path: box.id).appending(path: path)
    }

    func startDesktop(_ box: Sandbox) async throws { _ = try await send(request("POST", toolbox(box, "computeruse/start"), timeout: 60)) }

    func run(_ command: String, in box: Sandbox) async throws {
        struct Body: Encodable { var command: String, timeout: Int }
        struct Reply: Decodable { var exitCode: Int, result: String }
        var r = request("POST", toolbox(box, "process/execute"), timeout: 40)
        r.httpBody = try JSONEncoder().encode(Body(command: command, timeout: 30))
        let reply = try JSONDecoder().decode(Reply.self, from: try await send(r))
        guard reply.exitCode == 0 else { throw RemoteError("exit code \(reply.exitCode): \(reply.result.suffix(500))") }
    }

    func upload(_ files: [String: Data], to box: Sandbox) async throws {
        let boundary = "opendive-\(UUID().uuidString)"
        var body = Data()
        for (i, file) in files.enumerated() {
            body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"files[\(i)].path\"\r\n\r\n\(file.key)\r\n".utf8)
            body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"files[\(i)].file\"; filename=\"\(file.key)\"\r\n".utf8)
            body += Data("Content-Type: application/octet-stream\r\n\r\n".utf8) + file.value + Data("\r\n".utf8)
        }
        body += Data("--\(boundary)--\r\n".utf8)
        var r = request("POST", toolbox(box, "files/bulk-upload"), timeout: 60)
        r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        r.httpBody = body
        _ = try await send(r)
    }

    private func request(_ method: String, _ url: URL, timeout: Double = 30) -> URLRequest {
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = method
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return r
    }

    private func call<T: Decodable>(_ method: String, _ path: String, _ body: (any Encodable)? = nil) async throws -> T {
        var r = request(method, Self.api.appending(path: path))
        if let body { r.httpBody = try JSONEncoder().encode(body) }
        return try JSONDecoder().decode(T.self, from: try await send(r))
    }
}

/// One session for everything, so connections stay open: a new one costs three round trips.
public enum HTTP {
    static let session = URLSession(configuration: .ephemeral)

    /// The body of a 2xx reply. Throws `CancellationError` when the task is cancelled, whatever URLSession calls it.
    public static func send(_ request: URLRequest) async throws -> Data {
        let (data, status) = try await exchange(request)
        guard (200..<300).contains(status) else {
            throw RemoteError("\(request.httpMethod ?? "GET") \(request.url?.path() ?? ""): HTTP \(status) \(String(decoding: data.prefix(300), as: UTF8.self))")
        }
        return data
    }

    static func exchange(_ request: URLRequest) async throws -> (Data, Int) {
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            try Task.checkCancellation()
            throw RemoteError("\(request.url?.path() ?? ""): \((error as? URLError).map { "network error \($0.code.rawValue)" } ?? "\(error)")")
        }
    }
}
