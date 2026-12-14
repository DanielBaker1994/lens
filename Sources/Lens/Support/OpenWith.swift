import AppKit
import LensCore

/// Apple's own "Open With": the apps macOS has registered for a file (`NSWorkspace.urlsForApplications(toOpen:)`), the default first.
/// Shared by the right-click menu, ⌘K › Open With… and the text viewer's header menu.
/// Usage: `OpenWith.apps(for: [url])` → [TextEdit (default), Xcode, …]; `OpenWith.open([url], with: app.path)`.
@MainActor
enum OpenWith {
    /// Apps that can open every file (the default app of the first file marked default), Lens itself left out.
    static func apps(for urls: [URL]) -> [OpenWithApp] {
        guard let first = urls.first else { return [] }
        let ws = NSWorkspace.shared
        var common = Set(ws.urlsForApplications(toOpen: first).map(\.path))
        for u in urls.dropFirst() { common.formIntersection(ws.urlsForApplications(toOpen: u).map(\.path)) }
        let listed = ws.urlsForApplications(toOpen: first).filter { common.contains($0.path) }
        let apps = listed.map { OpenWithApp(name: name(of: $0), path: $0.path) }
        return OpenWithApp.ordered(apps, defaultPath: ws.urlForApplication(toOpen: first)?.path, excluding: [Bundle.main.bundlePath])
    }

    static func name(of app: URL) -> String { FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "") }

    static func icon(_ appPath: String) -> NSImage {
        let i = NSWorkspace.shared.icon(forFile: appPath)
        i.size = NSSize(width: 16, height: 16)
        return i
    }

    static func open(_ urls: [URL], with appPath: String) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: URL(fileURLWithPath: appPath), configuration: cfg) { _, error in
            if let error { Log.error("open-with", "\(appPath): \(error.localizedDescription)") }
        }
        Log.info("open-with", "\(urls.count) file(s) → \((appPath as NSString).lastPathComponent)")
    }

    /// `Other…`: the system's app picker.
    static func chooseOther(for urls: [URL], then: (() -> Void)? = nil) {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        p.allowsMultipleSelection = false
        p.prompt = "Open"
        p.message = "Choose an app to open \(urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files")"
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK, let app = p.url else { return }
        open(urls, with: app.path)
        then?()
    }

    /// The submenu of the right-click menu and the viewer: each app with its icon, the default first, then `Other…`.
    static func menu(for urls: [URL], other: @escaping () -> Void) -> NSMenu {
        let m = NSMenu(title: "Open With")
        let list = apps(for: urls)
        for a in list {
            let item = ClosureMenuItem("\(a.name)\(a.isDefault ? " (default)" : "")", symbol: nil) { open(urls, with: a.path) }
            item.image = icon(a.path)
            m.addItem(item)
            if a.isDefault, list.count > 1 { m.addItem(.separator()) }
        }
        if !list.isEmpty { m.addItem(.separator()) }
        m.addItem(ClosureMenuItem("Other…", symbol: nil) { other() })
        return m
    }
}
