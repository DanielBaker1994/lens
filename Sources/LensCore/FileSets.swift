import Foundation

/// One remembered file of a set: where it lives (and on which server). Nothing is copied: a set is a list of paths.
public struct FileSetItem: Sendable, Equatable, Hashable, Codable {
    public var path: String
    public var host: String?
    public var added: Date
    public var isFolder: Bool

    public init(path: String, host: String? = nil, added: Date = Date(), isFolder: Bool = false) {
        self.path = path
        self.host = host
        self.added = added
        self.isFolder = isFolder
    }

    public init(_ f: ScreenFile, added: Date = Date()) {
        self.init(path: f.path, host: f.host, added: added, isFolder: f.isFolder)
    }

    public var id: String { host.map { "\($0):\(path)" } ?? path }
    public var name: String { (path as NSString).lastPathComponent }
    /// The folder it lives in, `~` for home (`~/src/lens`); `host:` in front for a server file.
    public func folder(home: String = NSHomeDirectory()) -> String {
        let dir = (path as NSString).deletingLastPathComponent
        let shown = dir == home ? "~" : dir.hasPrefix(home + "/") ? "~" + dir.dropFirst(home.count) : dir
        return host.map { "\($0):\(shown)" } ?? shown
    }
}

/// A named group of files from anywhere, shown later as one folder.
public struct FileSet: Sendable, Equatable, Codable {
    public var name: String
    public var items: [FileSetItem]
    public var created: Date
    public var updated: Date

    public init(name: String, items: [FileSetItem] = [], created: Date = Date()) {
        self.name = name
        self.items = items
        self.created = created
        self.updated = created
    }
}

/// Every file set, most recently used first, and which one ⏎ adds to. Saved as JSON at
/// ~/Library/Application Support/lens/sets.json. Removing a file or deleting a set changes only this list, never the files.
/// Usage: `var s = FileSetStore(); s.add(files, to: "q4-review"); try s.save(to: url)`
public struct FileSetStore: Sendable, Equatable, Codable {
    public var sets: [FileSet] = []
    /// The set ⏎ adds to in the picker: the last one used.
    public var current: String?

    public init() {}

    public static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/lens/sets.json")

    public static func load(from url: URL = url) -> FileSetStore {
        guard let data = try? Data(contentsOf: url) else { return FileSetStore() }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return (try? d.decode(FileSetStore.self, from: data)) ?? FileSetStore()
    }

    public func save(to url: URL = url) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(self).write(to: url, options: .atomic)
    }

    public func set(named name: String) -> FileSet? { sets.first { $0.name == name } }
    public var currentSet: FileSet? { current.flatMap(set(named:)) }

    /// A name for a new set: trimmed, `/` and `:` swapped out, never empty.
    public static func clean(_ name: String) -> String {
        let s = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return s.isEmpty ? "files" : String(s.prefix(60))
    }

    /// Adds files to the set (made when missing), skipping ones it already has; it becomes the current set and moves
    /// to the top. Returns how many were new.
    @discardableResult
    public mutating func add(_ items: [FileSetItem], to rawName: String, now: Date = Date()) -> Int {
        let name = Self.clean(rawName)
        var s = set(named: name) ?? FileSet(name: name, created: now)
        var have = Set(s.items.map(\.id))
        var added = 0
        for it in items where have.insert(it.id).inserted {
            s.items.append(it)
            added += 1
        }
        s.updated = now
        sets.removeAll { $0.name == name }
        sets.insert(s, at: 0)
        current = name
        return added
    }

    /// Takes files out of a set (by id). The files stay where they are. Returns the removed items, in set order.
    @discardableResult
    public mutating func remove(_ ids: Set<String>, from name: String, now: Date = Date()) -> [FileSetItem] {
        guard let i = sets.firstIndex(where: { $0.name == name }) else { return [] }
        let gone = sets[i].items.filter { ids.contains($0.id) }
        sets[i].items.removeAll { ids.contains($0.id) }
        if !gone.isEmpty { sets[i].updated = now }
        return gone
    }

    /// Puts items back where they were (undo of `remove`), keeping their original order where possible.
    public mutating func restore(_ items: [FileSetItem], to name: String, at positions: [Int]) {
        guard let i = sets.firstIndex(where: { $0.name == name }) else { return }
        for (item, pos) in zip(items, positions).sorted(by: { $0.1 < $1.1 }) where !sets[i].items.contains(where: { $0.id == item.id }) {
            sets[i].items.insert(item, at: min(pos, sets[i].items.count))
        }
    }

    /// Deletes the list (never the files). Returns it, with its position, for undo.
    @discardableResult
    public mutating func delete(_ name: String) -> (set: FileSet, index: Int)? {
        guard let i = sets.firstIndex(where: { $0.name == name }) else { return nil }
        let s = sets.remove(at: i)
        if current == name { current = sets.first?.name }
        return (s, i)
    }

    public mutating func undelete(_ s: FileSet, at index: Int) {
        guard set(named: s.name) == nil else { return }
        sets.insert(s, at: min(index, sets.count))
    }

    /// Renames a set; false when the new name is taken or the set is gone.
    @discardableResult
    public mutating func rename(_ name: String, to rawNew: String) -> Bool {
        let new = Self.clean(rawNew)
        guard new != name, set(named: new) == nil, let i = sets.firstIndex(where: { $0.name == name }) else { return false }
        sets[i].name = new
        if current == name { current = new }
        return true
    }

    /// What saving `items` into `name` would do, before doing it: how many are new to that set and how many it
    /// already has (by full path). A set that doesn't exist yet takes them all. Usage: `store.preview(items, into: "q4")`
    public func preview(_ items: [FileSetItem], into name: String) -> (new: Int, already: Int) {
        var seen = Set<String>()
        let unique = items.filter { seen.insert($0.id).inserted }
        let have = Set(set(named: Self.clean(name))?.items.map(\.id) ?? [])
        let new = unique.filter { !have.contains($0.id) }.count
        return (new, unique.count - new)
    }

    /// The name "New Set…" gives a set before you type one: `Untitled set`, then `Untitled set 2`, … (never taken).
    public func untitledName() -> String {
        var name = "Untitled set", n = 2
        while set(named: name) != nil { name = "Untitled set \(n)"; n += 1 }
        return name
    }

    /// Makes `name` the set ⏎ adds to (it moves to the top).
    public mutating func use(_ name: String) {
        guard let i = sets.firstIndex(where: { $0.name == name }) else { return }
        let s = sets.remove(at: i)
        sets.insert(s, at: 0)
        current = name
    }
}

/// Names inside a zip of a set: flat (`Makefile`, `Makefile (twigly)`, `Makefile (twigly 2)`) or one folder per parent
/// (`lens/Makefile`, `twigly/Makefile`). Server files and missing files are left out by the caller.
/// Usage: `FileSetZip.names(items, layout: .flat)` → ["PRODUCT.pdf", "Makefile", "Makefile (twigly)"]
public enum FileSetZip {
    public enum Layout: String, Sendable { case flat, folders }

    public static func names(_ items: [FileSetItem], layout: Layout) -> [String] {
        var used = Set<String>()
        var out: [String] = []
        func take(_ candidate: String) -> String {
            if used.insert(candidate.lowercased()).inserted { return candidate }
            var n = 2
            while true {
                let c = numbered(candidate, n)
                if used.insert(c.lowercased()).inserted { return c }
                n += 1
            }
        }
        for it in items {
            let name = it.name
            let parent = ((it.path as NSString).deletingLastPathComponent as NSString).lastPathComponent
            switch layout {
            case .folders:
                out.append(take((parent.isEmpty ? "files" : parent) + "/" + name))
            case .flat:
                if !used.contains(name.lowercased()) {
                    out.append(take(name))
                } else {
                    let ext = (name as NSString).pathExtension
                    let stem = (name as NSString).deletingPathExtension
                    let tagged = "\(stem) (\(parent.isEmpty ? "copy" : parent))" + (ext.isEmpty ? "" : ".\(ext)")
                    out.append(take(tagged))
                }
            }
        }
        return out
    }

    /// `a (x).pdf` + 2 → `a (x 2).pdf`; `a.pdf` → `a 2.pdf`; `dir/a.pdf` → `dir 2/a.pdf`.
    static func numbered(_ name: String, _ n: Int) -> String {
        if let slash = name.firstIndex(of: "/") {
            return String(name[..<slash]) + " \(n)" + String(name[slash...])
        }
        let ext = (name as NSString).pathExtension
        var stem = (name as NSString).deletingPathExtension
        if stem.hasSuffix(")") && stem.contains("(") {
            stem = String(stem.dropLast()) + " \(n))"
        } else {
            stem += " \(n)"
        }
        return stem + (ext.isEmpty ? "" : ".\(ext)")
    }
}
