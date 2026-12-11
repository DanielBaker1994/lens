import Foundation
import ScreenCaptureKit
import Carbon
// Spike S1/S2/S3 helper: hotkey dup status, screen-capture attribution, unix-socket echo.
setvbuf(stdout, nil, _IOLBF, 0)
var ref: EventHotKeyRef?
let st = RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(cmdKey|optionKey|controlKey|shiftKey),
    EventHotKeyID(signature: 0x74657374, id: 1), GetEventDispatcherTarget(), 0, &ref)
print("child hotkey hyper+s status=\(st)")
print("child preflight=\(CGPreflightScreenCaptureAccess())")
let sem = DispatchSemaphore(value: 0)
Task.detached {
    do { let c = try await SCShareableContent.current; print("child SCShareableContent ok displays=\(c.displays.count) windows=\(c.windows.count)") }
    catch { print("child SCShareableContent error=\(error.localizedDescription)") }
    sem.signal()
}
_ = sem.wait(timeout: .now() + 8)
let path = CommandLine.arguments[1]
unlink(path)
let fd = socket(AF_UNIX, SOCK_STREAM, 0)
var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
withUnsafeMutableBytes(of: &addr.sun_path) { p in _ = path.withCString { strncpy(p.baseAddress!.assumingMemoryBound(to: CChar.self), $0, p.count - 1) } }
withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
listen(fd, 8)
print("child listening")
var buf = [UInt8](repeating: 0, count: 64)
while true {
    let c = accept(fd, nil, nil); if c < 0 { break }
    while true { let n = read(c, &buf, 64); if n <= 0 { break }; _ = write(c, buf, n) }
    close(c)
}
