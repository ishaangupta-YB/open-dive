import Foundation
import OpenDiveCore
@testable import OpenDiveModels

/// One raw reply of a real provider to one question.
struct Recording: Sendable, CustomStringConvertible {
    let file: URL
    var description: String { file.deletingPathExtension().lastPathComponent }
    var data: Data { get throws { try Data(contentsOf: file) } }

    static let tasks = [("batch", "Set the title to Shopping and the body to milk. Then click the red square in the picture. Then finish."),
                        ("point", "Click the red square in the picture.")]
    static let screen = notes(1, screenshot: Calibration.picture)

    static let all: [Recording] = (Bundle.module.urls(forResourcesWithExtension: "sse", subdirectory: "Recordings") ?? [])
        .map { Recording(file: $0 as URL) }.sorted { $0.description < $1.description }

    /// `task--provider--model`
    private var parts: [String] { description.split(separator: "--").map(String.init) }
    var task: String { parts[0] }
    var format: any WireFormat {
        let provider = Provider.named(parts[1])!
        return provider.format.make(ModelSettings(provider: provider, model: parts[2], points: .imagePixels))
    }

    /// Replaces ids and signatures, which belong to an account, and keeps everything else as it was.
    static func scrub(_ data: Data) -> Data {
        var text = String(decoding: data, as: UTF8.self), ids: [String: String] = [:]
        for match in text.matches(of: /\b(?:gen|toolu|call|chatcmpl|msg|resp|fc|cu|rs|ctc|fp)[-_][A-Za-z0-9_-]{8,}/) where ids[String(match.0)] == nil {
            ids[String(match.0)] = match.0.prefix { $0.isLetter } + "_\(ids.count + 1)"
        }
        for (id, new) in ids.sorted(by: { $0.key.count > $1.key.count }) { text = text.replacing(id, with: new) }
        text = text.replacing(/"(signature|encrypted_content|clientSessionId|generationId|obfuscation)":"[^"]*"/) { "\"\($0.1)\":\"scrubbed\"" }
        return Data(text.utf8)
    }
}
