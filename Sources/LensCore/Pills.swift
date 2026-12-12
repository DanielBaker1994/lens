import Foundation

/// The palette's pill strip: `Tools · Recent · Shots · Here`. Tools is the flat numbered home (Hyper+S opens on it); Here is
/// today's list (rows tied to the app in front); Recent and Shots are the file lists the first two Tools rows open.
public enum Pill: String, CaseIterable, Sendable {
    case tools, recent, shots, here
    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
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

    /// ⌃Tab / ⌃⇧Tab always; bare ← / → only when the filter is empty and the step gives → no row to open.
    /// Usage: `PillKeys.move(keyCode: 124, ctrl: false, shift: false, otherModifiers: false, queryEmpty: true, rightOpensRow: false)` → `.next`
    public static func move(keyCode: UInt16, ctrl: Bool, shift: Bool, otherModifiers: Bool, queryEmpty: Bool, rightOpensRow: Bool) -> Move? {
        guard !otherModifiers else { return nil }
        if keyCode == NavigationKey.Code.tab { return ctrl ? (shift ? .previous : .next) : nil }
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

/// Tab / ⇧Tab = next / previous control, nothing else (filter → list → filter). On a Tools list that has the focus, Tab on
/// row 1 or 2 opens that list (Recent Files, Recent Screenshots) instead of going back to the filter.
/// Usage: `TabKey.resolve(focus: .filter, shift: false, pill: .tools, selectedOpens: .recent)` → `.focus(.list)`
public enum TabKey {
    public enum Result: Equatable, Sendable { case focus(ListFocus), openPill(Pill) }

    public static func resolve(focus: ListFocus, shift: Bool, pill: Pill, selectedOpens: Pill?) -> Result {
        if focus == .list, !shift, pill == .tools, let p = selectedOpens { return .openPill(p) }
        return .focus(focus == .filter ? .list : .filter)
    }
}
