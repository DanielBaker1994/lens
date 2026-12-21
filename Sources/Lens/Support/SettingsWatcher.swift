import Foundation

/// Calls `onChange` (main thread) 0.5 s after settings.toml was edited, replaced (editors save by replacing the file) or created:
/// a DispatchSource on the file and on its folder, and a size + modification-time check so other files in the folder do nothing.
/// Usage: `watcher = SettingsWatcher(url: Config.url) { reload() }`; `watcher.stop()`.
@MainActor
final class SettingsWatcher {
    private let url: URL
    private let onChange: () -> Void
    private var fileSource: DispatchSourceFileSystemObject?
    private var folderSource: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?
    private var last: String

    init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
        last = Self.signature(url)
        watchFolder()
        watchFile()
    }

    func stop() {
        pending?.cancel()
        fileSource?.cancel(); fileSource = nil
        folderSource?.cancel(); folderSource = nil
    }

    /// The file as last seen by `Config.load()` (call after a reload the app made itself).
    func markSeen() { last = Self.signature(url) }

    static func signature(_ url: URL) -> String {
        let a = try? FileManager.default.attributesOfItem(atPath: url.path)
        guard let a else { return "missing" }
        return "\(a[.size] ?? 0)-\((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    }

    private func watch(_ path: String, events: DispatchSource.FileSystemEvent) -> DispatchSourceFileSystemObject? {
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: events, queue: .main)
        src.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.changed() } }
        src.setCancelHandler { close(fd) }
        src.resume()
        return src
    }

    private func watchFolder() { folderSource = watch(url.deletingLastPathComponent().path, events: [.write, .rename, .delete]) }
    private func watchFile() {
        fileSource?.cancel()
        fileSource = watch(url.path, events: [.write, .extend, .rename, .delete, .attrib])
    }

    private func changed() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.watchFile()   // a replaced file is a new inode: watch the new one
                let now = Self.signature(self.url)
                guard now != self.last else { return }
                self.last = now
                Log.info("config", "settings reloaded")
                self.onChange()
            }
        }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }
}
