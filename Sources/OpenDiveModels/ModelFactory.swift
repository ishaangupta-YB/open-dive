import Foundation
import OpenDiveCore

/// Makes a client from `provider:model`, such as `openrouter:anthropic/claude-haiku-5.5`.
public enum ModelFactory {
    /// What the model is told it operates.
    public enum Desktop: Sendable, Hashable { case mac, linux }

    /// `effort` instead of what the catalogue says, in the provider's own words. For measuring.
    public static func client(_ spec: String, environment: [String: String], desktop: Desktop = .mac, effort: String? = nil) throws -> any ModelClient {
        try client(spec, keys: KeyStore(environment: environment), desktop: desktop, effort: effort)
    }

    /// Opens the connection that the first request of a task will use, while the person still speaks (ADR-0012). It asks for the front
    /// page of the address and says nothing: no key, no words, no screen, not even which model. Fails in silence.
    public static func greet(_ spec: String) async { await greet(spec, over: .shared) }

    static func greet(_ spec: String, over http: HTTPStream, to other: Provider? = nil) async {
        guard let provider = other ?? Provider.named(ModelSpec(spec).provider), other != nil || !provider.isLocal, let url = URL(string: provider.url), url.isPrivateTransport else { return }
        await http.greet(url)
    }

    public static func client(_ spec: String, keys: KeyStore, desktop: Desktop = .mac, instructions: String = "", effort: String? = nil) throws -> any ModelClient {
        let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let provider = Provider.named(parts[0]) else { throw ModelError.unknownProvider(parts.first ?? "") }
        var key: APIKey?
        if provider.isPlan {
            guard keys.plan != nil else { throw ModelError.plan(.signInAgain) }
        } else if !provider.isLocal {
            guard let value = try keys.key(for: provider) else { throw ModelError.missingKey(provider: provider.name, variable: provider.keys[0]) }
            key = APIKey(value: value, provider: provider)
        }
        var info = ModelCatalogue.info(for: parts[1])
        if let effort { info?.effort = effort }
        let settings = ModelSettings(provider: provider, model: parts[1], info: info, points: info?.points, desktop: desktop, instructions: instructions)
        let profile = ModelProfile(id: spec, trust: provider.isLocal ? .strict : info?.trust ?? .strict)
        // One for the whole task: a client may be made anew for every turn.
        let learned = ProviderClient.Learned()
        let make = { @Sendable [key] in
            var client = ProviderClient(profile: profile, format: provider.format.make($0), key: key, plan: provider.isPlan ? keys.plan : nil, learned: learned)
            // A task with a key that was turned down ends before the screen is looked at.
            if let key { client.onKey = { works in if works { keys.accept(by: provider) } else { keys.refuse(key.value, by: provider) } } }
            return client
        }
        // Native computer tools document how they count. Our own tools leave it to the model.
        guard provider.format == .chat, settings.points == nil else { return make(settings) }
        return CalibratingClient(profile: profile, settings: settings, make: make)
    }
}
