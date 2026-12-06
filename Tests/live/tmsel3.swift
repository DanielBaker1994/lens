// tmsel3 PID LEN: same steps as ContextCapture.selectWeb, printing each
import ApplicationServices
import Foundation
let a = CommandLine.arguments
let app = AXUIElementCreateApplication(pid_t(a[1])!)
var fv: CFTypeRef?
AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &fv)
let f = fv as! AXUIElement
func attr(_ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(f, n as CFString, &v) == .success ? v : nil }
func param(_ n: String, _ arg: CFTypeRef) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyParameterizedAttributeValue(f, n as CFString, arg, &v) == .success ? v : nil }
let value = attr(kAXValueAttribute) as? String ?? ""
let want = (value as NSString).substring(to: Int(a[2])!)
let doc = param("AXStringForTextMarkerRange", param("AXTextMarkerRangeForUnorderedTextMarkers", [attr("AXStartTextMarker")!, attr("AXEndTextMarker")!] as CFArray)!) as! String
let ns = doc as NSString
let fs = (value as NSString).substring(to: 80)
let first = ns.range(of: fs)
print("fieldStart found at \(first.location); value starts: \(fs.debugDescription.prefix(60))")
if first.location == NSNotFound {
    let i = ns.range(of: "Hi Sarah").location
    print("doc around 'Hi Sarah': \(ns.substring(with: NSRange(location: i, length: 90)).debugDescription)")
}
let words = want.split(whereSeparator: \.isWhitespace).map(String.init)
print("head words: \(words.prefix(5))  tail words: \(words.suffix(5).map { $0.debugDescription })")
let di = ns.range(of: "Daniel").location
print("doc around Daniel: \(ns.substring(with: NSRange(location: max(0, di - 40), length: 70)).debugDescription)")
print("doc around Hi Sarah: \(ns.substring(with: NSRange(location: first.location, length: 40)).debugDescription)")
