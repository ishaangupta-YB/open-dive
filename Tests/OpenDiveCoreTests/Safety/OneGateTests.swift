import Foundation
import Testing

/// S-01: every effect passes one gate. The compiler cannot say so, so this reads the source of the app.
///
/// Not read: `Fixtures` and `Tests`, which are never shipped and have to misbehave, and `OpenDiveTestKit`,
/// whose conformance suite exists to call drivers directly. `OpenDiveRemote` is read like the rest: it posts
/// HTTP requests to a sandbox, and none of these names occur there.
@Suite struct OneGateTests {
    struct Rule: Sendable {
        var what: String, pattern: String, allowed: [String]
        /// A use elsewhere is fine when the same line also says this.
        var except: String?
    }

    static let rules = [
        Rule(what: "posts input events", pattern: #"\.post\s*\(\s*tap\b|\bCGEvent\s*(\(|\.init|\.post)|CGEvent(Create|Post)|postToPid|tapPostEvent|CGPost(Mouse|Keyboard|ScrollWheel)Event|CGWarpMouse|CGDisplayMoveCursor|IOHIDPostEvent|IOHIDUserDevice|SLEvent|SLPSPost|CGSPost|AXUIElementPostKeyboardEvent"#,
             allowed: ["OpenDiveMac/InputPoster.swift"]),
        Rule(what: "taps the event stream", pattern: #"\btapCreate"#, allowed: ["OpenDiveMac/TakeoverMonitor.swift"]),
        Rule(what: "acts through accessibility", pattern: "AXUIElementPerformAction", allowed: ["OpenDiveMac/MacDesktop.swift", "OpenDiveMac/Control/"]),
        // The exception asks a browser to build its accessibility tree and changes nothing the person sees.
        Rule(what: "changes things through accessibility", pattern: "AXUIElementSetAttributeValue", allowed: ["OpenDiveMac/MacDesktop.swift", "OpenDiveMac/Control/"], except: #""(AXManualAccessibility|AXEnhancedUserInterface)" as CFString, true"#),
        Rule(what: "opens apps or addresses", pattern: #"NSWorkspace[^\n]*\.open\b|\bopenApplication\b|\bLSOpen"#,
             allowed: ["OpenDiveMac/MacDesktop.swift", "OpenDiveMac/Control/", "OpenDiveMac/Permissions.swift"]),
        Rule(what: "runs programs or scripts", pattern: #"\bProcess\s*(\(|\.run|\.init)|\bNSTask\b|posix_spawn|(?<![.\w])system\s*\(\s*(?!\w+:)|\bpopen\s*\(|\bexec[vl][pe]*\s*\(|(?<![.\w])fork\s*\(|NSAppleScript|OSAScript|NSUser\w*(Script|Automator)Task|SBApplication|ScriptingBridge|AESend|sendEvent\s*\(\s*options"#,
             allowed: []),
        // One private function, named in full, tells which window an element belongs to.
        Rule(what: "looks up functions by name", pattern: #"\bdl(sym|open)\b|NSClassFromString|NSSelectorFromString|CFBundleGetFunctionPointer"#, allowed: [], except: #"dlsym\([^\n]*"_AXUIElementGetWindow"\)"#),
        Rule(what: "acts without asking the policy", pattern: #"\.perform\b"#, allowed: ["OpenDiveCore/TaskRunner.swift"]),
    ]

    /// Violations in files given by their path below Sources.
    static func violations(in files: [String: String]) -> [String] {
        files.sorted { $0.key < $1.key }.flatMap { path, source -> [String] in
            guard !path.hasPrefix("OpenDiveTestKit/") else { return [] }
            let code = source.split(separator: "\n", omittingEmptySubsequences: false).map(withoutComment).joined(separator: "\n")
            return rules.flatMap { rule -> [String] in
                guard !rule.allowed.contains(where: path.hasPrefix) else { return [] }
                var from = code.startIndex, found: [String] = []
                while let hit = code.range(of: rule.pattern, options: .regularExpression, range: from..<code.endIndex) {
                    let line = code[code.lineRange(for: hit)]
                    if rule.except.map({ line.range(of: $0, options: .regularExpression) == nil }) ?? true { found.append("\(path) \(rule.what): \(line.trimmingCharacters(in: .whitespacesAndNewlines))") }
                    from = hit.upperBound
                }
                return found
            }
        }
    }

    /// "//" inside a string, such as an address, starts no comment.
    static func withoutComment(_ line: Substring) -> Substring {
        var inString = false, escaped = false, previous: Character = " "
        for i in line.indices {
            let c = line[i]
            if c == "/", previous == "/", !inString { return line[..<line.index(before: i)] }
            if c == "\"", !escaped { inString.toggle() }
            escaped = c == "\\" && !escaped
            previous = c
        }
        return line
    }

    static func sources() throws -> [String: String] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../Sources").standardizedFileURL
        var files: [String: String] = [:]
        for case let url as URL in FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)! where url.pathExtension == "swift" {
            files[String(url.standardizedFileURL.path.dropFirst(root.path.count).drop { $0 == "/" })] = try String(contentsOf: url, encoding: .utf8)
        }
        return files
    }

    @Test func nothingInTheAppGoesAroundTheGate() throws {
        let files = try Self.sources()
        #expect(files["OpenDiveMac/InputPoster.swift"] != nil && files["OpenDiveCore/TaskRunner.swift"] != nil && files.count > 20, "read the wrong folder")
        #expect(Self.violations(in: files) == [])
        // The names it looks for are the ones in use, so a rename cannot make it look in vain.
        let ungated = files.mapKeys { "Moved/" + $0 }
        for name in ["InputPoster", "TakeoverMonitor", "MacDesktop", "TaskRunner"] {
            #expect(Self.violations(in: ungated.filter { $0.key.hasSuffix(name + ".swift") }) != [], "\(name)")
        }
    }

    @Test(arguments: [
        "e.post(tap: .cghidEventTap)", "e.post(\n    tap: .cgSessionEventTap)", "event.postToPid(pid)", "let post = CGEvent.post", "CGEvent(source: nil)", "CGWarpMouseCursorPosition(p)", "IOHIDPostEvent(c, 1, p, &d, 0, 0, 0)",
        "SLEventPostToPid(p, e)", "AXUIElementPerformAction(e, \"AXPress\" as CFString)", "let press = AXUIElementPerformAction", "AXUIElementSetAttributeValue(e, \"AXValue\" as CFString, text)",
        "try Process.run(url, arguments: [])", "let p = Process()", "NSAppleScript(source: s)", "posix_spawn(&pid, path, nil, nil, argv, nil)", "system(\"ls\")", "NSWorkspace.shared.open(url)",
        "dlsym(handle, \"CGEventPost\")", "try await driver.perform(action, in: s)", "let go = driver.perform", "log(\"https://x\"); system(\"ls\")",
    ])
    func aPlantedBypassIsFound(code: String) {
        for path in ["OpenDiveApp/Bar/Helper.swift", "OpenDiveCore/Safety/Helper.swift", "OpenDiveRemote/Helper.swift", "OpenDiveMac/Perception/Helper.swift"] {
            #expect(Self.violations(in: [path: "func f() {\n    \(code)\n}"]) != [], "\(path)")
        }
    }

    @Test(arguments: [
        "NotificationCenter.default.post(name: x, object: nil)", "// Process() is not used here", "Font.system(size: 12)", "ProcessInfo.processInfo.environment", "func perform(_ action: Action, in s: Snapshot) async throws {",
        "AXUIElementSetAttributeValue(e, \"AXManualAccessibility\" as CFString, true as CFBoolean)", "try await helper.post(\"observe\", body)",
    ])
    func harmlessCodeIsNot(code: String) {
        #expect(Self.violations(in: ["OpenDiveMac/Perception/Helper.swift": code]) == [])
    }
}

extension Dictionary { fileprivate func mapKeys(_ f: (Key) -> Key) -> [Key: Value] { Dictionary(uniqueKeysWithValues: map { (f($0.key), $0.value) }) } }
