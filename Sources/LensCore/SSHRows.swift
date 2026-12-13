import Foundation

/// The SSH tab's rows: server work from any app. Ids and runs are the ones the rows had in Here (jobs, `Lens run`, `dev-run`
/// and the menu bar keep working); they live here, never in `DefaultActions` (nothing server-related is tied to the app in front).
/// SCP local → remote sends the Finder selection or the files on screen when there are any, else the line opens with Send empty.
/// Usage: `SSHRows.actions` → [SSH to server…, SCP remote → local, SCP local → remote]; `SSHRows.isRow(id:)`.
public enum SSHRows {
    public static let sshID = "terminal-ssh-space"
    public static let downID = "terminal-scp-down"
    public static let upID = "terminal-scp-up"
    public static let ids: [String] = [sshID, downID, upID]

    public static let actions: [Action] = {
        var ssh = Action(id: sshID, title: "SSH to server…", run: DefaultActions.sshSpaceRun)
        ssh.icon = "rectangle.split.1x2"
        ssh.keywords = ["ssh", "connect", "login", "server", "shell", "panes", "space", "workspace", "rex", "split"]
        var down = Action(id: downID, title: "SCP remote → local", run: "lens:mark-download")
        down.icon = "arrow.down.doc"
        down.keywords = ["scp", "ssh", "fetch", "download", "server", "files", "get", "pull", "copy", "remote", "local"]
        var up = Action(id: upID, title: "SCP local → remote", run: "lens:mark-upload")
        up.icon = "arrow.up.doc"
        up.keywords = ["scp", "ssh", "upload", "send", "server", "files", "put", "copy", "local", "remote"]
        return [ssh, down, up]
    }()

    public static func isRow(id: String) -> Bool { ids.contains(id) }

    /// What ⏎ does on the row (the footer verb).
    public static func verb(id: String) -> String? {
        switch id {
        case sshID: "Connect"
        case downID: "Download"
        case upID: "Upload"
        default: nil
        }
    }

    /// The one-line detail beside a row's title.
    public static func detail(id: String) -> String {
        switch id {
        case sshID: "stacked ssh panes in Rex"
        case downID: "fetch server files to this Mac"
        case upID: "send files to a server"
        default: ""
        }
    }
}
