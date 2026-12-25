import Foundation
import OpenDiveCore

/// The one folder a session writes to. Only its owner can read it, and nothing half-written is ever seen.
struct PrivateFolder: Sendable {
    struct Failure: Error, CustomStringConvertible { let description: String }
    let url: URL

    func path(_ name: String) -> String { url.appending(path: name).path }

    /// The folder itself, or one inside it. An existing one is closed to others too.
    func make(_ name: String = "") throws {
        let path = name.isEmpty ? url.path : path(name)
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
    }

    func read(_ name: String) -> Data? { try? Data(contentsOf: url.appending(path: name)) }

    /// Written beside the old one and put in its place in one step, so a crash leaves one or the other.
    func write(_ data: Data, to name: String) throws {
        let new = name + ".new"
        unlink(path(new))
        try put(data, into: new, flags: O_EXCL)
        guard rename(path(new), path(name)) == 0 else { throw failure(name) }
    }

    func append(_ data: Data, to name: String) throws { try put(data, into: name, flags: O_APPEND) }

    func names(in folder: String) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: path(folder))) ?? []).sorted() }

    func remove(_ name: String) throws {
        unlink(path(name + ".new")) // what a crash left half written
        guard FileManager.default.fileExists(atPath: path(name)) else { return }
        try FileManager.default.removeItem(atPath: path(name))
    }

    private func put(_ data: Data, into name: String, flags: Int32) throws {
        // Created closed to others, not closed afterwards. A link somebody put there is not followed.
        let file = open(path(name), O_WRONLY | O_CREAT | O_CLOEXEC | O_NOFOLLOW | flags, 0o600)
        guard file >= 0 else { throw failure(name) }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        guard fchmod(file, 0o600) == 0 else { throw failure(name) }
        try handle.write(contentsOf: data)
        try handle.close()
    }

    private func failure(_ name: String) -> Failure { Failure(description: "\(name) could not be written: \(String(cString: strerror(errno)))") }
}

/// Held by the one session that may control this Mac (S-16). The system lets go of it when the process ends, however it ends.
final class SessionLock: Sendable {
    private let file: Int32

    /// Throws in words for the person.
    init(in folder: PrivateFolder) throws {
        do { try folder.make() } catch { throw PrivateFolder.Failure(description: "\(folder.url.path) cannot be used: \(error.localizedDescription)") }
        file = open(folder.path("session.lock"), O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard file >= 0 else { throw PrivateFolder.Failure(description: "\(folder.url.path) cannot be written to") }
        // `deinit` runs after this throw too, and closes the file.
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
            throw PrivateFolder.Failure(description: "\(Brand.name) is already running on this Mac. Only one can control it at a time, so quit the other one first")
        }
    }

    deinit { close(file) }
}
