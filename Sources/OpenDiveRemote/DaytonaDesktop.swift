import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import OpenDiveCore
import Synchronization

/// One Chromium window on a Linux desktop in the cloud. The work happens in `desktop.py` inside the
/// sandbox; this side translates, and keeps the round number that makes `releaseAll` a barrier.
public final class DaytonaDesktop: DesktopDriver {
    /// Where the time of an observation went: tree, capture, encode or network.
    public struct Timing: Sendable { public var stage: String, time: Duration }

    /// Nil for a helper on this machine.
    private let cloud: (daytona: Daytona, sandbox: Daytona.Sandbox)?
    private let helper: Endpoint
    private let onTiming: @Sendable (Timing) -> Void

    private struct State {
        var round = 0
        /// Comes with every observation, which saves a round trip. Used once, and void after an action.
        var fingerprint: Fingerprint?
        var isFresh = false
    }
    private let state = Mutex(State())
    private static let port = 8901, sitePort = 8900
    private let screen: Size

    /// Creates a sandbox, uploads the folder `site`, runs its `server.py` and shows the page full screen.
    public static func start(_ daytona: Daytona, site: URL,
                             onTiming: @escaping @Sendable (Timing) -> Void = { _ in }) async throws -> DaytonaDesktop {
        let box = try await daytona.create()
        do {
            async let desktop: Void = daytona.startDesktop(box)
            var files = ["/tmp/desktop.py": Data(PackageResources.desktop_py)]
            for file in try FileManager.default.contentsOfDirectory(at: site, includingPropertiesForKeys: nil) where !file.hasDirectoryPath {
                files["/tmp/site/\(file.lastPathComponent)"] = try Data(contentsOf: file)
            }
            try await daytona.upload(files, to: box)
            try await desktop
            // The desktop's own session bus is where Chromium looks for accessibility.
            try await daytona.run("""
                export DISPLAY=:0 $(tr '\\0' '\\n' < /proc/$(pgrep -o xfce4-session)/environ | grep ^DBUS_SESSION_BUS_ADDRESS)
                (setsid nohup /usr/bin/python3 /tmp/site/server.py \(sitePort) >/tmp/site.log 2>&1 &)
                (setsid nohup /usr/bin/python3 /tmp/desktop.py \(port) >/tmp/desktop.log 2>&1 &)
                """, in: box)
            let desk = DaytonaDesktop((daytona, box), Endpoint(try await daytona.link(box.id, port: port)), Size(width: 1024, height: 768), onTiming)
            try await desk.restart()
            return desk
        } catch {
            try? await daytona.delete(box.id)
            throw error
        }
    }

    /// Drives the browser that is open already on this machine's own display, where `desktop.py` runs at that port.
    public static func attach(port: Int, onTiming: @escaping @Sendable (Timing) -> Void = { _ in }) async throws -> DaytonaDesktop {
        struct Found: Decodable, Sendable { var size: [Double] }
        let helper = Endpoint(url: URL(string: "http://127.0.0.1:\(port)")!, headers: [:])
        let found: Found = try await helper.retrying(for: .seconds(15)) { try await $0.post("attach", [String: String](), timeout: 30) }
        return DaytonaDesktop(nil, helper, Size(width: found.size[0], height: found.size[1]), onTiming)
    }

    private init(_ cloud: (Daytona, Daytona.Sandbox)?, _ helper: Endpoint, _ screen: Size, _ onTiming: @escaping @Sendable (Timing) -> Void) {
        self.cloud = cloud
        self.helper = helper
        self.screen = screen
        self.onTiming = onTiming
    }

    /// Starts the browser again in a new profile, for when the last task closed or broke it.
    public func restart() async throws {
        let page = ["url": "http://127.0.0.1:\(Self.sitePort)/"]
        let _: Empty = try await helper.retrying(for: .seconds(15)) { try await $0.post("open", page, timeout: 40) }
    }

    /// Address and headers for reaching the site's server from here.
    public func siteLink() async throws -> (url: URL, headers: [String: String]) {
        guard let cloud else { throw RemoteError("this desktop has no site of ours") }
        let link = Endpoint(try await cloud.daytona.link(cloud.sandbox.id, port: Self.sitePort))
        return (link.url, link.headers)
    }

    public func shutDown() async throws { if let cloud { try await cloud.daytona.delete(cloud.sandbox.id) } }

    // MARK: Seeing

    public func observe(_ detail: ObservationDetail) async throws -> Snapshot {
        let started = ContinuousClock.now
        var image: Size?
        if case .full(let limits) = detail {
            image = Viewport.fittedImageSize(for: screen, maxLongEdge: limits.maxLongEdge, maxPixels: limits.maxPixels)
        }
        let body = image.map { ["image": [Int($0.width), Int($0.height)]] } ?? [:]
        let seen: Observation = try await helper.retrying { try await $0.post("observe", body) }
        let snapshot = try seen.snapshot(image: image)
        state.withLock { $0.fingerprint = seen.print; $0.isFresh = true }
        for (stage, ms) in seen.ms { onTiming(Timing(stage: stage, time: .milliseconds(ms))) }
        onTiming(Timing(stage: "network", time: started.duration(to: .now) - .milliseconds(seen.ms.values.reduce(0, +))))
        return snapshot
    }

    public func fingerprint() async throws -> Fingerprint? {
        let ready = state.withLock { s -> Fingerprint?? in
            guard s.isFresh else { return nil }
            s.isFresh = false
            return .some(s.fingerprint)
        }
        if let ready { return ready }
        let seen: Observation = try await helper.retrying { try await $0.post("observe", [String: String]()) }
        return seen.print
    }

    // MARK: Acting

    public func perform(_ action: Action, in snapshot: Snapshot) async throws {
        try Task.checkCancellation()
        if case .wait(let ms) = action { return try await Task.sleep(for: .milliseconds(min(max(ms, 0), 10_000))) }
        guard var order = try Order(action, in: snapshot) else { return }
        let round = state.withLock { s in s.isFresh = false; return s.round }
        (order.round, order.generation) = (round, snapshot.generation)
        try await withTaskCancellationHandler { [order] in
            let reply = try await helper.exchange("perform", order, timeout: order.timeout)
            guard case .refused(let kind, let message) = reply else { return }
            switch kind {
            case "cancelled": throw CancellationError()
            case "stale": throw DriverError.staleElement(action.target?.element ?? ElementID(generation: snapshot.generation, index: -1))
            case "changed": throw DriverError.targetChanged(message)
            case "partly": throw DriverError.partlyDone(message)
            case "missing": throw DriverError.noSuchTarget
            case "secure": throw DriverError.secureInputActive
            case "unsupported": throw DriverError.unsupported(message)
            default: throw RemoteError("the desktop helper: \(message)")
            }
        } onCancel: {
            // Closing the connection does not stop the helper. Ends only the round this action was in, not a later one.
            let next = state.withLock { s -> Int? in
                guard s.round == round else { return nil }
                s.round += 1
                return s.round
            }
            if let next { Task { await release(next) } }
        }
    }

    public func releaseAll() async {
        let round = state.withLock { s in s.round += 1; return s.round }
        // A task of its own, because the caller may already be cancelled.
        await Task { await release(round) }.value
    }

    /// If the sandbox cannot be reached at all, nothing here can stop it; a perform then ends by itself.
    private func release(_ round: Int) async {
        for _ in 0..<5 {
            if (try? await helper.post("release", ["round": round], timeout: 3) as Empty) != nil { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
}

struct Empty: Decodable {}

/// A port of the sandbox, reached through Daytona's proxy.
struct Endpoint: Sendable {
    let url: URL
    let headers: [String: String]

    init(url: URL, headers: [String: String]) { (self.url, self.headers) = (url, headers) }
    init(_ link: Daytona.Link) {
        url = URL(string: link.url)!
        headers = link.token.map { ["x-daytona-preview-token": $0] } ?? [:]
    }

    enum Reply: Sendable { case ok(Data), refused(String, String) }
    private struct Refusal: Decodable { var kind: String, message: String }

    func exchange(_ path: String, _ body: some Encodable & Sendable, timeout: Double = 20) async throws -> Reply {
        var r = URLRequest(url: url.appending(path: path), timeoutInterval: timeout)
        r.httpMethod = "POST"
        for (name, value) in headers { r.setValue(value, forHTTPHeaderField: name) }
        r.httpBody = try JSONEncoder().encode(body)
        let (data, status) = try await HTTP.exchange(r)
        if status == 200 { return .ok(data) }
        guard let refusal = try? JSONDecoder().decode(Refusal.self, from: data) else { throw RemoteError("/\(path): HTTP \(status)") }
        return .refused(refusal.kind, refusal.message)
    }

    func post<T: Decodable>(_ path: String, _ body: some Encodable & Sendable, timeout: Double = 20) async throws -> T {
        switch try await exchange(path, body, timeout: timeout) {
        case .ok(let data): return try JSONDecoder().decode(T.self, from: data)
        case .refused(_, let message): throw RemoteError("/\(path): \(message)")
        }
    }

    /// Only for requests that change nothing, or may safely happen twice.
    func retrying<T: Sendable>(for patience: Duration = .seconds(5), _ work: @Sendable (Endpoint) async throws -> T) async throws -> T {
        let deadline = ContinuousClock.now + patience
        while true {
            do { return try await work(self) } catch let error as RemoteError {
                guard ContinuousClock.now < deadline else { throw error }
                try await Task.sleep(for: .milliseconds(200))
            }
        }
    }
}

extension Target {
    var element: ElementID? { if case .element(let id) = self { id } else { nil } }
}
