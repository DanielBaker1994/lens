import Foundation

/// Which settings the ⚙ chip in a Lens panel header offers for the active tool or frontmost app.
/// Usage: `ActionSettingsScope(bundleID: ctx.bundleID, url: ctx.url)` → `.scp` over Ghostty or Finder
public enum ActionSettingsScope: Sendable, Equatable {
    /// Terminals and Finder (or the SSH & SCP panel): saved / common folders, ssh.ini, ~/.ssh/config.
    case scp
    /// Email (Outlook, Outlook Web, Gmail) and Webex: File Sets (email) and Edit Servers & Folders… (no live checking any more).
    case writing
    /// Grammar fast… panel: last result, Test Claude, Show Files, prompt Markdown, history (never SSH/SCP).
    case grammar
    /// Anything else: ssh.ini (servers & folders).
    case general

    public static let webexID = "Cisco-Systems.Spark"

    public init(bundleID: String, url: String?) {
        if DefaultActions.terminalIDs.contains(bundleID) || bundleID == "com.apple.finder" { self = .scp }
        else if bundleID == Self.webexID || DefaultActions.isEmailContext(bundleID: bundleID, url: url) { self = .writing }
        else { self = .general }
    }

    /// Mode-aware ⚙ scope: inside a dedicated tool panel (Grammar fast…, SSH & SCP), scope to THAT tool
    /// rather than leaking unrelated frontmost-app settings (e.g. Terminal's SSH config inside Grammar fast…).
    public static func forPaletteMode(isGrammar: Bool, isSSHOrSCP: Bool, bundleID: String, url: String?) -> ActionSettingsScope {
        if isGrammar { return .grammar }
        if isSSHOrSCP { return .scp }
        return ActionSettingsScope(bundleID: bundleID, url: url)
    }
}
