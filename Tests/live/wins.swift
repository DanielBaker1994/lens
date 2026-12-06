// wins: on-screen windows (owner, layer, bounds, name) at layer != 0
import CoreGraphics
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
for w in list where (w[kCGWindowLayer as String] as? Int ?? 0) != 0 {
    print(w[kCGWindowOwnerName as String] ?? "?", w[kCGWindowOwnerPID as String] ?? "", w[kCGWindowLayer as String] ?? "", w[kCGWindowBounds as String] ?? "", w[kCGWindowName as String] ?? "")
}
