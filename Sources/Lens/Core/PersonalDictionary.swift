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
        var loaded: Set<String> = []
        for raw in content.split(whereSeparator: \.isNewline) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            loaded.insert(trimmed.lowercased())
            NSSpellChecker.shared.learnWord(trimmed)
        }
        words = loaded
    }

    func contains(_ word: String) -> Bool {
        words.contains(word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    func add(_ word: String) {
        let clean = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let key = clean.lowercased()
        guard !words.contains(key) else { return }
        words.insert(key)
        NSSpellChecker.shared.learnWord(clean)
        persist(appending: clean)
        Log.info("dict", "added '\(clean)' to \(Self.fileURL.path)")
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
            let header = "# Lens personal dictionary — one word per line (lines starting with # are ignored)\n"
            try? header.write(to: url, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.open(url)
    }

    private func persist(appending word: String) {
        let fm = FileManager.default
        let url = Self.fileURL
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var existing = (try? String(contentsOf: url, encoding: .utf8))
            ?? "# Lens personal dictionary — one word per line (lines starting with # are ignored)\n"
        if !existing.isEmpty && !existing.hasSuffix("\n") { existing += "\n" }
        existing += word + "\n"
        try? existing.write(to: url, atomically: true, encoding: .utf8)
    }
}
