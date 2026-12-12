import Foundation

/// A file recorded from a real Rex server (`Tests/LensCoreTests/fixtures/`).
/// Usage: `let ls = try fixture("rex-ls.json")`
func fixture(_ name: String, file: String = #filePath) throws -> String {
    let dir = URL(fileURLWithPath: file).deletingLastPathComponent().appendingPathComponent("fixtures")
    return try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)
}
