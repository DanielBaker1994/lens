import AppKit
import Foundation
import LensCore

/// Chrome helpers for Outlook Web: bring the compose tab to the front (or open one).
/// Usage: `await Chrome.focusOutlookWebTab(composeURL:)`
enum Chrome {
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



}
