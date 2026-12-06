// wins [OWNER]: on-screen windows, one per line, tab-separated: owner pid layer x y w h name (top-left coordinates).
// No argument: floating windows (layer != 0); with OWNER: every window of that app. Usage: wins "Google Chrome"
import CoreGraphics
let owner = CommandLine.arguments.dropFirst().first
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
for w in list {
    let name = w[kCGWindowOwnerName as String] as? String ?? "?", layer = w[kCGWindowLayer as String] as? Int ?? 0
    guard owner.map({ $0 == name }) ?? (layer != 0) else { continue }
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let r = ["X", "Y", "Width", "Height"].map { Int(b[$0] as? Double ?? 0) }
    print(name, w[kCGWindowOwnerPID as String] ?? "", layer, r[0], r[1], r[2], r[3], w[kCGWindowName as String] ?? "", separator: "\t")
}
