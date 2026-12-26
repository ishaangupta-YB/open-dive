import OpenDiveModels
import Synchronization
import Testing
@testable import OpenDiveApp

@Suite struct KeyGuardTests {
    final class Vault: KeyVault {
        let asked = Mutex(0), key = Mutex<String?>("sk-1"), refuses: Bool
        init(refuses: Bool = false) { self.refuses = refuses }
        func read(_ account: String) throws -> String? { asked.withLock { $0 += 1 }; if refuses { throw KeyStoreError("no") }; return key.withLock { $0 } }
        func write(_ value: String, for account: String) throws { key.withLock { $0 = value } }
        func delete(_ account: String) throws { key.withLock { $0 = nil } }
    }

    /// After an update macOS asks for a password each time a key is read.
    @Test func aKeyIsAskedForOnce() async throws {
        let vault = Vault(), keys = KeyGuard(vault)
        await withTaskGroup { group in for _ in 0..<20 { group.addTask { #expect((try? keys.read("a")) == "sk-1") } } }
        #expect(vault.asked.withLock { $0 } == 1)
        try keys.write("sk-2", for: "a")
        #expect(try keys.read("a") == "sk-2")
        try keys.delete("a")
        #expect(try keys.read("a") == nil && vault.asked.withLock { $0 } == 1)
    }

    @Test func aNoIsNotAskedAboutAgain() {
        let vault = Vault(refuses: true), keys = KeyGuard(vault)
        for _ in 0..<3 { #expect(throws: KeyStoreError.self) { try keys.read("a") } }
        #expect(vault.asked.withLock { $0 } == 1)
        #expect(throws: Never.self) { try keys.write("sk-2", for: "a") }
        #expect((try? keys.read("a")) == "sk-2", "a new one counts")
    }
}
