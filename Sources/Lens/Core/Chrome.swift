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

    /// Open tabs first (title · host), then bookmarks not already open (★ title · host · profile).
    static func options() async -> [PickOption] {
        let r = await Runner.run("osascript -l JavaScript -e \(Template.quote(listTabs))", env: [:], timeout: 10)
        var open = Set<String>()
        var rows: [PickOption] = []
        if r.status != 0 {
            let err = r.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            Log.error("chrome", "listing tabs failed (exit \(r.status)): \(AppContext.short(err, 300))")
            rows.append(PickOption(title: "Open tabs unavailable (Chrome Automation denied or Chrome not running)", value: PickSources.errorMarker))
        } else {
            for line in r.stdout.split(separator: "\n") {
                let p = PickOption.parse(String(line))
                let url = p.value.split(separator: ":", maxSplits: 3).dropFirst(3).first.map(String.init) ?? ""
                open.insert(normalize(url))
                rows.append(PickOption(title: "\(p.title)  ·  \(host(url))", value: p.value))
            }
        }
        var bookmarkCount = 0
        for b in bookmarks() where !open.contains(normalize(b.url)) {
            rows.append(PickOption(title: "★ \(b.title)  ·  \(host(b.url))  ·  \(b.profile)", value: "url:" + b.url))
            bookmarkCount += 1
        }
        Log.info("chrome", "\(open.count) tabs, \(bookmarkCount) bookmarks offered")
        return rows
    }

    /// Focus a tab ("tab:WIN:INDEX:URL") or open a bookmark ("url:URL"), reusing an already-open tab if present.
    static func open(_ value: String) async -> Bool {
        if value.hasPrefix("tab:") {
            let parts = value.split(separator: ":", maxSplits: 3).map(String.init)
            guard parts.count >= 3, let winID = Int(parts[1]), let tabIdx = Int(parts[2]), tabIdx > 0 else { return false }
            let js = "function run(argv) { const c = Application('Google Chrome'); const w = c.windows.byId(Number(argv[0])); w.activeTabIndex = Number(argv[1]); w.index = 1; c.activate(); }"
            let r = await Runner.run("osascript -l JavaScript -e \(Template.quote(js)) -- \(Template.quote(String(winID))) \(Template.quote(String(tabIdx)))", env: [:], timeout: 10)
            Log.info("chrome", "focus tab \(tabIdx) of window \(winID) → exit \(r.status)")
            return r.status == 0
        }
        let url = value.hasPrefix("url:") ? String(value.dropFirst(4)) : value
        guard !url.isEmpty else { return false }
        let norm = normalize(url)
        let reuseJS = """
        function run(argv) {
            const c = Application('Google Chrome');
            const target = argv[0];
            const norm = u => u.endsWith('/') ? u.slice(0, -1) : u;
            for (const w of c.windows()) {
                const tabs = w.tabs();
                for (let i = 0; i < tabs.length; i++) {
                    if (norm(tabs[i].url()) === target) { w.activeTabIndex = i + 1; w.index = 1; c.activate(); return 'reused'; }
                }
            }
            return 'open';
        }
        """
        let check = await Runner.run("osascript -l JavaScript -e \(Template.quote(reuseJS)) -- \(Template.quote(norm))", env: [:], timeout: 10)
        if check.status == 0 && check.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "reused" {
            Log.info("chrome", "reused open tab for \(host(url))")
            return true
        }
        let r = await Runner.run("open -a 'Google Chrome' -- \(Template.quote(url))", env: [:], timeout: 10)
        Log.info("chrome", "open \(host(url)) → exit \(r.status)")
        return r.status == 0
    }

    enum OutlookTabResult: String, Sendable { case front, switched, opened, failed }

    /// Leaves an Outlook Web tab in front if active, switches to an open Outlook Web (compose preferred) tab, or opens `composeURL`.
    @MainActor
    static func focusOutlookWebTab(composeURL: String, customURL: String? = nil) async -> OutlookTabResult {
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.Chrome").isEmpty
        if running {
            let js = """
            function run(argv) {
                const c = Application('Google Chrome');
                const custom = (argv[0] || '').toLowerCase();
                const re = /^https?:\\/\\/(?:outlook\\.(?:live|office|office365|cloud)\\.com|outlook\\.office365\\.us|outlook\\.cloud\\.microsoft)(?:\\/|$|\\?)/i;
                const matches = u => !!u && (re.test(u) || (custom !== '' && u.toLowerCase().startsWith(custom)));
                const wins = c.windows();
                if (wins.length > 0) {
                    const front = wins.find(w => w.index() === 1) || wins[0];
                    const active = front.activeTab();
                    if (active && matches(active.url())) { front.index = 1; c.activate(); return 'front'; }
                }
                let fallback = null;
                for (const w of wins) {
                    const tabs = w.tabs();
                    for (let i = 0; i < tabs.length; i++) {
                        const u = tabs[i].url();
                        if (!matches(u)) continue;
                        if (u.toLowerCase().includes('/compose')) { w.activeTabIndex = i + 1; w.index = 1; c.activate(); return 'switched'; }
                        if (!fallback) fallback = { w: w, idx: i + 1 };
                    }
                }
                if (fallback) { fallback.w.activeTabIndex = fallback.idx; fallback.w.index = 1; c.activate(); return 'switched'; }
                return 'none';
            }
            """
            let custom = customURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let r = await Runner.run("osascript -l JavaScript -e \(Template.quote(js)) -- \(Template.quote(custom))", env: [:], timeout: 10)
            let res = r.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if r.status == 0, res == "front" || res == "switched" {
                Log.info("chrome", "outlook tab \(res)")
                return res == "front" ? .front : .switched
            }
            if r.status != 0 {
                Log.error("chrome", "outlook tab lookup failed (exit \(r.status)): \(AppContext.short(r.stderr, 200))")
            }
        }
        let openRes = await Runner.run("open -a 'Google Chrome' -- \(Template.quote(composeURL))", env: [:], timeout: 10)
        Log.info("chrome", "open outlook compose \(host(composeURL)) → exit \(openRes.status)")
        return openRes.status == 0 ? .opened : .failed
    }

    static func host(_ url: String) -> String { URL(string: url)?.host ?? "url" }

    private static func normalize(_ url: String) -> String {
        url.hasSuffix("/") ? String(url.dropLast()) : url
    }

    /// Bookmarks of every Chrome profile (Default, Profile 1…), labelled with the profile display name.
    static func bookmarks() -> [(title: String, url: String, profile: String)] {
        let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Google/Chrome")
        let profileNames = profileDisplayNames(in: base)
        let dirs = ((try? FileManager.default.contentsOfDirectory(atPath: base.path)) ?? [])
            .filter { $0 == "Default" || $0.hasPrefix("Profile ") }
            .sorted()
        var out: [(String, String, String)] = []
        var seen = Set<String>()
        for d in dirs {
            let label = profileNames[d] ?? d
            func walk(_ node: [String: Any]) {
                if node["type"] as? String == "url", let u = node["url"] as? String, let n = node["name"] as? String {
                    if seen.insert(normalize(u)).inserted { out.append((n, u, label)) }
                }
                for c in node["children"] as? [[String: Any]] ?? [] { walk(c) }
            }
            guard let data = try? Data(contentsOf: base.appendingPathComponent("\(d)/Bookmarks")),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let roots = json["roots"] as? [String: Any] else { continue }
            for case let r as [String: Any] in roots.values { walk(r) }
        }
        return out
    }

    private static func profileDisplayNames(in base: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: base.appendingPathComponent("Local State")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = json["profile"] as? [String: Any],
              let info = profile["info_cache"] as? [String: Any] else { return [:] }
        var names: [String: String] = [:]
        for (dir, raw) in info {
            if let dict = raw as? [String: Any], let name = dict["name"] as? String, !name.isEmpty {
                names[dir] = name
            }
        }
        return names
    }
}
