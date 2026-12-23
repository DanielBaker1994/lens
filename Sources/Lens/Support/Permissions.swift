import AppKit
import ApplicationServices
import CoreGraphics
import LensCore

/// Everything macOS makes Lens ask for: Accessibility, Screen Recording, Automation of Google Chrome, Full Disk Access.
/// `request(openPane: true)` walks the missing ones ONE AT A TIME (raise it, bring its Settings pane to the front, wait
/// until it is granted or the timeout, then the next). `request(openPane: false)` (launch) only raises the Accessibility prompt.
/// The state is written to `~/Library/Caches/lens/permissions.json` for the CLI (`Lens permissions`, `Lens doctor`).
@MainActor
enum Permissions {
    nonisolated static let bundleID = "dev.danielbaker.lens"
    nonisolated static let chromeID = "com.google.Chrome"
    static var accessibility: Bool { AXIsProcessTrusted() }

    /// What each permission asked for so far in this run of the app (a request is not a grant).
    private static var raised: Set<PermissionKind> = []
    private static var current: PermissionKind?
    private static var walkTask: Task<Void, Never>?
    private static var automationAnswer: Bool?
    static var walking: Bool { walkTask != nil }

    nonisolated static var stateURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/lens/\(PermissionWalk.fileName)")
    }
    /// Seconds to wait for one permission before moving on (`LENS_PERMISSION_TIMEOUT` shortens it for tests).
    static var timeout: Double { Double(ProcessInfo.processInfo.environment["LENS_PERMISSION_TIMEOUT"] ?? "") ?? 120 }

    static var chromeRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: chromeID).isEmpty }

    // MARK: checks (never prompt)

    /// Automation of Chrome without asking: true granted; false denied, undecided, Chrome not running, or Chrome did not answer in 2 s
    /// (the call can block while Chrome is hung; one blocked call at a time, never a pile of stuck threads).
    nonisolated static func automationGranted() -> Bool {
        autoLock.lock()
        if autoInFlight { defer { autoLock.unlock() }; return autoLast }
        autoInFlight = true
        autoLock.unlock()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .utility).async {
            let ok = askChrome(ask: false) == noErr
            autoLock.lock(); autoLast = ok; autoInFlight = false; autoLock.unlock()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 2)
        autoLock.lock(); defer { autoLock.unlock() }
        return autoInFlight ? false : autoLast
    }
    nonisolated(unsafe) private static var autoInFlight = false
    nonisolated(unsafe) private static var autoLast = false
    private nonisolated static let autoLock = NSLock()

    /// `AEDeterminePermissionToAutomateTarget` for Chrome; with `ask` the system dialog may block until it is answered (off the main thread).
    nonisolated static func askChrome(ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: chromeID)
        return AEDeterminePermissionToAutomateTarget(target.aeDesc, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
    }

    /// No request API exists: reading a protected file fails without Full Disk Access (and lists Lens in the pane).
    nonisolated static func fullDiskGranted() -> Bool {
        let fd = Darwin.open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        if fd >= 0 { close(fd); return true }
        return false
    }

    nonisolated static func granted(_ k: PermissionKind) -> Bool {
        switch k {
        case .accessibility: AXIsProcessTrusted()
        case .screenRecording: CGPreflightScreenCaptureAccess()
        case .automation: automationGranted()
        case .fullDiskAccess: fullDiskGranted()
        }
    }

    /// Granted now, for all four (Automation and Full Disk Access are read off the main thread).
    static func grantedNow() async -> [PermissionKind: Bool] {
        await Task.detached { Dictionary(uniqueKeysWithValues: PermissionKind.allCases.map { ($0, granted($0))}) }.value
    }

    static func snapshot() async -> PermissionSnapshot {
        let g = await grantedNow()
        return PermissionSnapshot(states: PermissionWalk.statuses(granted: g, raised: raised, chromeRunning: chromeRunning),
                                  walking: walking, current: current, pid: getpid())
    }

    /// Last known Automation answer for the menu (it cannot be read on the main thread).
    private static var lastAutomation = true
    /// The permissions to show as missing in the menu: AX, Screen Recording and Full Disk Access live, Automation as of the last snapshot.
    static var missing: [PermissionKind] {
        PermissionKind.allCases.filter { k in
            switch k {
            case .automation: !lastAutomation && chromeRunning
            default: !granted(k)
            }
        }
    }

    /// What the menu bar nags about: only the two the app cannot work without. Chrome automation and Full Disk Access are optional
    /// (`Lens permissions` and `Lens doctor` still list them).
    static var missingRequired: [PermissionKind] { missing.filter { $0 == .accessibility || $0 == .screenRecording } }

    /// Writes the snapshot for the CLI.
    @discardableResult static func publish() async -> PermissionSnapshot {
        let s = await snapshot()
        lastAutomation = s.status(.automation) != .missing && s.status(.automation) != .asked
        try? FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? s.encoded().write(to: stateURL, options: .atomic)
        return s
    }

    // MARK: asking

    /// Walks the missing permissions one at a time (`openPane`), or at launch (`openPane` false) only raises the Accessibility prompt.
    /// A second call while a walk runs does nothing.
    static func request(openPane: Bool = true) {
        guard openPane else {
            if !accessibility { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary); raised.insert(.accessibility) }
            Log.info("permissions", "launch: ax=\(accessibility)")
            Task { await publish() }
            return
        }
        guard walkTask == nil else {
            Log.info("permissions", "walk already running (now: \(current?.rawValue ?? "?"))")
            Task { await publish() }
            return
        }
        walkTask = Task {
            await walk()
            walkTask = nil
            current = nil
            let s = await publish()
            Log.info("permissions", "walk done: " + PermissionKind.allCases.map { "\($0.rawValue)=\(s.status($0).rawValue)" }.joined(separator: " "))
        }
    }

    private static func walk() async {
        let queue = PermissionWalk.queue(states: await grantedNow(), chromeRunning: chromeRunning)
        Log.info("permissions", "walk: " + (queue.isEmpty ? "nothing missing" : queue.map(\.rawValue).joined(separator: ", ")))
        for k in queue {
            if await Task.detached(operation: { granted(k) }).value { continue }
            current = k
            raised.insert(k)
            await publish()
            raise(k)
            let end = Date().addingTimeInterval(timeout)
            var openedLate = false
            while Date() < end {
                try? await Task.sleep(for: .seconds(1))
                if await Task.detached(operation: { granted(k) }).value { break }
                // Automation: the system dialog was answered "Don't Allow" (or never shows again): the pane is the only way left
                if k == .automation, !openedLate, let a = automationAnswer, !a { openedLate = true; open(k.pane) }
            }
            let ok = await Task.detached(operation: { granted(k) }).value
            Log.info("permissions", "\(k.rawValue): \(ok ? "granted" : "not granted after \(Int(timeout)) s")")
            if ok && k == .screenRecording { ShotHelperService.shared.restart() }   // a grant reaches a running process only after a restart
            await publish()
        }
    }

    /// Raises one permission's system prompt and its pane.
    private static func raise(_ k: PermissionKind) {
        switch k {
        case .accessibility:
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            open(k.pane)
        case .screenRecording:
            _ = CGRequestScreenCaptureAccess()
            open(k.pane)
        case .automation:
            automationAnswer = nil
            DispatchQueue.global(qos: .userInitiated).async {
                let status = askChrome(ask: true)   // blocks while the dialog is up
                DispatchQueue.main.async { MainActor.assumeIsolated { automationAnswer = status == noErr } }
            }
        case .fullDiskAccess:
            _ = fullDiskGranted()   // the attempt lists Lens in the pane
            open(k.pane)
        }
    }

    /// Opens the exact pane and brings its window to the front (AeroSpace otherwise leaves it on another workspace).
    static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first?.activate()
            for bin in ["/opt/homebrew/bin/aerospace", "/usr/local/bin/aerospace"] where FileManager.default.isExecutableFile(atPath: bin) {
                let list = await Runner.run("\(bin) list-windows --all --format '%{window-id}|%{app-name}'", env: [:], timeout: 5)
                if let id = list.stdout.split(separator: "\n").first(where: { $0.contains("System Settings") })?.split(separator: "|").first {
                    _ = await Runner.run("\(bin) focus --window-id \(id)", env: [:], timeout: 5)
                }
                break
            }
        }
    }
}

/// The CLI's side: asks the running app (a different process) and reads what it wrote.
enum PermissionsCLI {
    static func appRunning() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: Permissions.bundleID).contains { $0.processIdentifier != getpid() }
    }

    /// Posts `name` (again every 1.5 s: the app may still be starting) until a snapshot written after the first post appears; nil = no answer in `seconds`.
    static func ask(_ name: Notification.Name, seconds: Double = 10) async -> PermissionSnapshot? {
        let since = Date().timeIntervalSince1970
        let end = Date().addingTimeInterval(seconds)
        var lastPost = Date.distantPast
        while Date() < end {
            if Date().timeIntervalSince(lastPost) > 1.5 {
                DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)
                lastPost = Date()
            }
            try? await Task.sleep(for: .milliseconds(150))
            if let s = read(), s.updated >= since { return s }
        }
        return nil
    }

    static func read() -> PermissionSnapshot? {
        (try? Data(contentsOf: Permissions.stateURL)).flatMap(PermissionSnapshot.decode)
    }
}
