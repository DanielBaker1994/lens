import Foundation

/// Which picture sits behind a glass panel. Pure rules; the app does the file reading and drawing.
/// Usage: `PhotoBackgrounds.pick(.rotate, bundled: names, last: "01-…jpg", random: Int.random)` → `.bundled("10-…jpg")`
public enum PhotoBackgrounds {
    public enum Choice: Equatable, Sendable {
        case bundled(String)       // a file name inside Resources/backgrounds
        case custom(String)        // an absolute path (the owner's own picture)
        case none                  // aurora only
    }

    /// `~` expanded; nil when `s` is not a path (a bare file name = a bundled one).
    public static func customPath(_ s: String) -> String? {
        if s.hasPrefix("~") { return (s as NSString).expandingTildeInPath }
        return s.hasPrefix("/") ? s : nil
    }

    /// A different photo than `last` (when there is another); `random` takes a count and returns 0..<count.
    public static func rotate(bundled: [String], last: String?, random: (Int) -> Int) -> String? {
        let names = bundled.sorted()
        guard !names.isEmpty else { return nil }
        let pool = names.filter { $0 != last }
        let list = pool.isEmpty ? names : pool
        return list[max(0, min(list.count - 1, random(list.count)))]
    }

    /// The choice for one panel open. `customReadable` says whether an absolute path can be used; a missing / unreadable
    /// custom file or an unknown bundled name falls back to rotate.
    public static func pick(_ photo: LensTheme.Photo, bundled: [String], last: String?,
                            customReadable: (String) -> Bool = { _ in true }, random: (Int) -> Int) -> Choice {
        func rotated() -> Choice { rotate(bundled: bundled, last: last, random: random).map(Choice.bundled) ?? .none }
        switch photo {
        case .off: return .none
        case .rotate: return rotated()
        case .file(let f):
            if let path = customPath(f) { return customReadable(path) ? .custom(path) : rotated() }
            return bundled.contains(f) ? .bundled(f) : rotated()
        }
    }

    /// Why a `file` setting is not used, for `Lens doctor`; nil when it is fine (or not a file).
    public static func problem(_ photo: LensTheme.Photo, bundled: [String], customReadable: (String) -> Bool) -> String? {
        guard case .file(let f) = photo else { return nil }
        if let path = customPath(f) { return customReadable(path) ? nil : "photo \(f) is missing or unreadable: rotating the bundled photos" }
        return bundled.contains(f) ? nil : "photo \(f) is not a bundled picture: rotating the bundled photos"
    }
}
