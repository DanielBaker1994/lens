import AppKit
import Foundation
import LensCore

/// Chrome tabs and bookmarks for the tab switcher. Tabs come from Chrome itself (osascript; macOS asks once to let
/// Lens control Chrome), bookmarks from each profile's Bookmarks file. Usage: `await Chrome.options()`
enum Chrome {
    static let listTabs = """
    const c = Application('Google Chrome'); const out = [];
    c.windows().forEach(w => w.tabs().forEach((t, i) => out.push(t.title() + '\\t' + 'tab:' + w.id() + ':' + (i + 1) + ':' + t.url())));
    out.join('\\n')
    """

    /// Open tabs first (title · host), then bookmarks not already open (★ title · host).
    static func options() async -> [PickOption] {
        let r = await Runner.run("osascript -l JavaScript -e \(Template.quote(listTabs))", env: [:], timeout: 10)
        if r.status != 0 { Log.error("chrome", "listing tabs: \(r.stderr.trimmingCharacters(in: .whitespacesAndNewlines))") }
        var open = Set<String>()
        var rows: [PickOption] = []
        for line in r.stdout.split(separator: "\n") {
            let p = PickOption.parse(String(line))
            let url = p.value.split(separator: ":", maxSplits: 3).dropFirst(3).first.map(String.init) ?? ""
            open.insert(url)
            rows.append(PickOption(title: "\(p.title)  ·  \(host(url))", value: p.value))
        }
        for b in bookmarks() where !open.contains(b.url) {
            rows.append(PickOption(title: "★ \(b.title)  ·  \(host(b.url))", value: "url:" + b.url))
        }
        Log.info("chrome", "\(open.count) tabs, \(rows.count - open.count) bookmarks offered")
        return rows
    }

    /// Focus a tab ("tab:WIN:INDEX:URL") or open a bookmark ("url:URL"), reusing a tab that already shows it.
    static func open(_ value: String) async -> Bool {
        if value.hasPrefix("tab:") {
            let parts = value.split(separator: ":", maxSplits: 3).map(String.init)
            guard parts.count >= 3 else { return false }
            let js = "const c = Application('Google Chrome'); const w = c.windows.byId(\(parts[1])); w.activeTabIndex = \(parts[2]); w.index = 1; c.activate();"
            let r = await Runner.run("osascript -l JavaScript -e \(Template.quote(js))", env: [:], timeout: 10)
            Log.info("chrome", "focus tab \(parts[2]) of window \(parts[1]) → exit \(r.status)")
            return r.status == 0
        }
        let url = String(value.dropFirst(4))
        let r = await Runner.run("open -a 'Google Chrome' \(Template.quote(url))", env: [:], timeout: 10)
        Log.info("chrome", "open \(url) → exit \(r.status)")
        return r.status == 0
    }

    static func host(_ url: String) -> String { URL(string: url)?.host ?? url }

    /// Bookmarks of every Chrome profile (Default, Profile 1…).
    static func bookmarks() -> [(title: String, url: String)] {
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome")
        let dirs = ((try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? []).filter { $0 == "Default" || $0.hasPrefix("Profile ") }
        var out: [(String, String)] = []
        var seen = Set<String>()
        func walk(_ node: [String: Any]) {
            if node["type"] as? String == "url", let u = node["url"] as? String, let n = node["name"] as? String {
                if seen.insert(u).inserted { out.append((n, u)) }
            }
            for c in node["children"] as? [[String: Any]] ?? [] { walk(c) }
        }
        for d in dirs {
            guard let data = try? Data(contentsOf: base.appendingPathComponent("\(d)/Bookmarks")),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let roots = json["roots"] as? [String: Any] else { continue }
            for case let r as [String: Any] in roots.values { walk(r) }
        }
        return out
    }
}
