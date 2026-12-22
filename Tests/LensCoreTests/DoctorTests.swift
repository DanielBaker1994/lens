import Foundation
import Testing
@testable import LensCore

@Suite struct DoctorTests {
    func report(ax: Bool = true, mdgen: String? = "/bin/mdgen", rex: String? = "/bin/rex",
                bench: DoctorReport.Benchmark? = nil, errors: [String] = [], settings: Bool = true) -> DoctorReport {
        DoctorReport(accessibility: ax, ai: .init(usable: true, status: "available", benchmark: bench),
                     mdgenPath: mdgen, rexPath: rex,
                     settings: .init(exists: settings, actionCount: 12, errors: errors),
                     dictionaryWords: 3, ssh: .init(iniExists: true, iniHosts: 2, iniFolders: 5, sshConfigHosts: 7),
                     hotkey: "⌃⌥⇧⌘Space")
    }

    @Test func healthyReportText() {
        let t = DoctorReport.formatText(report())
        #expect(t.contains("granted"))
        #expect(t.contains("mdgen /bin/mdgen + rex /bin/rex"))
        #expect(t.contains("12 actions"))
        #expect(t.contains("3 words"))
        #expect(t.contains("2 ssh.ini host(s), 5 folder(s), 7 in ~/.ssh/config"))
        #expect(t.contains("⌃⌥⇧⌘Space"))
        #expect(!t.contains("AI benchmark"))
    }

    /// The Rex line: found + server answering, found + server down, not found.
    @Test func rexLine() {
        var r = report()
        #expect(DoctorReport.formatText(r).contains("ok Rex            /bin/rex\n") || DoctorReport.formatText(r).contains("ok Rex            /bin/rex"))
        r.rexServer = true
        #expect(DoctorReport.formatText(r).contains("ok Rex            /bin/rex, server answering"))
        r.rexServer = false
        #expect(DoctorReport.formatText(r).contains("-- Rex            /bin/rex, server not answering"))
        #expect(DoctorReport.formatText(report(rex: nil)).contains("-- Rex            not found: SSH to server…, Pane Shot"))
    }

    @Test func missingPiecesAreNamed() {
        let t = DoctorReport.formatText(report(ax: false, mdgen: nil, rex: nil, errors: ["line 3: bad"], settings: true))
        #expect(t.contains("Lens permissions"))
        #expect(t.contains("Haiku writing actions need mdgen + rex"))
        #expect(t.contains("1 error(s)"))
        #expect(t.contains("line 3: bad"))
        #expect(!report(rex: nil).haikuReady)
    }

    /// SSH to server…: Rex, the [rc] files, and sshpass for [pam] servers are named when missing.
    @Test func sshSpacesLine() {
        #expect(DoctorReport.formatText(report()).contains("ok SSH spaces     no [rc] rules (plain ssh)"))
        var r = report(rex: nil)
        r.ssh = .init(iniExists: true, iniHosts: 0, iniFolders: 0, sshConfigHosts: 0, rcRules: 2, rcMissing: ["prod.bashrc"], pamRules: 1, sshpassPath: nil)
        let t = DoctorReport.formatText(r)
        #expect(t.contains("-- SSH spaces     needs rex (Rex.app) installed; 2 [rc] rule(s), missing in rc/: prod.bashrc, 1 [pam] line(s) but sshpass is not on PATH"))
        r = report()
        r.ssh = .init(iniExists: true, iniHosts: 0, iniFolders: 0, sshConfigHosts: 0, rcRules: 1, pamRules: 1, sshpassPath: "/bin/sshpass")
        #expect(DoctorReport.formatText(r).contains("ok SSH spaces     1 [rc] rule(s), 1 [pam] line(s) (sshpass /bin/sshpass)"))
    }

    @Test func noSettingsFile() {
        let none = DoctorReport.formatText(report(settings: false))
        #expect(!none.contains("settings.toml") && !none.contains("Settings") && !none.contains("Config file"))
        #expect(DoctorReport.formatText(report(settings: true)).contains("Config file"))
    }

    @Test func benchmarkLines() {
        let pass = DoctorReport.formatText(report(bench: .init(seconds: 0.42, passed: true, detail: "fixed")))
        #expect(pass.contains("0.42s, pass"))
        let fail = DoctorReport.formatText(report(bench: .init(seconds: 1.5, passed: false, detail: "output unchanged")))
        #expect(fail.contains("FAIL"))
    }

    @Test func encodesToJSON() throws {
        let data = try JSONEncoder().encode(report())
        let obj = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(obj["hotkey"] as? String == "⌃⌥⇧⌘Space")
        #expect(obj["dictionaryWords"] as? Int == 3)
    }
}
