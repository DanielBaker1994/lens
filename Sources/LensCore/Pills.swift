import Foundation

/// The palette's tab strip (a `pill` in code), in Tab order: `Tools · Recent Files · Recent Screenshots`.
/// Tools is the numbered home (Hyper+Space opens on it; Hyper+S opens on the last-run tab): its fixed rows 1–6, then the rows tied to the app in
/// front under an "IN <APP>" divider; the two Recent tabs are file lists. SSH & SCP is Tools row 3 (a panel, not a tab).
/// `.recent` is the tab named "Recent Files" (the case keeps its old name: the `[hotkeys] recent` key and `recent.json` use it).
public enum Pill: String, CaseIterable, Sendable {
    case tools, recent, screenshots
    /// The one name every surface uses (strip, footer, key sheet, doctor, docs).
    public var title: String {
        switch self {
        case .tools: "Tools"
        case .recent: "Recent Files"
        case .screenshots: "Recent Screenshots"
        }
    }
    /// The two file lists share one view (`RecentListView`).
    public var isFileList: Bool { self == .recent || self == .screenshots }
    /// Tools is the numbered list: bare 1–9 / ⌘1–⌘9 run the row.
    public var isNumbered: Bool { self == .tools }
    /// Next in the strip, wrapping (Recent Screenshots → Tools).
    public var next: Pill { let a = Pill.allCases; return a[(a.firstIndex(of: self)! + 1) % a.count] }
    public var previous: Pill { let a = Pill.allCases; return a[(a.firstIndex(of: self)! + a.count - 1) % a.count] }
}

/// Which pill is showing, and the filter + selection each one keeps until the palette closes.
/// Usage: `var p = PillState(); p.open(on: .recent); p.switchTo(.tools, query: q, selected: s)` → the saved state of Tools.
public struct PillState: Equatable, Sendable {
    public struct Memory: Equatable, Sendable { public var query = ""; public var selected = 0; public init(query: String = "", selected: Int = 0) { self.query = query; self.selected = selected } }
    public private(set) var current: Pill = .tools
    private var memory: [Pill: Memory] = [:]

    public init() {}

    /// The palette opens: every pill starts fresh.
    public mutating func open(on pill: Pill) { current = pill; memory = [:] }

    /// Leave the current pill (its `query` / `selected` are remembered) for `target`; returns what `target` remembered.
    @discardableResult
    public mutating func switchTo(_ target: Pill, query: String, selected: Int) -> Memory {
        memory[current] = Memory(query: query, selected: selected)
        current = target
        return memory[target] ?? Memory()
    }

    public func remembered(_ pill: Pill) -> Memory { memory[pill] ?? Memory() }
}

public enum PillKeys {
    public enum Move: Equatable, Sendable { case next, previous }

    /// Tab / ⇧Tab and ⌃Tab / ⌃⇧Tab always (one press, one pill); bare ← / → only when the filter is empty and the step gives → no row to open.
    /// Usage: `PillKeys.move(keyCode: 124, ctrl: false, shift: false, otherModifiers: false, queryEmpty: true, rightOpensRow: false)` → `.next`
    public static func move(keyCode: UInt16, ctrl: Bool, shift: Bool, otherModifiers: Bool, queryEmpty: Bool, rightOpensRow: Bool) -> Move? {
        guard !otherModifiers else { return nil }
        if keyCode == NavigationKey.Code.tab { return shift ? .previous : .next }
        guard !ctrl, !shift, queryEmpty, !rightOpensRow else { return nil }
        if keyCode == NavigationKey.Code.right { return .next }
        if keyCode == NavigationKey.Code.left { return .previous }
        return nil
    }

    public enum Press: Equatable, Sendable { case open(Pill), switchTo(Pill), close }

    /// What a pill hotkey does. `open` = the palette is up in its list step on `current`.
    /// Hyper+S while open = next pill; a pill key on its own pill closes; Hyper+Space goes to Tools (and closes there).
    /// Hyper+S (`HotkeySlot.followsLastPill`) opens on `last`, the tab a row was last run from; Hyper+Space and the dedicated
    /// keys (`[hotkeys] tools` / `recent`) always open on their own tab.
    public static func press(_ slot: HotkeySlot, open: Bool, current: Pill, last: Pill = .tools) -> Press? {
        guard let target = slot.pill else { return nil }
        guard open else { return .open(slot.followsLastPill ? last : target) }
        if slot == .palette { return .switchTo(current.next) }
        return target == current ? .close : .switchTo(target)
    }
}

/// The tab Hyper+S / the Lens button open on: the one a row was last *run* from (⏎, double click, number key,
/// ⌘K command, drag-out of a file), not one that was only browsed. Persisted in UserDefaults (`lens.palette.lastPill`).
/// Usage: `if let p = LastPill.recorded(.recent, fromDrawer: false) { defaults.set(p.rawValue, forKey: LastPill.key) }`;
/// `LastPill.pill(from: defaults.string(forKey: LastPill.key))` → the tab to open on.
public enum LastPill {
    public static let key = "lens.palette.lastPill"
    /// The saved tab; nothing saved or an unknown value = Tools.
    public static func pill(from raw: String?) -> Pill { raw.flatMap(Pill.init(rawValue:)) ?? .tools }
    /// What to save when a row is run on `pill`: nil from the Review Drawer's palette (it has no tabs, so it says nothing about them).
    public static func recorded(_ pill: Pill, fromDrawer: Bool) -> Pill? { fromDrawer ? nil : pill }
}

/// Which control of a list step has the keyboard: the filter (typing) or the list (Space marks while a filter is typed).
public enum ListFocus: Equatable, Sendable { case filter, list }

/// Tab / ⇧Tab in the palette opened from the Review Drawer (it has no tabs): next / previous control (filter → list → filter).
/// On every other list step Tab is `PillKeys.move` (next / previous tab).
/// Usage: `TabKey.next(focus: .filter)` → `.list`
public enum TabKey {
    public static func next(focus: ListFocus) -> ListFocus { focus == .filter ? .list : .filter }
}
