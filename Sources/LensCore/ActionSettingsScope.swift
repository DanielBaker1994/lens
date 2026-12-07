import Foundation

/// Which settings the ⚙ chip in a Lens panel header offers for the app in front.
/// Usage: `ActionSettingsScope(bundleID: ctx.bundleID, url: ctx.url)` → `.scp` over Ghostty or Finder
public enum ActionSettingsScope: Sendable, Equatable {
    /// Terminals and Finder: saved / common folders, ssh.ini, ~/.ssh/config.
    case scp
    /// Email (Outlook, Outlook Web, Gmail) and Webex: personal dictionary, live checking.
    case writing
    /// Anything else: settings.toml.
    case general

    public static let webexID = "Cisco-Systems.Spark"

    public init(bundleID: String, url: String?) {
        if DefaultActions.terminalIDs.contains(bundleID) || bundleID == "com.apple.finder" { self = .scp }
        else if bundleID == Self.webexID || DefaultActions.isEmailContext(bundleID: bundleID, url: url) { self = .writing }
        else { self = .general }
    }
}
