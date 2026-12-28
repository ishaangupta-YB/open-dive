import Foundation
import OpenDiveCore
import OpenDiveVoice
#if os(macOS)
import OpenDiveMac
#endif

// The voice bake-off (P3-D), after research/notes/06, section 10. The same recordings go into every engine and code compares the words.
//
//   OpenDiveVoiceBench <folder of eval/voice/speak.sh or record.html> <engine,...> [noise in dB,...] [commands]
//
// Engines: mac (only on a Mac), hears:<model> and talks:<model> at Vercel's gateway with VERCEL_API_KEY. Noise: clean, 20, 10, 5.
// Writes one line for each recording to stdout and a table to stderr.

struct Command: Decodable { var text: String, names: [String] }
struct Run: Codable { var engine: String, noise: String, voice: String, command: Int, heard: String, isRight: Bool, namesRight: Int, names: Int, errors: Int, words: Int, firstMs: Double?, lastMs: Double, problem: String?
    /// With PARTIALS=1: everything that was heard on the way, with its time since the sound began, and when the sound ended.
    var partials: [Partial]?, endMs: Double?
}
struct Partial: Codable { var ms: Double, text: String }

let arguments = CommandLine.arguments
guard arguments.count >= 3 else { print("usage: OpenDiveVoiceBench <folder> <engine,...> [clean,20,10,5] [commands]"); exit(2) }
let folder = URL(filePath: arguments[1]), engines = arguments[2].split(separator: ",").map(String.init)
let noises = arguments.count > 3 ? arguments[3].split(separator: ",").map(String.init) : ["clean"], most = arguments.count > 4 ? Int(arguments[4])! : 1_000
// Recordings of a person (record.html) bring their own sentences along, with the names of their apps, people and files.
let theirs = folder.appending(path: "commands.json"), ours = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "commands.json")
let commands = try JSONDecoder().decode([Command].self, from: Data(contentsOf: FileManager.default.fileExists(atPath: theirs.path) ? theirs : ours))
let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".wav") }.sorted()

// MARK: Sound

func samples(_ name: String) throws -> [Float] {
    let data = try Data(contentsOf: folder.appending(path: name))
    guard let start = data.range(of: Data("data".utf8))?.upperBound else { return [] }
    let bytes = [UInt8](data[(start + 4)...])
    return stride(from: 0, to: bytes.count - 1, by: 2).map { Float(Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8)) / 32_768 }
}
func power(_ s: [Float]) -> Double { s.reduce(0.0) { $0 + Double($1 * $1) } / Double(max(1, s.count)) }

/// People talking in the next room: four other recordings at once, at a level below the voice. The same for every engine.
let crowd: [Float] = try {
    let all = try stride(from: 3, to: files.count, by: max(1, files.count / 40)).map { try samples(files[$0]) }
    var out = [Float](repeating: 0, count: 16_000 * 20)
    for lane in 0..<4 {
        var at = lane * 3_000
        for s in all.dropFirst(lane) where at < out.count { for (i, v) in s.enumerated() where at + i < out.count { out[at + i] += v }; at += s.count }
    }
    return out
}()

func mixed(_ voice: [Float], _ noise: String, at place: Int) -> [Float] {
    let quiet = [Float](repeating: 0, count: 3_200), sound = quiet + voice + quiet
    guard let db = Double(noise) else { return sound }
    let part = (0..<sound.count).map { crowd[($0 + place * 1_777) % crowd.count] }, scale = Float((power(voice) / pow(10, db / 10) / max(power(part), 1e-9)).squareRoot())
    return zip(sound, part).map { max(-1, min(1, $0 + $1 * scale)) }
}

// MARK: Engines

/// Hears nothing, so that only the service counts.
struct NoEars: Transcriber {
    func transcribe(_ sound: AsyncStream<Sound>) -> AsyncThrowingStream<Transcript, any Error> {
        AsyncThrowingStream { out in Task { for await _ in sound {}; out.yield(Transcript("", isFinal: true)); out.finish() } }
    }
}

func engine(_ name: String) async throws -> any Transcriber {
    #if os(macOS)
    // mac, mac:hasty, mac:names, mac:hasty:names. The names are those of a likely moment: running apps and a few people. A third of the
    // commands hold one of them, and the others show whether the list does harm.
    if name.hasPrefix("mac") {
        let likely = ["Finder", "Safari", "Mail", "Calendar", "Notes", "Messages", "Visual Studio Code", "GitHub", "System Settings", "Slack", "Figma", "Notion", "Spotify", "Preview", "TextEdit", "Terminal", "Priya Sharma", "Annika", "Marcus", "Dana", "Bluetooth", "Downloads", "Xcode", "Numbers", "Keynote"]
        let mac = AppleTranscriber(language: Locale(identifier: name.contains(":india") ? "en-IN" : "en-US"), options: .init(isHasty: name.contains(":hasty")), names: { name.contains(":names") ? likely : [] }); try await mac.prepare(); FileHandle.standardError.write(Data("mac: \(mac.engine!)\n".utf8)); return mac }
    #endif
    let parts = name.split(separator: ":", maxSplits: 1).map(String.init)
    guard parts.count == 2, ["hears", "talks"].contains(parts[0]), let key = ProcessInfo.processInfo.environment["VERCEL_API_KEY"] else { print("no such engine, or no key: \(name)"); exit(2) }
    let voice = Preferences.CloudVoice(provider: Gateway.provider, hears: parts[0] == "hears" ? parts[1] : nil, talks: parts[0] == "talks" ? parts[1] : nil)
    return CloudEars(NoEars(), patience: .seconds(15)) { CloudChoice(voice: voice, key: key) }
}

// MARK: Judging

let spelled = ["two thousand twenty six": "2026", "twenty twenty six": "2026", "three": "3", "thirty": "30", "percent": "%", "okay": "ok", "ten": "10", "twelve": "12", "e mail": "email", "p m": "pm", "git hub": "github"]
func words(_ s: String) -> [String] {
    var t = " " + s.lowercased().replacingOccurrences(of: "%", with: " percent ").replacingOccurrences(of: "p.m.", with: "pm").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.joined(separator: " ") + " "
    for (a, b) in spelled.sorted(by: { $0.key.count > $1.key.count }) { t = t.replacingOccurrences(of: " \(a) ", with: " \(b) ") }
    return t.split(separator: " ").map(String.init)
}
/// Names that sound the same are looked up on the screen afterwards.
let alike: [Set<String>] = [["ann", "anne", "an"], ["dana", "dayna"], ["marcus", "markus"], ["annika", "anika"], ["priya", "pria"], ["sharma", "charma"]]
func same(_ a: String, _ b: String) -> Bool { a == b || alike.contains { $0.contains(a) && $0.contains(b) } }
func distance(_ a: [String], _ b: [String]) -> Int {
    var row = Array(0...b.count)
    for (i, x) in a.enumerated() { var last = row[0]; row[0] = i + 1; for (j, y) in b.enumerated() { let now = min(row[j + 1] + 1, row[j] + 1, last + (same(x, y) ? 0 : 1)); (last, row[j + 1]) = (row[j + 1], now) } }
    return row[b.count]
}
func ms(_ d: Duration) -> Double { (d / .milliseconds(1)).rounded() }
func percentile(_ v: [Double], _ p: Double) -> Double { let s = v.sorted(); return s.isEmpty ? -1 : s[min(s.count - 1, Int(Double(s.count) * p))] }

// MARK: Runs

var runs: [Run] = []
for name in engines {
    let ears = try await engine(name), isLive = !name.hasPrefix("hears:") && ProcessInfo.processInfo.environment["FAST"] == nil // where partial results matter, it hears at the speed of speech
    for noise in noises {
        for (place, file) in files.enumerated() {
            let parts = file.dropLast(4).split(separator: "-"), number = Int(parts.last!)!
            guard number < commands.count, number < most else { continue }
            let sound = mixed(try samples(file), noise, at: place)
            var partials: [Partial] = [], heard = "", first: ContinuousClock.Instant?, problem: String?, began = ContinuousClock.now, ended: ContinuousClock.Instant?
            // The free tier takes five sentences a minute from each model. To be turned away is no result.
            for attempt in 0..<12 {
                if attempt > 0 { try await Task.sleep(for: .seconds(13)) }
                (heard, first, problem, began, partials) = ("", nil, nil, .now, [])
                let (stream, feed) = AsyncStream.makeStream(of: Sound.self)
                let feeder = Task { [began] () -> ContinuousClock.Instant in
                    for (n, i) in stride(from: 0, to: sound.count, by: 320).enumerated() {
                        feed.yield(Sound(samples: Array(sound[i..<min(sound.count, i + 320)])))
                        if isLive { try? await Task.sleep(until: began + .milliseconds(20 * (n + 1)), clock: .continuous) }
                    }
                    feed.finish()
                    return .now
                }
                do { for try await t in ears.transcribe(stream) { if first == nil, !t.text.isEmpty { first = .now }; heard = t.answer.map { "(answered: \($0.text))" } ?? t.text; partials.append(Partial(ms: ms(.now - began), text: heard)) } } catch { problem = "\(error)" }
                ended = await feeder.value
                problem = problem ?? (ears as? CloudEars)?.problem
                guard problem?.contains("busy") == true else { break }
            }
            let now = ContinuousClock.now, end = ended ?? now, right = words(commands[number].text), got = words(heard)
            let names = commands[number].names.flatMap(words)
            let run = Run(engine: name, noise: noise, voice: String(parts[0]), command: number, heard: heard, isRight: distance(right, got) == 0, namesRight: names.count { n in got.contains { same($0, n) } }, names: names.count,
                          errors: distance(right, got), words: right.count, firstMs: isLive ? first.map { ms($0 - began) - 200 } : nil, lastMs: ms(now - end), problem: problem,
                          partials: ProcessInfo.processInfo.environment["PARTIALS"] == nil ? nil : partials, endMs: ms(end - began))
            runs.append(run)
            print(String(decoding: try JSONEncoder().encode(run), as: UTF8.self))
        }
    }
}

/// Whether two engines really differ: the recordings are drawn again and again, in pairs.
func interval(_ a: [Run], _ b: [Run]) -> (Double, Double) {
    let key = { (r: Run) in "\(r.voice) \(r.command)" }, other = Dictionary(b.map { (key($0), $0.isRight) }, uniquingKeysWith: { a, _ in a })
    let pairs = a.compactMap { r in other[key(r)].map { (r.isRight ? 1.0 : 0) - ($0 ? 1.0 : 0) } }
    var seed: UInt64 = 1
    let means = (0..<2_000).map { _ in (0..<pairs.count).reduce(0.0) { sum, _ in seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return sum + pairs[Int(seed >> 33) % pairs.count] } / Double(max(1, pairs.count)) }.sorted()
    return (means[50], means[1_949])
}
var table = "| engine | noise | n | exactly right | names | word errors | last word p50 / p95 ms | first words p95 ms | failed | against the best |\n|---|---|---|---|---|---|---|---|---|---|\n"
for noise in noises {
    let groups = engines.map { e in runs.filter { $0.engine == e && $0.noise == noise } }.filter { !$0.isEmpty }
    guard let best = groups.max(by: { $0.count(where: \.isRight) < $1.count(where: \.isRight) }) else { continue }
    for g in groups {
        let n = Double(g.count), last = g.filter { $0.problem == nil }.map(\.lastMs), first = g.compactMap(\.firstMs), range = interval(g, best)
        table += "| \(g[0].engine) | \(noise) | \(g.count) | \(Int(100 * Double(g.count(where: \.isRight)) / n))% | \(Int(100 * Double(g.reduce(0) { $0 + $1.namesRight }) / Double(max(1, g.reduce(0) { $0 + $1.names }))))% | \(String(format: "%.1f", 100 * Double(g.reduce(0) { $0 + $1.errors }) / Double(g.reduce(0) { $0 + $1.words })))% | \(Int(percentile(last, 0.5))) / \(Int(percentile(last, 0.95))) | \(first.isEmpty ? "-" : "\(Int(percentile(first, 0.95)))") | \(g.count { $0.problem != nil }) | \(g[0].engine == best[0].engine ? "best" : String(format: "%.0f to %.0f points", 100 * range.0, 100 * range.1)) |\n"
    }
}
FileHandle.standardError.write(Data(table.utf8))
