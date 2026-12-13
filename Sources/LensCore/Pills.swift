import Foundation

/// The palette's tab strip (a `pill` in code), in Tab order: `Tools · Recent Files · Recent Screenshots · SSH · Here`.
/// Tools is the flat numbered home (Hyper+S opens on it); Here is today's list (rows tied to the app in front);
/// the two Recent tabs are file lists; SSH is the three server rows, from any app.
/// `.recent` is the tab named "Recent Files" (the case keeps its old name: the `[hotkeys] recent` key and `recent.json` use it).
public enum Pill: String, CaseIterable, Sendable {
    case tools, recent, screenshots, ssh, here
    /// The one name every surface uses (strip, footer, key sheet, doctor, docs).
    public var title: String {
        switch self {
        case .tools: "Tools"
        case .recent: "Recent Files"
        case .screenshots: "Recent Screenshots"
        case .ssh: "SSH"
        case .here: "Here"
        }
    }
    /// The two file lists share one view (`RecentListView`).
    public var isFileList: Bool { self == .recent || self == .screenshots }
    /// Tools and SSH are numbered lists: bare 1–9 / ⌘1–⌘9 run the row.
    public var isNumbered: Bool { self == .tools || self == .ssh }
    /// Next in the strip, wrapping (Here → Tools).
    public var next: Pill { let a = Pill.allCases; return a[(a.firstIndex(of: self)! + 1) % a.count] }
    public var previous: Pill { let a = Pill.allCases; return a[(a.firstIndex(of: self)! + a.count - 1) % a.count] }
}

/// Which pill is showing, and the filter + selection each one keeps until the palette closes.
/// Usage: `var p = PillState(); p.open(on: .recent); p.switchTo(.tools, query: q, selected: s)` → the saved state of Tools.
public struct PillState: Equatable, Sendable {
    public struct Memory: Equatable, Sendable { public var query = ""; public var selected = 0; public init(query: String = "", selected: Int = 0) { self.query = query; self.selected = selected } }
    public private(set) var current: Pill = .here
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
    /// Hyper+S while open = next pill; a pill key on its own pill closes; Hyper+Space opens on Here.
    public static func press(_ slot: HotkeySlot, open: Bool, current: Pill) -> Press? {
        guard let target = slot.pill else { return nil }
        guard open else { return .open(target) }
        if slot == .palette { return .switchTo(current.next) }
        return target == current ? .close : .switchTo(target)
    }
}

/// Which control of a list step has the keyboard: the filter (typing) or the list (Space marks while a filter is typed).
public enum ListFocus: Equatable, Sendable { case filter, list }

/// Tab / ⇧Tab in the palette opened from the Review Drawer (it has no tabs): next / previous control (filter → list → filter).
/// On every other list step Tab is `PillKeys.move` (next / previous tab).
/// Usage: `TabKey.next(focus: .filter)` → `.list`
public enum TabKey {
    public static func next(focus: ListFocus) -> ListFocus { focus == .filter ? .list : .filter }
}
