import Foundation

/// The global keys Lens owns. `[hotkeys]` in settings.toml; an empty value turns a key off.
/// Usage: `let plan = HotkeyPlan.resolve(top: cfg.top, table: cfg.hotkeys); plan.entries` → what to register.
public enum HotkeySlot: String, CaseIterable, Sendable {
    case palette, screenshot, here, recent, tools, keys, chrome

    /// Defaults: Hyper+S opens on the tab you last ran something from (Tools at first), Hyper+X screenshots, Hyper+Space opens Tools (the app in front's rows), Hyper+/ the key sheet, Hyper+Y Chrome Tabs & Bookmarks; the tab keys are off.
    public var defaultSpec: String {
        switch self {
        case .palette: "hyper+s"
        case .screenshot: "hyper+x"
        case .here: "hyper+space"
        case .keys: "hyper+/"
        case .chrome: "hyper+y"
        case .recent, .tools: ""
        }
    }

    /// Hyper+S (and the Lens button) reopen on the tab you last ran something from; Hyper+Space, `tools` and `recent` are fixed.
    public var followsLastPill: Bool { self == .palette }

    /// The tab this key opens on (nil: screenshot, key sheet, or Chrome view).
    public var pill: Pill? {
        switch self {
        case .palette, .tools, .here: .tools
        case .recent: .recent
        case .screenshot, .keys, .chrome: nil
        }
    }
}

public struct HotkeyPlan: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let slot: HotkeySlot
        public let spec: String
    }
    /// Every non-empty, parsable key, in slot order.
    public var entries: [Entry] = []
    /// One line per key that cannot be used (bad spec, same key twice): shown in the menu bar health group and `Lens doctor`.
    public var problems: [String] = []

    public func spec(_ slot: HotkeySlot) -> String? { entries.first { $0.slot == slot }?.spec }

    /// `top` = top-level settings (old `hotkey = …` means `here`), `table` = the `[hotkeys]` table.
    public static func resolve(top: [String: TOMLValue], table: [String: TOMLValue]) -> HotkeyPlan {
        var plan = HotkeyPlan()
        var seen: [String: HotkeySlot] = [:]
        for slot in HotkeySlot.allCases {
            var spec = slot.defaultSpec
            if slot == .here, let old = top["hotkey"]?.string { spec = old }
            if let v = table[slot.rawValue]?.string { spec = v }
            spec = spec.trimmingCharacters(in: .whitespaces).lowercased()
            guard !spec.isEmpty else { continue }
            do {
                let (code, mods) = try HotkeySpec.parse(spec)
                let key = "\(code)/\(mods)"
                if let other = seen[key] {
                    plan.problems.append("Hotkey \(slot.rawValue): \(spec) is already \(other.rawValue)")
                    continue
                }
                seen[key] = slot
                plan.entries.append(Entry(slot: slot, spec: spec))
            } catch {
                plan.problems.append("Hotkey \(slot.rawValue): \(error)")
            }
        }
        return plan
    }

    /// "palette ⌃⌥⇧⌘S · screenshot ⌃⌥⇧⌘X · here ⌃⌥⇧⌘Space" for `Lens doctor`.
    public var summary: String {
        entries.isEmpty ? "none" : entries.map { "\($0.slot.rawValue) \(HotkeyFormat.display($0.spec))" }.joined(separator: " · ")
    }
}
