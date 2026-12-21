import AppKit

/// Opens one of Lens's own text files (settings.toml, ssh.ini, ~/.ssh/config, dictionary.txt, grammar-prompt.md, the log) in TextEdit,
/// never in whatever the system has as the default for `.toml` / `.ini` / `.log` (an IDE). Creates the file first when it is missing.
/// Usage: `TextFiles.open(Config.url)`
enum TextFiles {
    static let textEdit = "com.apple.TextEdit"

    static func open(_ url: URL, create: Bool = true) {
        let fm = FileManager.default
        if create, !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: url.path, contents: nil)
        }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: textEdit) else {
            Log.error("textfiles", "TextEdit not found; opening \(url.path) with the default app")
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error { Log.error("textfiles", "TextEdit could not open \(url.path): \(error.localizedDescription)") }
        }
    }
}
