import Foundation

/// Upload › Pick files: one set of marks across every source (files on screen, whole file sets, files inside an
/// opened set or folder), keyed by file identity so a file marked twice goes once. The picker's levels each have
/// their own FileMarks (cursor, filter); this is what the upload takes.
/// Usage: `basket.sync(levelMarks)`; `basket.toggleSet(files)`; `basket.restore(into: &marks)`; `basket.files`
public struct UploadBasket: Sendable, Equatable {
    public private(set) var files: [ScreenFile] = []

    public init() {}

    public var count: Int { files.count }
    public var isEmpty: Bool { files.isEmpty }
    public func contains(_ id: String) -> Bool { files.contains { $0.id == id } }

    /// Adds files (each once, in order); set rows and missing files never go in.
    public mutating func add(_ more: [ScreenFile]) {
        var have = Set(files.map(\.id))
        for f in more where f.fileSet == nil && !f.missing && have.insert(f.id).inserted { files.append(f) }
    }

    public mutating func remove(_ ids: Set<String>) { files.removeAll { ids.contains($0.id) } }

    /// After Space / ⌃A / a click on a level: its file rows' marks become the basket's (set rows are `toggleSet`'s).
    public mutating func sync(_ marks: FileMarks) {
        let level = marks.files.filter { $0.fileSet == nil }
        remove(Set(level.filter { !marks.isMarked($0) }.map(\.id)))
        add(marks.markedFiles)
    }

    /// The marks a level shows when it opens or comes back: whatever of its files is in the basket.
    public func restore(into marks: inout FileMarks) {
        marks.restore(files.map(\.id))
    }

    /// Present files of a set (missing ones are left out).
    /// `existing` then `added`, each path once, in order (⌃O's choice added to what Send already holds).
    public static func merged(_ existing: [String], with added: [String]) -> [String] {
        var seen = Set<String>()
        return (existing + added).filter { seen.insert($0).inserted }
    }

    public static func present(_ setFiles: [ScreenFile]) -> [ScreenFile] { setFiles.filter { !$0.missing } }

    /// A set row is marked when every present file of it is in the basket (and it has one).
    public func isWhole(_ setFiles: [ScreenFile]) -> Bool {
        let p = Self.present(setFiles)
        return !p.isEmpty && p.allSatisfy { contains($0.id) }
    }

    /// Some, not all, of a set's present files are in the basket (the row shows a dash).
    public func isPartial(_ setFiles: [ScreenFile]) -> Bool {
        let p = Self.present(setFiles)
        return !isWhole(setFiles) && p.contains { contains($0.id) }
    }

    /// Space on a set row: all its present files in, or (all in already) all out.
    public mutating func toggleSet(_ setFiles: [ScreenFile]) {
        let p = Self.present(setFiles)
        if isWhole(setFiles) { remove(Set(p.map(\.id))) } else { add(p) }
    }

    /// The upload is exactly one whole set (nothing else marked): its name, so the folder box offers a subfolder of it.
    public func wholeSet(_ sets: [(name: String, files: [ScreenFile])]) -> String? {
        let ids = Set(files.map(\.id))
        return sets.first { s in
            let p = Self.present(s.files)
            return !p.isEmpty && Set(p.map(\.id)) == ids
        }?.name
    }
}
