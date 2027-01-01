import Foundation
import OpenDiveCore
import Synchronization
#if canImport(Security)
import Security
#endif

/// Where keys live between launches.
public protocol KeyVault: Sendable {
    func read(_ account: String) throws -> String?
    func write(_ value: String, for account: String) throws
    func delete(_ account: String) throws
}

/// Finds the key for a provider: the environment first, which is how developers and CI pass one, then
/// the vault. Keys never go into files or settings.
public struct KeyStore: Sendable, CustomStringConvertible, CustomReflectable {
    private let environment: [String: String]
    private let vault: (any KeyVault)?
    /// The person's ChatGPT plan. One for the whole app: two of them could renew the same token at once, and OpenAI ends both.
    public let plan: ChatGPTAccount?
    /// The keys a provider has turned down since the app started, as digests and only in memory. Shared by every copy.
    private let refused = Refused()

    public init(environment: [String: String] = [:], vault: (any KeyVault)? = nil) {
        self.environment = environment
        self.vault = vault
        plan = vault.map { ChatGPTAccount(vault: $0) }
    }

    public func key(for provider: Provider) throws -> String? {
        if let name = variable(for: provider) { return value(of: name) }
        return try provider.keys.first.flatMap { try vault?.read($0) }
    }

    /// Where a key comes from. One from the environment, named here, cannot be deleted by us.
    public enum Origin: Sendable, Hashable { case environment(String), vault }

    public func origin(for provider: Provider) throws -> Origin? {
        if let name = variable(for: provider) { return .environment(name) }
        return try provider.keys.first.flatMap { try vault?.read($0) } == nil ? nil : .vault
    }

    /// The provider answered that it does not take this key. Until the key is another one, or works after all, nothing is sent with it.
    public func refuse(_ key: String, by provider: Provider) {
        guard let account = provider.keys.first else { return }
        refused.keys.withLock { $0[account] = Digest.sha256(Data(key.utf8)) }
    }

    public func accept(by provider: Provider) {
        guard let account = provider.keys.first else { return }
        refused.keys.withLock { $0[account] = nil }
    }

    /// Whether the key that is there now is the one the provider turned down.
    public func isRefused(by provider: Provider) -> Bool {
        guard let account = provider.keys.first, let digest = refused.keys.withLock({ $0[account] }), let key = try? key(for: provider) else { return false }
        return Digest.sha256(Data(key.utf8)) == digest
    }

    private func variable(for provider: Provider) -> String? { provider.keys.first { value(of: $0) != nil } }
    private func value(of name: String) -> String? {
        environment[name].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Pasted keys often bring a space or a line break along.
    public func save(_ key: String, for provider: Provider) throws {
        guard let account = provider.keys.first, let vault else { throw KeyStoreError(message: "there is no Keychain here") }
        try vault.write(key.trimmingCharacters(in: .whitespacesAndNewlines), for: account)
    }

    /// Printing or dumping one must not show what is inside.
    public var description: String { "KeyStore" }
    public var customMirror: Mirror { Mirror(reflecting: description) }

    public func delete(for provider: Provider) throws { try provider.keys.first.map { try vault?.delete($0) } }
}

/// Digests of refused keys, by the name the key is kept under.
private final class Refused: Sendable { let keys = Mutex<[String: Data]>([:]) }

public struct KeyStoreError: Error, Hashable, Sendable, CustomStringConvertible {
    public let description: String
    init(message: String) { description = message }
    public init(_ description: String) { self.description = description }
}

#if canImport(Security)
/// Keys in the macOS Keychain, on this Mac only: never synced, never in a backup that opens elsewhere.
///
/// The data protection keychain needs a signed app with an entitlement. Development builds have none, so
/// they fall back to the login keychain, which other apps can ask to read.
public struct Keychain: KeyVault {
    private let service: String
    public init(service: String = Brand.bundleID) { self.service = service }

    public func read(_ account: String) throws -> String? {
        for isProtected in [true, false] {
            var query = item(account, isProtected: isProtected)
            query[kSecReturnData] = true
            query[kSecMatchLimit] = kSecMatchLimitOne
            var found: CFTypeRef?
            switch SecItemCopyMatching(query as CFDictionary, &found) {
            case errSecSuccess: return (found as? Data).map { String(decoding: $0, as: UTF8.self) }
            case errSecItemNotFound, errSecMissingEntitlement: continue
            case let status: throw Self.error(status)
            }
        }
        return nil
    }

    public func write(_ value: String, for account: String) throws {
        try delete(account)
        var status = errSecMissingEntitlement
        for isProtected in [true, false] where status == errSecMissingEntitlement {
            var query = item(account, isProtected: isProtected)
            query[kSecValueData] = Data(value.utf8)
            query[kSecAttrLabel] = "\(Brand.name) API key"
            if isProtected { query[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly }
            status = SecItemAdd(query as CFDictionary, nil)
        }
        if status != errSecSuccess { throw Self.error(status) }
    }

    public func delete(_ account: String) throws {
        for isProtected in [true, false] {
            let status = SecItemDelete(item(account, isProtected: isProtected) as CFDictionary)
            guard [errSecSuccess, errSecItemNotFound, errSecMissingEntitlement].contains(status) else { throw Self.error(status) }
        }
    }

    private func item(_ account: String, isProtected: Bool) -> [CFString: Any] {
        var query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
        if isProtected { query[kSecUseDataProtectionKeychain] = true }
        return query
    }

    private static func error(_ status: OSStatus) -> KeyStoreError {
        KeyStoreError(message: "the Keychain refused: \(SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)")")
    }
}
#endif
