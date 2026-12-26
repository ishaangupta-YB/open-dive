import Darwin
import Foundation
import OpenDiveCore
import Synchronization

/// One file or folder, known by what the disk calls it and not by its name, so that it is found again wherever it went.
///
/// Reads no folder and opens nothing: only that makes macOS ask whether an app may look into Documents or Downloads.
struct FileID: Sendable, Hashable {
    let volume: UInt64, node: UInt64

    init?(_ path: String) {
        var info = stat(), disk = statfs()
        guard lstat(path, &info) == 0, statfs(path, &disk) == 0 else { return nil }
        volume = UInt64(UInt32(bitPattern: disk.f_fsid.val.0)) << 32 | UInt64(UInt32(bitPattern: disk.f_fsid.val.1))
        node = info.st_ino
    }

    /// Where it is now. Nil when it is gone or macOS does not say.
    var path: String? {
        var id = fsid_t(val: (Int32(truncatingIfNeeded: volume >> 32), Int32(truncatingIfNeeded: volume)))
        var buffer = [UInt8](repeating: 0, count: 4 * Int(PATH_MAX))
        let length = buffer.withUnsafeMutableBytes { fsgetpath($0.baseAddress!, $0.count, &id, node) }
        return length > 1 ? String(decoding: buffer.prefix(length - 1), as: UTF8.self) : nil
    }

    /// The folder it is in now.
    var folder: FileID? { path.flatMap { FileID(($0 as NSString).deletingLastPathComponent) } }
}

/// What our drags in Finder have really moved, asked of the disk every time.
final class FileMoves: Sendable {
    struct Item: Sendable {
        var id: FileID, name: String, isFolder: Bool
        /// The folder it is taken from.
        var from: FileID, fromPath: String

        init?(_ url: URL, name: String, isFolder: Bool) {
            guard let id = FileID(url.path), let path = id.path, let from = id.folder else { return nil }
            (self.id, self.name, self.isFolder, self.from) = (id, name, isFolder, from)
            fromPath = (path as NSString).deletingLastPathComponent
        }
    }
    private struct State { var next = 1, records: [(number: Int, item: Item)] = [] }
    private let state = Mutex(State())

    /// Before the button is let go, so that it is known even when nobody waits for the end.
    func willMove(_ items: [Item]) {
        state.withLock { s in
            for item in items {
                s.records.removeAll { $0.item.id == item.id }
                s.records.append((s.next, item))
                s.next += 1
            }
            s.records.removeFirst(max(0, s.records.count - 300))
        }
    }

    /// Without what stayed where it was, or was put back.
    var all: [FileMove] {
        state.withLock { $0.records }.compactMap { number, item in
            let now = item.id.path.map { ($0 as NSString).deletingLastPathComponent }
            guard now != item.fromPath else { return nil }
            return FileMove(id: number, name: item.name, isFolder: item.isFolder, from: (item.fromPath as NSString).lastPathComponent, now: now.map { Self.describe($0, from: item.fromPath) })
        }
    }

    /// Inside the folder it came from, seen from there: "To sort/Tables". Elsewhere the last two names: this goes to a provider, who
    /// need not know where the person keeps their things.
    static func describe(_ folder: String, from: String) -> String {
        if folder.hasPrefix(from + "/") { return (from as NSString).lastPathComponent + folder.dropFirst(from.count) }
        let names = ((folder as NSString).abbreviatingWithTildeInPath as NSString).pathComponents.filter { $0 != "/" }
        return (names.count > 2 ? "…/" : "") + names.suffix(2).joined(separator: "/")
    }
}
