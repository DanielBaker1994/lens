import Foundation

/// The running build's version for the log, Settings & Files ▸ and `Lens version`: "1.0.102 (abc1234)".
/// Usage: `AppVersion.display` (falls back to "1.0.102" without a stamped commit, "dev" outside a bundle).
enum AppVersion {
    static var display: String { format(short: info("CFBundleShortVersionString"), commit: info("LensGitCommit")) }

    static func format(short: String?, commit: String?) -> String {
        guard let v = short, !v.isEmpty else { return "dev" }
        guard let c = commit, !c.isEmpty, c != "unknown" else { return v }
        return "\(v) (\(c))"
    }

    private static func info(_ key: String) -> String? {
        (Bundle.main.object(forInfoDictionaryKey: key) as? String)?.trimmingCharacters(in: .whitespaces)
    }
}
