import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A key and the only place it may go. Printing or dumping it never shows the value.
struct APIKey: Sendable, CustomStringConvertible, CustomReflectable {
    let value: String
    let host: String
    let header: String

    init(value: String, provider: Provider) {
        self.value = value
        host = URL(string: provider.url)?.host ?? ""
        header = switch provider.format {
        case .anthropic: "x-api-key"
        case .gemini: "x-goog-api-key"
        case .chat, .openAI: "authorization"
        }
    }

    func attach(to request: inout URLRequest) throws {
        guard let url = request.url, url.host == host, url.isPrivateTransport else { throw ModelError.insecureAddress(request.url?.host ?? "") }
        request.setValue(header == "authorization" ? "Bearer \(value)" : value, forHTTPHeaderField: header)
    }

    var description: String { "key for \(host)" }
    var customMirror: Mirror { Mirror(reflecting: description) }
}

extension URL {
    /// Encrypted, or never leaving this computer.
    var isPrivateTransport: Bool { scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host ?? "")) }
}
