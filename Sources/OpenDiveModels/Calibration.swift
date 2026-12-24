import Foundation
import OpenDiveCore

/// Finds out how a model writes points: some count pixels, some use a grid of 1000, and few say so. It
/// is shown a picture with known targets and asked to click them. A wrong guess would click the wrong
/// thing with confidence, so anything unclear means no points at all, only element ids.
actor Calibration {
    static let shared = Calibration(file: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent(Brand.bundleID).appendingPathComponent("points.json"))

    private let file: URL?
    private var known: [String: CoordinateConvention]
    private var running: [String: Task<CoordinateConvention?, any Error>] = [:]

    /// Results are kept in `file`, which holds nothing private.
    init(file: URL?) {
        self.file = file
        known = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: CoordinateConvention].self, from: $0) } ?? [:]
    }

    /// Nil when the answer was not clear. That is remembered only until the app quits.
    func convention(for id: String, ask: @escaping @Sendable ([HistoryItem]) async throws -> [Point<ImageSpace>]) async throws -> CoordinateConvention? {
        if let found = known[id] { return found }
        let task = running[id] ?? Task { try await Self.measure(ask) }
        running[id] = task
        do {
            let found = try await task.value
            if let found, known[id] == nil {
                known[id] = found
                save()
            }
            return found
        } catch {
            running[id] = nil // a failed connection says nothing about the model
            throw error
        }
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(known) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic) // losing it only costs another measurement
    }

    // MARK: The test picture

    /// Neither side is near 1000, so that pixels and a grid of 1000 never look alike.
    static let size = Size(width: 1280, height: 800)
    static let targets: [(name: String, center: Point<ImageSpace>)] = [
        ("red", Point(x: 1100, y: 140)), ("green", Point(x: 160, y: 660)), ("blue", Point(x: 860, y: 520)),
    ]
    private static let half = 30.0
    private static let candidates: [CoordinateConvention] = [.imagePixels, .normalized(max: 1000), .normalized(max: 100), .normalized(max: 1)]

    static let picture: Screenshot = {
        let data = PNG.encode(width: Int(size.width), height: Int(size.height), palette: [(236, 236, 236), (214, 32, 32), (24, 150, 60), (32, 64, 214)]) { x, y in
            1 + (targets.firstIndex { abs(Double(x) - $0.center.x) <= half && abs(Double(y) - $0.center.y) <= half } ?? -1)
        }
        let area = Rect<ScreenSpace>(x: 0, y: 0, width: size.width, height: size.height)
        return Screenshot(data: data, mimeType: "image/png", viewport: Viewport(screen: area, image: size)!)
    }()

    static func question(_ names: [String]) -> [HistoryItem] {
        [.user("This is a test picture. Click the centre of the \(names.joined(separator: " square, then the centre of the ")) square"
            + (names.count > 1 ? ", with one click_at call for each, all in one reply." : " with click_at.")),
         .observation(Snapshot(generation: 1, app: AppInfo(bundleID: "test", name: "Test picture"), elements: [], screenshot: picture))]
    }

    private static func measure(_ ask: ([HistoryItem]) async throws -> [Point<ImageSpace>]) async throws -> CoordinateConvention? {
        var points = try await ask(question(targets.map(\.name)))
        if points.count < targets.count {
            // Some models make only one call per reply.
            points = []
            for target in targets { points += try await ask(question([target.name])).prefix(1) }
        }
        return judge(points)
    }

    /// The one convention that puts every point on its target. Nil if none or several do.
    static func judge(_ points: [Point<ImageSpace>]) -> CoordinateConvention? {
        guard points.count == targets.count, let viewport = picture.viewport as Viewport? else { return nil }
        let fitting = candidates.filter { candidate in
            zip(points, targets).allSatisfy { point, target in
                guard let hit = try? viewport.resolve(x: point.x, y: point.y, convention: candidate) else { return false }
                return abs(hit.x - target.center.x) <= half && abs(hit.y - target.center.y) <= half
            }
        }
        return fitting.count == 1 ? fitting[0] : nil
    }
}

/// A client for a model whose way of counting is not known yet. Measures it before the first turn.
struct CalibratingClient: ModelClient {
    let profile: ModelProfile
    let settings: ModelSettings
    let make: @Sendable (ModelSettings) -> ProviderClient
    var calibration = Calibration.shared

    func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        AsyncThrowingStream { out in
            let task = Task {
                do {
                    var measured = settings
                    measured.points = try await calibration.convention(for: settings.id, ask: ask)
                    for try await event in make(measured).next(history) { out.yield(event) }
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    /// Reads the raw numbers through the same prompt, tools and decoder as real work. A grid this large
    /// accepts whatever the model writes, and dividing by it again gives the numbers back.
    @Sendable private func ask(_ question: [HistoryItem]) async throws -> [Point<ImageSpace>] {
        let grid = 1_000_000.0
        var open = settings
        open.points = .normalized(max: grid)
        var points: [Point<ImageSpace>] = []
        for try await event in make(open).next(question) {
            guard case .action(.click(.point(let p), _, _, _), _) = event else { continue }
            points.append(Point(x: p.x / Calibration.size.width * grid, y: p.y / Calibration.size.height * grid))
        }
        return points
    }
}
