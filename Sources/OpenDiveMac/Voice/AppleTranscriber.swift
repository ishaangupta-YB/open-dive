@preconcurrency import AVFoundation
import OpenDiveCore
import OpenDiveVoice
import Speech
import Synchronization

/// Speech into text with what macOS has, on this Mac only. From macOS 26 that is SpeechAnalyzer, first with the model for
/// conversations and, where a Mac cannot run that one, with the model behind dictation. Before, or when neither is there,
/// SFSpeechRecognizer, which is told not to use Apple's servers and is not used where it could do nothing else.
public final class AppleTranscriber: Transcriber {
    public enum Engine: Sendable, Hashable { case conversation(Locale), dictation(Locale), recognizer(Locale) }

    /// Every change here is measured by itself: `eval/voice`.
    public struct Options: Sendable, Hashable {
        /// Words as early as possible. Apple calls the results "less accurate". Without it the first word came 16 ms later on the test
        /// Mac, and the last not at all (eval/results/voice-2026-12-27.md).
        public var isHasty: Bool
        public init(isHasty: Bool = false) { self.isHasty = isHasty }
    }

    private let language: Locale, options: Options
    /// What somebody is likely to name at this moment. Nobody passes any yet: on the test Mac it got no more commands right and cost 90 ms.
    private let names: @Sendable () async -> [String]
    private let chosen = Mutex<Engine?>(nil)
    /// The one that `prepare` found.
    public var engine: Engine? { chosen.withLock { $0 } }

    public init(language: Locale = Locale(identifier: Locale.preferredLanguages.first ?? "en-US"), options: Options = Options(), names: @escaping @Sendable () async -> [String] = { [] }) {
        (self.language, self.options, self.names) = (language, options, names)
    }

    /// Finds the best engine for the language. The first time macOS may have to load the model from Apple, or ask the person;
    /// nothing goes there. `mayAsk`: false takes only what is on this Mac and allowed already.
    public func choose(mayAsk: Bool = true) async throws {
        guard engine == nil else { return }
        var found: Engine?
        if #available(macOS 26, *) { found = await Self.analyzer(for: language, mayLoad: mayAsk) }
        try Task.checkCancellation()
        if found == nil { found = try await Self.recognizer(for: language, mayAsk: mayAsk) }
        chosen.withLock { $0 = found }
    }

    /// Gets the model into memory, or the first words would wait for it: seconds after a start.
    public func prepare() async throws {
        try await choose()
        // Quick when it is still there.
        let (quiet, end) = AsyncStream.makeStream(of: Sound.self)
        for _ in 0..<10 { end.yield(Sound(samples: Array(repeating: 0, count: 320))) }
        end.finish()
        for try await _ in transcribe(quiet) {}
        try Task.checkCancellation()
    }

    public func transcribe(_ sound: AsyncStream<Sound>) -> AsyncThrowingStream<Transcript, any Error> {
        AsyncThrowingStream { out in
            let task = Task { [engine, options, names] in
                let names = await names()
                do {
                    switch engine {
                    case .recognizer(let locale)?: try await Self.recognize(sound, in: locale, names, out)
                    case let engine?: if #available(macOS 26, *) { try await Self.analyze(sound, with: engine, options, names, out) }
                    case nil: throw VoiceProblem.failed("speech recognition was not ready")
                    }
                    out.finish()
                } catch is CancellationError { out.finish() } catch let problem as VoiceProblem { out.finish(throwing: problem) } catch {
                    out.finish(throwing: VoiceProblem.failed("speech cannot be turned into text (\(error.localizedDescription))"))
                }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: SpeechAnalyzer

    @available(macOS 26, *) private static func analyzer(for language: Locale, mayLoad: Bool) async -> Engine? {
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: language), await install(module(.conversation(locale), Options()).module, mayLoad) { return .conversation(locale) }
        if let locale = await DictationTranscriber.supportedLocale(equivalentTo: language), await install(module(.dictation(locale), Options()).module, mayLoad) { return .dictation(locale) }
        return nil
    }

    @available(macOS 26, *) private static func install(_ module: any SpeechModule, _ mayLoad: Bool) async -> Bool {
        do {
            if mayLoad, let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) { try await request.downloadAndInstall() }
            return await AssetInventory.status(forModules: [module]) == .installed
        } catch { return false }
    }

    @available(macOS 26, *) private struct Report: Sendable { var text: String, isFinal: Bool }

    @available(macOS 26, *) private static func module(_ engine: Engine, _ options: Options) -> (module: any SpeechModule, reports: @Sendable (@Sendable (Report) -> Void) async throws -> Void) {
        switch engine {
        case .conversation(let locale):
            let module = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: options.isHasty ? [.volatileResults, .fastResults] : [.volatileResults], attributeOptions: [])
            return (module, { report in for try await r in module.results { report(Report(text: String(r.text.characters), isFinal: r.isFinal)) } })
        case .dictation(let locale), .recognizer(let locale):
            let module = DictationTranscriber(locale: locale, contentHints: [.shortForm], transcriptionOptions: [.punctuation], reportingOptions: options.isHasty ? [.volatileResults, .frequentFinalization] : [.volatileResults], attributeOptions: [])
            return (module, { report in for try await r in module.results { report(Report(text: String(r.text.characters), isFinal: r.isFinal)) } })
        }
    }

    @available(macOS 26, *) private static func analyze(_ sound: AsyncStream<Sound>, with engine: Engine, _ options: Options, _ names: [String], _ out: AsyncThrowingStream<Transcript, any Error>.Continuation) async throws {
        let (module, reports) = module(engine, options)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else { throw VoiceProblem.failed("the speech model is gone") }
        // The model stays for a while, so that the next sentence does not wait for it.
        let analyzer = SpeechAnalyzer(modules: [module], options: .init(priority: .userInitiated, modelRetention: .lingering))
        if !names.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = names
            try await analyzer.setContext(context)
        }
        let (input, feed) = AsyncStream.makeStream(of: AnalyzerInput.self)
        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await analyzer.start(inputSequence: input)
                    let converter = SoundConverter(to: format)
                    for await piece in sound { if let buffer = converter.convert(piece) { feed.yield(AnalyzerInput(buffer: buffer)) } }
                    feed.finish()
                    try await analyzer.finalizeAndFinishThroughEndOfInput()
                }
                group.addTask {
                    let pieces = Mutex((settled: "", whole: ""))
                    // What is final comes once and in order. What is not follows it, and is replaced.
                    try await reports { report in
                        out.yield(Transcript(pieces.withLock { p in
                            p.whole = p.settled + report.text
                            if report.isFinal { p.settled = p.whole }
                            return p.whole.trimmingCharacters(in: .whitespaces)
                        }))
                    }
                    try Task.checkCancellation()
                    out.yield(Transcript(pieces.withLock { $0.whole }.trimmingCharacters(in: .whitespaces), isFinal: true))
                }
                try await group.waitForAll()
            }
        } onCancel: {
            feed.finish()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    // MARK: SFSpeechRecognizer

    private static func name(of language: Locale) -> String { Locale(identifier: "en").localizedString(forIdentifier: language.identifier) ?? language.identifier }

    private static func recognizer(for language: Locale, mayAsk: Bool) async throws -> Engine {
        guard let recognizer = SFSpeechRecognizer(locale: language), recognizer.supportsOnDeviceRecognition else { throw VoiceProblem.noModel(language: name(of: language)) }
        if mayAsk, SFSpeechRecognizer.authorizationStatus() == .notDetermined { await withCheckedContinuation { done in SFSpeechRecognizer.requestAuthorization { @Sendable _ in done.resume() } } }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw VoiceProblem.speechOff }
        return .recognizer(language)
    }

    /// What the recognizer's callbacks share. They come on a queue of its own.
    private final class Recognition: @unchecked Sendable {
        let request = SFSpeechAudioBufferRecognitionRequest(), queue = OperationQueue()
        var recognizer: SFSpeechRecognizer?, task: SFSpeechRecognitionTask?, pieces = Pieces()
    }

    private static func recognize(_ sound: AsyncStream<Sound>, in locale: Locale, _ names: [String], _ out: AsyncThrowingStream<Transcript, any Error>.Continuation) async throws {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition else { throw VoiceProblem.noModel(language: name(of: locale)) }
        let it = Recognition()
        it.queue.maxConcurrentOperationCount = 1
        it.recognizer = recognizer
        recognizer.queue = it.queue
        it.request.requiresOnDeviceRecognition = true // never Apple's servers
        it.request.shouldReportPartialResults = true
        it.request.addsPunctuation = true
        it.request.contextualStrings = names
        let (reports, report) = AsyncThrowingStream.makeStream(of: Transcript.self)
        it.task = recognizer.recognitionTask(with: it.request) { [weak it] result, error in
            if let it, let result {
                let whole = it.pieces.add(result.bestTranscription.formattedString, isSettled: result.speechRecognitionMetadata != nil)
                report.yield(Transcript(whole, isFinal: result.isFinal))
                if result.isFinal { report.finish() }
            }
            // "No speech detected" and "cancelled" are an empty sentence.
            guard let error else { return }
            switch (error as NSError).code {
            case 203, 216, 301, 1110: report.finish()
            case 201: report.finish(throwing: VoiceProblem.noModel(language: name(of: locale))) // Dictation and Siri are off, and it needs one of them
            default: report.finish(throwing: error)
            }
        }
        try await withTaskCancellationHandler {
            let feeder = Task {
                let converter = SoundConverter(to: it.request.nativeAudioFormat)
                for await piece in sound { if let buffer = converter.convert(piece) { it.request.append(buffer) } }
                it.request.endAudio()
            }
            defer { feeder.cancel() }
            for try await transcript in reports { out.yield(transcript) }
        } onCancel: {
            it.queue.addOperation { it.task?.cancel() }
            report.finish()
        }
    }
}
