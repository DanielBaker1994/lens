import AppKit
import Carbon
// Spike S1/S2/S3 parent: an app opened with `open` (like Lens) that spawns the helper (like lens-shot).
let logPath = "/tmp/s1/result.txt"
var lines = [String]()
func say(_ s: String) { lines.append(s); try? lines.joined(separator: "\n").write(toFile: logPath, atomically: true, encoding: .utf8) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
var ref: EventHotKeyRef?
let st = RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(cmdKey|optionKey|controlKey|shiftKey),
    EventHotKeyID(signature: 0x70617265, id: 1), GetEventDispatcherTarget(), 0, &ref)
say("parent pid=\(getpid()) hotkey hyper+s status=\(st)")
say("parent preflight=\(CGPreflightScreenCaptureAccess())")
let sock = "/tmp/s1/child.sock"
let p = Process()
p.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/probe-child")
p.arguments = [sock]
let pipe = Pipe(); p.standardOutput = pipe; p.standardError = pipe
try! p.run()
say("child pid=\(p.processIdentifier)")
func connectSock() -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &addr.sun_path) { b in _ = sock.withCString { strncpy(b.baseAddress!.assumingMemoryBound(to: CChar.self), $0, b.count - 1) } }
    let r = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    return r == 0 ? fd : -1
}
func stats(_ t: [Double]) -> String { let s = t.sorted(); return String(format: "median %.0f µs, p95 %.0f µs, max %.0f µs", s[s.count/2], s[s.count*95/100], s.last!) }
DispatchQueue.global().async {
    let h = pipe.fileHandleForReading
    var acc = ""
    while !acc.contains("child listening") { let d = h.availableData; if d.isEmpty { break }; acc += String(decoding: d, as: UTF8.self) }
    DispatchQueue.main.async { say(acc.trimmingCharacters(in: .whitespacesAndNewlines)) }
    var one = [UInt8](repeating: 0, count: 8)
    var fresh = [Double]()
    for _ in 0..<100 {   // per press: connect, write, read reply, close (how bansho.sh / nc talk to the quick agent)
        let t = DispatchTime.now().uptimeNanoseconds
        let fd = connectSock(); _ = write(fd, "ping\n", 5); _ = read(fd, &one, 8); close(fd)
        fresh.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1000)
    }
    let fd = connectSock(); var kept = [Double]()
    for _ in 0..<200 {   // a kept-open connection
        let t = DispatchTime.now().uptimeNanoseconds
        _ = write(fd, "ping\n", 5); _ = read(fd, &one, 8)
        kept.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1000)
    }
    DispatchQueue.main.async {
        say("socket connect+ping+close: " + stats(fresh)); say("socket kept-open ping: " + stats(kept)); say("done")
        p.terminate(); exit(0)
    }
}
DispatchQueue.main.asyncAfter(deadline: .now() + 30) { say("timeout"); p.terminate(); exit(1) }
app.run()
