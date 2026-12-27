import AppKit
import ApplicationServices
import OpenDiveCore

/// A drag of files in Finder: which ones go along, whether they may be dropped there, and whether they arrived.
///
/// Finder takes everything that is chosen as soon as one of it is dragged. That is how a folder once went along into another
/// one, and the task was reported as done.
struct FileDrag: Sendable {
    let items: [FileMoves.Item]
    /// The folder they are dropped on. Nil for the sidebar and an empty place, where Finder alone knows what that is.
    private let destination: FileID?
    private let source: AXHandle, chosen: Set<URL>
    /// Some of what else is in the list, to see when it has closed the gap.
    private let others: [AXHandle]
    private let list: AXHandle?, count: Int

    /// What is chosen around a file and was just copied: ⌥⌘V moves it into whatever folder is open then. Nil when no file is chosen.
    init?(copying file: AXUIElement) {
        let chosen = Self.chosen(around: file)
        items = chosen.compactMap { url in
            let isFolder = if case .folder = Finder.entry(url) { true } else { false }
            return FileMoves.Item(url, name: url.lastPathComponent, isFolder: isFolder)
        }
        guard !items.isEmpty else { return nil }
        (source, self.chosen, destination, others, list, count) = (AXHandle(ref: file), chosen, nil, [], nil, 0)
    }

    /// Nil when it is not about files, or the disk does not say enough about them.
    init?(from: Target, to: Target, in snapshot: Snapshot, handle: @Sendable (ElementID) async throws -> AXUIElement) async throws {
        guard snapshot.app.bundleID == Finder.bundleID, let first = snapshot.file(at: from) else { return nil }
        let onto = snapshot.file(at: to)
        if case .file? = onto?.entry { throw DriverError.unsupported("that is a file and not a folder, so nothing can be dropped into it") }
        let source = AXHandle(ref: try await handle(first.id))
        guard let mine = Finder.address(of: source.ref) else { throw DriverError.targetChanged("it is gone") }
        // The folders on the way to a column are chosen too, each in its own list.
        let live = first.isSelected ? Self.chosen(around: source.ref) : [mine]
        guard live.contains(mine) else { throw DriverError.targetChanged("other items are chosen now") }
        var items: [FileMoves.Item] = [], seen: Set<URL> = []
        for file in snapshot.elements where file.id == first.id || first.isSelected && file.isSelected {
            guard snapshot.file(at: .element(file.id))?.id == file.id, let url = try await Finder.address(of: handle(file.id)), live.contains(url), seen.insert(url).inserted else { continue }
            guard file.id != onto?.id else { throw DriverError.unsupported("the folder to drop them on is one of the chosen items itself; click the items that should move first") }
            let isFolder = if case .folder? = file.entry { true } else { false }
            guard let item = FileMoves.Item(url, name: file.label, isFolder: isFolder) else { return nil }
            items.append(item)
        }
        guard seen == live else { throw DriverError.unsupported("\(live.count) items are chosen in this list, more than can be seen; click the items that should move first") }
        self.source = source
        var others: [AXHandle] = []
        for file in snapshot.elements.filter({ $0.entry != nil && $0.entry != .sidebar && $0.role != "Row" }).suffix(30) { others.append(AXHandle(ref: try await handle(file.id))) }
        self.others = others
        list = source.ref.ancestors.first { ["AXOutline", "AXList", "AXTable"].contains(AXTree.copy($0, "AXRole") as? String) }.map(AXHandle.init)
        count = list.map(Self.length) ?? 0
        chosen = live
        self.items = items
        destination = if let onto { try await Finder.address(of: handle(onto.id)).flatMap { FileID($0.path) } } else { nil }
    }

    /// Finder's own answer right before the button goes down. Also counts what is chosen further down, where nobody sees it.
    func isExactlyChosen() throws {
        let now = Self.chosen(around: source.ref)
        guard let mine = Finder.address(of: source.ref) else { throw DriverError.targetChanged("it is gone") }
        guard now.contains(mine) else {
            // Dragged without being chosen, it goes alone.
            guard chosen.count == 1 else { throw DriverError.targetChanged("other items are chosen now") }
            return
        }
        guard now == chosen else { throw DriverError.targetChanged("other items are chosen now") }
    }

    /// After a click on one of several chosen files Finder waits whether it becomes a double click, and only then lets go of the others.
    /// Whoever drags before that takes them along.
    static func isAlone(_ file: AXUIElement) async throws -> Bool {
        guard let url = Finder.address(of: file) else { return true }
        for _ in 0..<25 {
            if chosen(around: file) == [url] { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    static func isChosen(_ file: AXUIElement) -> Bool { Finder.address(of: file).map(chosen(around: file).contains) ?? false }

    /// Makes this the only chosen file, by telling the list. False when the list does not take it.
    static func choose(_ file: AXUIElement, by input: InputPoster) throws -> Bool {
        for place in file.ancestors.dropFirst() {
            for name in ["AXSelectedRows", "AXSelectedChildren"] where place.canSet(name) {
                // Icons lie in sections of the list that knows what is chosen, so what counts is the group around the file.
                let item = name == "AXSelectedRows" ? file.ancestors.first { AXTree.copy($0, "AXRole") as? String == "AXRow" } : file.ancestors.first { AXTree.copy($0, "AXRole") as? String == "AXGroup" }
                guard let item else { return false }
                return try input.effect { AXUIElementSetAttributeValue(place, name as CFString, [item] as CFArray) } == .success
            }
        }
        return false
    }

    private static func chosen(around file: AXUIElement) -> Set<URL> {
        for place in file.ancestors {
            guard ["AXOutline", "AXList", "AXTable"].contains(AXTree.copy(place, "AXRole") as? String) else { continue }
            let rows = ["AXSelectedRows", "AXSelectedChildren"].lazy.compactMap { AXTree.copy(place, $0) as? [AXUIElement] }.first
            // A section of the icons is a list as well, and knows nothing about it.
            guard let rows else { continue }
            return Set(rows.compactMap(url))
        }
        return []
    }

    private static func url(in e: AXUIElement) -> URL? {
        if let url = AXTree.first("AXURL", in: e) as? URL { return url }
        // A row that has lost its address: the first cell with a name.
        for cell in [e] + (AXTree.copy(e, "AXChildren") as? [AXUIElement] ?? []) {
            for part in AXTree.copy(cell, "AXChildren") as? [AXUIElement] ?? [] { if let url = Finder.address(of: part) { return url } }
        }
        return nil
    }

    private static func length(_ list: AXHandle) -> Int {
        for name in ["AXRows", "AXChildren"] {
            var count: CFIndex = 0
            if AXUIElementGetAttributeValueCount(list.ref, name as CFString, &count) == .success { return count }
        }
        return 0
    }

    /// The disk is ahead of the window by half a second. Then the item goes, and the icons glide into the gap: whoever aims at one
    /// meanwhile misses it.
    private func rest() async throws {
        guard let list else { return }
        for _ in 0..<30 where Self.length(list) == count { try await Task.sleep(for: .milliseconds(50)) }
        var last = others.map { AXTree.frame(of: $0.ref) }, calm = 0
        for _ in 0..<20 where calm < 4 {
            try await Task.sleep(for: .milliseconds(60))
            let now = others.map { AXTree.frame(of: $0.ref) }
            calm = now == last ? calm + 1 : 0
            last = now
        }
    }

    /// Returns when the disk says that every item is in the folder. Throws when not, and says which it was: nothing, or a part.
    /// `isAsking` tells whether something else has come to the front, such as Finder's question whether to replace a file.
    func arrive(isAsking: () -> Bool) async throws {
        func arrived() -> Int {
            items.count { item in item.id.folder.map { now in destination.map { $0 == now } ?? (now != item.from) } ?? false }
        }
        var asked = 0
        for _ in 0..<60 {
            if arrived() == items.count { return try await rest() }
            // A window that tells how far it is comes and goes by itself. A question stays.
            asked = isAsking() ? asked + 1 : 0
            if asked > 24 { throw DriverError.partlyDone("Finder is asking something") }
            try await Task.sleep(for: .milliseconds(50))
        }
        let count = arrived(), elsewhere = items.count { $0.id.folder != $0.from } - count
        if count == items.count { return try await rest() }
        if count == 0, elsewhere == 0, !isAsking() { throw DriverError.unsupported(list == nil
            ? "nothing was moved: this shortcut moves copied files into the folder that is open, not into one that is only selected. Drag them onto the folder instead, or open it first"
            : "Finder moved nothing, everything is still where it was") }
        throw DriverError.partlyDone("\(count) of \(items.count) items arrived\(elsewhere > 0 ? ", \(elsewhere) went somewhere else" : "")")
    }
}
