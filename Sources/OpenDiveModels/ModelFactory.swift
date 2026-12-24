import Foundation
import OpenDiveCore

/// Makes a client from `provider:model`, such as `openrouter:anthropic/claude-haiku-5.5`.
public enum ModelFactory {
    /// What the model is told it operates.
    public enum Desktop: Sendable, Hashable { case mac, linux }

    public static func client(_ spec: String, environment: [String: String], desktop: Desktop = .mac) throws -> any ModelClient {
        let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
        guard let provider = Provider.named(parts.first ?? ""), parts.count == 2 else { throw ModelError.unknownProvider(parts.first ?? "") }
        let info = ModelCatalogue.info(for: parts[1])
        let settings = ModelSettings(provider: provider, model: parts[1], info: info, points: info?.points, desktop: desktop)
        var key: APIKey?
        if !provider.isLocal {
            guard let value = provider.keys.lazy.compactMap({ environment[$0] }).first(where: { !$0.isEmpty }) else {
                throw ModelError.missingKey(provider: provider.name, variable: provider.keys[0])
            }
            key = APIKey(value: value, host: URL(string: provider.url)?.host ?? "")
        }
        return ProviderClient(profile: ModelProfile(id: spec, trust: provider.isLocal ? .strict : info?.trust ?? .strict), format: ChatFormat(settings: settings), key: key)
    }
}
