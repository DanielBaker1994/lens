import AppKit
import Foundation
import LensCore

/// Local personal dictionary (`~/external/lens/dictionary.txt`) synced with NSSpellChecker,
/// plus in-memory session-dismissed issues so dismissed suggestions stay quiet while drafting.
@MainActor
final class PersonalDictionary {
    static let shared = PersonalDictionary()

    static var fileURL: URL {
        Config.url.deletingLastPathComponent().appendingPathComponent("dictionary.txt")
    }

    private(set) var words: Set<String> = []
    private var sessionDismissed: Set<String> = []

    private init() {
        reload()
    }

    func reload() {
        guard let content = try? String(contentsOf: Self.fileURL, encoding: .utf8) else {
            words = []
            return
        }
        let file = DictionaryFile.parse(content)
        for w in file.words { NSSpellChecker.shared.learnWord(w) }
        words = file.keys
    }

    func contains(_ word: String) -> Bool {
        words.contains(word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    func add(_ word: String) {
        var file = currentFile()
        guard file.add(word) else { return }
        let clean = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard write(file) else { return }
        words = file.keys
        NSSpellChecker.shared.learnWord(clean)
        Log.info("dict", "added '\(clean)' to \(Self.fileURL.path)")
    }

    /// Removes a word from the file (case- and `'`/`’`-insensitive) and every spelling of it from the spell checker.
    func remove(_ word: String) {
        var file = currentFile()
        let clean = word.trimmingCharacters(in: .whitespacesAndNewlines)
        let stored = file.words.first { DictionaryFile(words: [$0]).contains(clean) } ?? clean
        guard file.remove(clean), write(file) else { return }
        words = file.keys
        let checker = NSSpellChecker.shared
        let spellings: Set = [stored, stored.replacingOccurrences(of: "’", with: "'"), stored.replacingOccurrences(of: "'", with: "’")]
        for s in spellings where checker.hasLearnedWord(s) { checker.unlearnWord(s) }
        Log.info("dict", "removed '\(clean)' from \(Self.fileURL.path)")
    }

    /// The saved words as written in dictionary.txt, sorted case-insensitively.
    var sortedWords: [String] {
        currentFile().words.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func dismissForSession(_ issue: WritingIssue) {
        sessionDismissed.insert(issue.dismissKey)
        Log.info("dict", "dismissed '\(issue.original)' (\(issue.category.rawValue)) for session")
    }

    func isDismissed(_ issue: WritingIssue) -> Bool {
        sessionDismissed.contains(issue.dismissKey)
    }

    func clearSessionDismissals() {
        sessionDismissed.removeAll()
    }

    var sessionDismissedCount: Int { sessionDismissed.count }

    func openFile() {
        let fm = FileManager.default
        let url = Self.fileURL
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let header = DictionaryFile.defaultHeader + "\n"
            try? header.write(to: url, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(url)
    }

    private func currentFile() -> DictionaryFile {
        DictionaryFile.parse((try? String(contentsOf: Self.fileURL, encoding: .utf8)) ?? "")
    }

    /// Atomic write; logs the file and the failure instead of losing the word silently.
    private func write(_ file: DictionaryFile) -> Bool {
        let url = Self.fileURL
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try file.serialized().write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            Log.error("dict", "could not write \(url.path): \(error.localizedDescription)")
            return false
        }
    }
}
