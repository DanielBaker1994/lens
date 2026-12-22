import Foundation

/// The four things macOS makes Lens ask for, in the order `Lens permissions` walks them.
/// Usage: `PermissionWalk.queue(states: snapshot.states, chromeRunning: true)` → what is still to raise, one at a time.
public enum PermissionKind: String, CaseIterable, Codable, Sendable {
    case accessibility, screenRecording, automation, fullDiskAccess

    /// Name on every surface (doctor, CLI, menu).
    public var title: String {
        switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen Recording"
        case .automation: "Automation (Google Chrome)"
        case .fullDiskAccess: "Full Disk Access"
        }
    }

    /// `x-apple.systempreferences` pane anchor.
    public var pane: String {
        switch self {
        case .accessibility: "Privacy_Accessibility"
        case .screenRecording: "Privacy_ScreenCapture"
        case .automation: "Privacy_Automation"
        case .fullDiskAccess: "Privacy_AllFiles"
        }
    }

    /// What it is for, one short clause (doctor, menu).
    public var why: String {
        switch self {
        case .accessibility: "reads the app in front and pastes"
        case .screenRecording: "screenshots"
        case .automation: "Chrome tabs and bookmarks"
        case .fullDiskAccess: "Recent Files in protected folders"
        }
    }
}

/// `granted`; `asked` = the request is raised and nobody has said yes yet; `missing` = not granted and not raised yet;
/// `notNeeded` = nothing to ask now (Chrome is not running, so Automation cannot be requested).
public enum PermissionStatus: String, Codable, Sendable {
    case granted, asked, missing, notNeeded
}

/// What the running app knows, written by the app and read by the CLI (`Lens permissions`, `Lens doctor`).
public struct PermissionSnapshot: Codable, Equatable, Sendable {
    public var states: [String: PermissionStatus]
    /// A walk is running now; `current` is the permission it is waiting on.
    public var walking: Bool
    public var current: PermissionKind?
    /// Seconds since 1970 when the app wrote this.
    public var updated: Double
    public var pid: Int32

    public init(states: [PermissionKind: PermissionStatus], walking: Bool = false, current: PermissionKind? = nil,
                updated: Double = Date().timeIntervalSince1970, pid: Int32 = 0) {
        self.states = Dictionary(uniqueKeysWithValues: states.map { ($0.key.rawValue, $0.value) })
        self.walking = walking; self.current = current; self.updated = updated; self.pid = pid
    }

    public func status(_ k: PermissionKind) -> PermissionStatus { states[k.rawValue] ?? .missing }
    public var allGranted: Bool { PermissionKind.allCases.allSatisfy { status($0) == .granted || status($0) == .notNeeded } }

    public static func decode(_ data: Data) -> PermissionSnapshot? { try? JSONDecoder().decode(PermissionSnapshot.self, from: data) }
    public func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

public enum PermissionWalk {
    /// Cache file the app writes and the CLI reads.
    public static let fileName = "permissions.json"

    /// The permissions still to raise, in walk order: granted ones are skipped, and Automation only when Chrome is running.
    public static func queue(states: [PermissionKind: Bool], chromeRunning: Bool) -> [PermissionKind] {
        PermissionKind.allCases.filter { k in
            if states[k] == true { return false }
            if k == .automation && !chromeRunning { return false }
            return true
        }
    }

    /// The status of each permission for a snapshot: granted, else asked when the walk raised it, else missing;
    /// Automation with Chrome closed is `notNeeded` unless it is granted.
    public static func statuses(granted: [PermissionKind: Bool], raised: Set<PermissionKind>, chromeRunning: Bool) -> [PermissionKind: PermissionStatus] {
        var out: [PermissionKind: PermissionStatus] = [:]
        for k in PermissionKind.allCases {
            if granted[k] == true { out[k] = .granted }
            else if k == .automation && !chromeRunning { out[k] = .notNeeded }
            else if raised.contains(k) { out[k] = .asked }
            else { out[k] = .missing }
        }
        return out
    }

    /// One line per permission for `Lens permissions` and `Lens doctor`: `ok`/`!!`/`--` mark, label, state.
    public static func lines(_ s: PermissionSnapshot) -> [(mark: String, label: String, text: String)] {
        PermissionKind.allCases.map { k in
            switch s.status(k) {
            case .granted: ("ok", k.title, "granted")
            case .asked: ("!!", k.title, "asked: waiting for you to allow Lens in the window that opened")
            case .missing: ("!!", k.title, "still missing (run: Lens permissions)")
            case .notNeeded: ("--", k.title, "not asked: Google Chrome is not running (start it, then run: Lens permissions)")
            }
        }
    }

    /// The text `Lens permissions` prints, or the reason there is nothing to show.
    public static func text(_ s: PermissionSnapshot?) -> String {
        guard let s else { return "Lens is not running: open it first (open -a Lens), then run: Lens permissions" }
        var out = lines(s).map { "\($0.mark) \($0.label.padding(toLength: 28, withPad: " ", startingAt: 0)) \($0.text)" }
        if s.walking, let c = s.current { out.append("Lens is asking for \(c.title) now; the rest follow one at a time.") }
        return out.joined(separator: "\n")
    }

    /// `Lens doctor` when the app is not running: the terminal's own answer would be wrong, so say nothing is known.
    public static let notRunningDoctor = "Lens is not running: permissions unknown (open Lens, then run: Lens doctor)"
}
