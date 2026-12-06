import Foundation
import Testing
@testable import LensCore

@Suite struct DoctorTests {
    func report(ax: Bool = true, mdgen: String? = "/bin/mdgen", herdr: String? = "/bin/herdr",
                bench: DoctorReport.Benchmark? = nil, errors: [String] = [], settings: Bool = true) -> DoctorReport {
        DoctorReport(accessibility: ax, ai: .init(usable: true, status: "available", benchmark: bench),
                     mdgenPath: mdgen, herdrPath: herdr,
                     settings: .init(exists: settings, actionCount: 12, errors: errors),
                     dictionaryWords: 3, ssh: .init(iniExists: true, iniHosts: 2, iniFolders: 5, sshConfigHosts: 7),
                     hotkey: "⌃⌥⇧⌘Space")
    }

    @Test func healthyReportText() {
        let t = DoctorReport.formatText(report())
        #expect(t.contains("granted"))
        #expect(t.contains("mdgen /bin/mdgen + herdr /bin/herdr"))
        #expect(t.contains("12 actions"))
        #expect(t.contains("3 words"))
        #expect(t.contains("2 ssh.ini host(s), 5 folder(s), 7 in ~/.ssh/config"))
        #expect(t.contains("⌃⌥⇧⌘Space"))
        #expect(!t.contains("AI benchmark"))
    }

    @Test func missingPiecesAreNamed() {
        let t = DoctorReport.formatText(report(ax: false, mdgen: nil, herdr: nil, errors: ["line 3: bad"], settings: true))
        #expect(t.contains("Lens permissions"))
        #expect(t.contains("Sonnet writing actions need mdgen + herdr"))
        #expect(t.contains("1 error(s)"))
        #expect(t.contains("line 3: bad"))
        #expect(!report(herdr: nil).sonnetReady)
    }

    @Test func noSettingsFile() {
        #expect(DoctorReport.formatText(report(settings: false)).contains("no settings.toml yet"))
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
