import CoreMedia
import OpenDiveCore
import ScreenCaptureKit
import Synchronization

/// What a display showed at one moment.
struct Frame: @unchecked Sendable { // the pixels are never written after ScreenCaptureKit hands them over
    let pixels: CVPixelBuffer
    let viewport: Viewport
    /// The screen still looked like this then, even if the pixels were drawn earlier.
    var shownAt: Moment
    /// What was redrawn lately and when, in screen points.
    var changes: [Change]
    typealias Change = (at: Moment, area: Rect<ScreenSpace>)

    /// Keeps the latest changes. What is forgotten counts as a change of the whole screen.
    static func log(_ old: [Change], adding new: [Change], on screen: Rect<ScreenSpace>) -> [Change] {
        let all = old + new
        guard let forgotten = all.dropLast(64).last else { return all }
        return [(forgotten.at, screen)] + all.suffix(64)
    }

    func changes(since t: Moment) -> [Rect<ScreenSpace>] { changes.filter { $0.at > t }.map(\.area) }
}

enum CaptureError: Error { case timedOut, backingOff, cannotHide, noFrame }

/// A running capture of one display. It reports every refresh, also the ones where nothing changed, which
/// is what makes it possible to say that an old picture is still true.
final class ScreenStream: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable { // everything but `state` is set before use
    struct Setup: Hashable, Sendable {
        var display: CGDirectDisplayID, area: Rect<ScreenSpace>, limits: ImageLimits
        /// Apps and windows left out of the picture.
        var apps: Set<pid_t>, windows: Set<UInt32>
    }
    /// `single` is the last picture from the other route, forgotten as soon as the stream speaks again.
    private struct State { var frame: Frame?; var single: Frame?; var isStopped = false }

    let setup: Setup
    private var stream: SCStream?
    private var filter: SCContentFilter?
    private var image = Size(width: 0, height: 0)
    private let config = SCStreamConfiguration()
    private let state = Mutex(State())

    private init(_ setup: Setup) { self.setup = setup }

    /// Throws `cannotHide` rather than starting when something that must stay private could be seen.
    static func start(_ setup: Setup) async throws -> ScreenStream {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == setup.display }) else { throw CaptureError.noFrame }
        let apps = content.applications.filter { setup.apps.contains($0.processID) }
        let windows = content.windows.filter { setup.windows.contains($0.windowID) && !setup.apps.contains($0.owningApplication?.processID ?? 0) }
        let present = Set(WindowServer.windows().map(\.processID))
        guard Set(apps.map(\.processID)).isSuperset(of: setup.apps.intersection(present)) else { throw CaptureError.cannotHide }

        let me = ScreenStream(setup), filter = SCContentFilter(display: display, excludingApplications: apps, exceptingWindows: windows)
        let area = Rect<ScreenSpace>(display.frame), scale = Double(filter.pointPixelScale)
        let size = Viewport.fittedImageSize(for: Size(width: area.size.width * scale, height: area.size.height * scale),
                                            maxLongEdge: setup.limits.maxLongEdge, maxPixels: setup.limits.maxPixels)
        me.image = size
        me.filter = filter
        me.config.width = Int(size.width)
        me.config.height = Int(size.height)
        me.config.preservesAspectRatio = false // otherwise rounding adds bars, and every coordinate is slightly off
        me.config.showsCursor = false
        me.config.pixelFormat = kCVPixelFormatType_32BGRA
        me.config.colorSpaceName = CGColorSpace.sRGB
        me.config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        me.config.queueDepth = 4
        let stream = SCStream(filter: filter, configuration: me.config, delegate: me)
        try stream.addStreamOutput(me, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames", qos: .userInteractive))
        me.stream = stream
        try await stream.startCapture()
        // Whoever asked may have given up meanwhile, and must not leave a capture behind.
        if Task.isCancelled { me.stop(); throw CancellationError() }
        return me
    }

    var isStopped: Bool { state.withLock { $0.isStopped } }

    /// The newest frame once it shows the screen at `after` or later. Nil when it does not come in time.
    func frame(after: Moment, within milliseconds: UInt64) async throws -> Frame? {
        let deadline = Moment.now + milliseconds
        while !isStopped, Moment.now < deadline {
            if let frame = state.withLock({ $0.frame }), frame.shownAt >= after { return frame }
            try await Task.sleep(for: .milliseconds(1), tolerance: .zero)
        }
        return nil
    }

    /// A single picture through another route, for when the stream is silent, as on a virtual Mac whenever nothing
    /// moves. What differs from the picture before is what has changed.
    func snapshot() async throws -> Frame {
        guard let filter else { throw CaptureError.noFrame }
        let before = Moment.now
        let sample = try await SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: config)
        // Unlike a frame of the stream, a single picture does not say which part of the desktop it shows. It is the whole
        // display as it was set up, unless that has changed meanwhile.
        guard let pixels = sample.imageBuffer, Rect<ScreenSpace>(CGDisplayBounds(setup.display)) == setup.area,
              let viewport = viewport(of: Self.info(sample)) ?? Viewport(screen: setup.area, image: image) else { throw CaptureError.noFrame }
        let now = Moment.now, last = state.withLock { ($0.frame, $0.single) }
        var changes = [(at: now, area: viewport.screen)]
        // The later of the two is `single`: it is forgotten when the stream has something new.
        if let old = last.1 ?? last.0, old.viewport == viewport, let areas = Self.difference(old.pixels, pixels) {
            changes = Frame.log(old.changes, adding: areas.map { (now, viewport.toScreen($0)) }, on: viewport.screen)
        }
        let frame = Frame(pixels: pixels, viewport: viewport, shownAt: before, changes: changes)
        state.withLock { if !$0.isStopped, $0.frame?.pixels === last.0?.pixels { $0.single = frame } }
        return frame
    }

    /// Where two pictures differ, as one box or none. Nil when they cannot be compared.
    static func difference(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> [CGRect]? {
        CVPixelBufferLockBaseAddress(a, .readOnly)
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(a, .readOnly); CVPixelBufferUnlockBaseAddress(b, .readOnly) }
        let width = CVPixelBufferGetWidth(a), height = CVPixelBufferGetHeight(a)
        guard width == CVPixelBufferGetWidth(b), height == CVPixelBufferGetHeight(b), let p = CVPixelBufferGetBaseAddress(a), let q = CVPixelBufferGetBaseAddress(b) else { return nil }
        var left = width, right = 0, top = height, bottom = 0
        for y in 0..<height {
            let r = p + y * CVPixelBufferGetBytesPerRow(a), s = q + y * CVPixelBufferGetBytesPerRow(b)
            guard memcmp(r, s, width * 4) != 0 else { continue }
            let one = r.assumingMemoryBound(to: UInt32.self), two = s.assumingMemoryBound(to: UInt32.self)
            // Only what would make the box wider needs a look, so this stays quick when everything changed.
            if let x = (0..<left).first(where: { one[$0] != two[$0] }) { left = x }
            if let x = (right..<width).last(where: { one[$0] != two[$0] }) { right = x + 1 }
            top = min(top, y)
            bottom = y + 1
        }
        return bottom == 0 ? [] : [CGRect(x: left, y: top, width: max(right - left, 1), height: bottom - top)]
    }

    private static func info(_ sample: CMSampleBuffer) -> [SCStreamFrameInfo: Any] {
        (CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first ?? [:]
    }

    /// Every frame says which part of the desktop it shows. A display can change size under a running
    /// stream, and masks for the old size would be painted in the wrong place.
    private func viewport(of info: [SCStreamFrameInfo: Any]) -> Viewport? {
        (info[.screenRect] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0 as CFDictionary) }.flatMap { Viewport(screen: Rect($0), image: image) }
    }

    /// Does not wait: ScreenCaptureKit may never answer.
    func stop() {
        state.withLock { $0 = State(isStopped: true) }
        nonisolated(unsafe) let old = stream
        Task.detached { try? await old?.stopCapture() }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) { state.withLock { $0 = State(isStopped: true) } }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        let info = Self.info(sample)
        guard let raw = info[.status] as? Int, let status = SCFrameStatus(rawValue: raw), let ticks = info[.displayTime] as? UInt64 else { return }
        let shownAt = Moment(ticks: ticks)
        switch status {
        case .complete, .started:
            guard let pixels = sample.imageBuffer, let viewport = viewport(of: info) else { return }
            let areas = (info[.dirtyRects] as? [CFDictionary])?.compactMap { CGRect(dictionaryRepresentation: $0) }.map(viewport.toScreen) ?? [viewport.screen]
            let new = Frame(pixels: pixels, viewport: viewport, shownAt: shownAt, changes: areas.map { (shownAt, $0) })
            state.withLock { s in
                guard !s.isStopped else { return }
                // Nobody saw what changed before the first frame.
                let old = s.frame?.changes ?? [(shownAt, viewport.screen)]
                s.frame = new
                s.single = nil
                s.frame?.changes = Frame.log(old, adding: new.changes, on: viewport.screen)
            }
        case .idle: state.withLock { $0.frame?.shownAt = shownAt }
        case .blank, .suspended, .stopped: state.withLock { $0.frame = nil; $0.single = nil }
        @unknown default: break
        }
    }
}

/// Decides when a capture runs: from the first request until a few seconds after the last one.
actor ScreenCapture {
    /// Longer than most models think between two looks. A restart costs about a tenth of a second.
    private static let idle: UInt64 = 3_000
    private var stream: ScreenStream?
    private var starting: (setup: ScreenStream.Setup, task: Task<ScreenStream, any Error>)?
    private var lastUse = Moment.now
    private var wasSilent = false
    private var failures = 0
    private var retryAt = Moment(nanoseconds: 0)

    var isRunning: Bool { stream.map { !$0.isStopped } ?? false }

    /// A frame that shows the screen at `after` or later. `limits` nil takes whatever size is running, and is for
    /// hints that are not worth waiting for. Otherwise a first failure is tried again: after a display is unplugged
    /// ScreenCaptureKit stalls now and then, and a fresh stream works.
    func frame(of display: CGDirectDisplayID, area: Rect<ScreenSpace>, limits: ImageLimits?, hiding apps: Set<pid_t>, windows: Set<UInt32>, after: Moment) async throws -> Frame {
        do { return try await oneFrame(of: display, area: area, limits: limits, hiding: apps, windows: windows, after: after) } catch let error as CaptureError {
            let now = Moment.now
            guard limits != nil, retryAt < now + 300 else { throw error }
            if retryAt > now { try await Task.sleep(for: .nanoseconds(Int64(retryAt.nanoseconds - now.nanoseconds))) }
            return try await oneFrame(of: display, area: area, limits: limits, hiding: apps, windows: windows, after: after)
        }
    }

    private func oneFrame(of display: CGDirectDisplayID, area: Rect<ScreenSpace>, limits: ImageLimits?, hiding apps: Set<pid_t>, windows: Set<UInt32>, after: Moment) async throws -> Frame {
        // Whoever was cancelled no longer needs it, and must not start a capture that was just stopped.
        try Task.checkCancellation()
        lastUse = .now
        let setup = ScreenStream.Setup(display: display, area: area, limits: limits ?? stream?.setup.limits ?? .standard, apps: apps, windows: windows)
        let stream = try await running(setup)
        // Frames come within two or three refreshes, or not at all. A stream that was silent last time gets less.
        if let frame = try await stream.frame(after: after, within: wasSilent ? 12 : 60) {
            wasSilent = false
            return frame
        }
        wasSilent = true
        if stream.isStopped { throw CaptureError.noFrame }
        do { return try await bounded(.milliseconds(500)) { try await stream.snapshot() } } catch {
            stop()
            throw failed(error)
        }
    }

    func stop() {
        starting?.task.cancel()
        starting = nil
        stream?.stop()
        stream = nil
    }

    private func running(_ setup: ScreenStream.Setup) async throws -> ScreenStream {
        // Hiding more than asked is fine. Hiding less is not.
        if let stream, !stream.isStopped, stream.setup.display == setup.display, stream.setup.area == setup.area, stream.setup.limits == setup.limits,
           stream.setup.apps.isSuperset(of: setup.apps), stream.setup.windows == setup.windows { return stream }
        if let starting, starting.setup == setup { return try await starting.task.value }
        // Asking ScreenCaptureKit without the permission makes macOS show its prompt, every time.
        guard Permissions.screenRecording else { throw DriverError.permissionLost("Screen Recording") }
        guard Moment.now >= retryAt else { throw CaptureError.backingOff }
        stop()
        let task = Task { try await bounded(.seconds(2)) { try await ScreenStream.start(setup) } }
        starting = (setup, task)
        do {
            let new = try await task.value
            guard starting?.setup == setup, !task.isCancelled else { new.stop(); throw CancellationError() } // stopped or replaced meanwhile
            starting = nil
            stream = new
            failures = 0
            Task { [weak self] in while await self?.stopIfIdle() == false { try? await Task.sleep(for: .milliseconds(500)) } }
            return new
        } catch {
            if starting?.setup == setup { starting = nil }
            // Being stopped is not a failure.
            throw error is CancellationError ? CaptureError.noFrame : failed(error)
        }
    }

    /// Waits longer after every failure, so a broken or refused capture is never asked for in a loop.
    private func failed(_ error: any Error) -> any Error {
        failures += 1
        let isRefused = (error as? SCStreamError)?.code == .userDeclined
        let wait: UInt64 = (isRefused ? 30_000 : 250) << UInt64(min(failures - 1, 8))
        retryAt = .now + min(wait, 600_000)
        return isRefused ? DriverError.permissionLost("Screen Recording") : CaptureError.noFrame
    }

    private func stopIfIdle() -> Bool {
        guard let stream, !stream.isStopped else { return true }
        guard Moment.now > lastUse + Self.idle else { return false }
        stop()
        return true
    }
}

/// ScreenCaptureKit calls can hang for good, so none is awaited without a limit.
func bounded<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    let (stream, out) = AsyncThrowingStream.makeStream(of: T.self)
    let job = Task { do { out.yield(try await work()); out.finish() } catch { out.finish(throwing: error) } }
    let timer = Task { try await Task.sleep(for: limit); out.finish(throwing: CaptureError.timedOut) }
    defer { job.cancel(); timer.cancel() }
    for try await value in stream { return value }
    throw CancellationError()
}

extension Moment {
    /// From the units ScreenCaptureKit uses.
    init(ticks: UInt64) {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        self.init(nanoseconds: ticks * UInt64(base.numer) / UInt64(base.denom))
    }
}

extension Viewport {
    func toScreen(_ r: CGRect) -> Rect<ScreenSpace> {
        let a = toScreen(Point<ImageSpace>(x: r.minX, y: r.minY)), b = toScreen(Point<ImageSpace>(x: r.maxX, y: r.maxY))
        return Rect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
    func toImage(_ r: Rect<ScreenSpace>) -> CGRect {
        let a = toImage(r.origin), b = toImage(Point<ScreenSpace>(x: r.maxX, y: r.maxY))
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
}
