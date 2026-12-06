import AppKit
import ApplicationServices

/// Event-driven focus/text/window tracking for the floating Lens widget: workspace app switches + one `AXObserver`
/// on the frontmost watched app, plus a slow fallback timer (only while a watched app is in front) for apps whose
/// AX notifications are quirky (e.g. Chrome tab/URL switches). Usage: `t.onEvent = { … }; t.start(); …; t.stop()`.
@MainActor
final class AXTracker {
    enum Event: Equatable {
        case appActivated, appDeactivated
        case focusChanged, focusedWindowChanged
        case valueChanged, selectionChanged
        case windowMoved, windowResized
        case fallbackTick
    }

    var onEvent: ((Event) -> Void)?
    /// Bundle ids worth observing (others: no observer, no timer, zero work).
    var watchedBundleIDs: () -> Set<String> = { [] }
    var fallbackInterval: TimeInterval = 2.0

    /// PID currently observed (nil = nothing attached).
    private(set) var observedPID: pid_t?
    private var observer: AXObserver?
    private var appElement: AXUIElement?
    /// Box handed to the C callback as refcon; retained while the observer lives, so a callback can never touch freed memory.
    private var refcon: Unmanaged<WeakBox>?
    private var registered: Set<String> = []
    private var textNotificationsWanted = false
    private var workspaceTokens: [NSObjectProtocol] = []
    private var fallbackTimer: Timer?
    private var running = false

    private static let structural: [String] = [
        kAXFocusedUIElementChangedNotification,
        kAXFocusedWindowChangedNotification,
        kAXWindowMovedNotification,
        kAXWindowResizedNotification,
    ]
    private static let textual: [String] = [
        kAXValueChangedNotification,
        kAXSelectedTextChangedNotification,
    ]

    func start() {
        guard !running else { return }
        running = true
        let nc = NSWorkspace.shared.notificationCenter
        let names: [(Notification.Name, Event)] = [
            (NSWorkspace.didActivateApplicationNotification, .appActivated),
            (NSWorkspace.didDeactivateApplicationNotification, .appDeactivated),
            (NSWorkspace.didTerminateApplicationNotification, .appDeactivated),
        ]
        for (name, event) in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.syncToFrontmost()
                    self.onEvent?(event)
                }
            }
            workspaceTokens.append(token)
        }
        syncToFrontmost()
        onEvent?(.appActivated)
    }

    func stop() {
        running = false
        let nc = NSWorkspace.shared.notificationCenter
        workspaceTokens.forEach { nc.removeObserver($0) }
        workspaceTokens = []
        detach()
        stopFallbackTimer()
    }

    /// Value/selection notifications fire on every keystroke (and constantly in a terminal), so they are only
    /// registered while the caller is actually checking a writing field.
    func setTextNotifications(_ on: Bool) {
        guard on != textNotificationsWanted else { return }
        textNotificationsWanted = on
        syncRegistrations()
    }

    /// Re-reads the frontmost app; attaches/detaches the observer and the fallback timer to match.
    func syncToFrontmost() {
        guard running else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let watched = front.flatMap { $0.bundleIdentifier }.map { watchedBundleIDs().contains($0) } ?? false
        guard watched, let pid = front?.processIdentifier else {
            detach()
            stopFallbackTimer()
            return
        }
        if observedPID != pid || observer == nil { attach(pid) }
        startFallbackTimer()
    }

    // MARK: Observer lifecycle

    private func attach(_ pid: pid_t) {
        detach()
        guard AXIsProcessTrusted() else { return }   // retried by the fallback timer once trusted
        var obs: AXObserver?
        guard AXObserverCreate(pid, axTrackerCallback, &obs) == .success, let obs else {
            Log.error("tracker", "AXObserverCreate failed for pid \(pid)")
            return
        }
        let app = AX.app(pid)
        observer = obs
        appElement = app
        observedPID = pid
        refcon = Unmanaged.passRetained(WeakBox(self))
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        syncRegistrations()
    }

    private func detach() {
        if let obs = observer {
            if let app = appElement {
                for n in registered { AXObserverRemoveNotification(obs, app, n as CFString) }
            }
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
        }
        registered = []
        observer = nil
        appElement = nil
        observedPID = nil
        refcon?.release()
        refcon = nil
    }

    private func syncRegistrations() {
        guard let obs = observer, let app = appElement, let refcon else { return }
        let want = Set(Self.structural + (textNotificationsWanted ? Self.textual : []))
        for n in registered.subtracting(want) {
            AXObserverRemoveNotification(obs, app, n as CFString)
            registered.remove(n)
        }
        for n in want.subtracting(registered) {
            let err = AXObserverAddNotification(obs, app, n as CFString, refcon.toOpaque())
            // .notificationUnsupported: the app never sends it (fallback timer covers that); still counts as "tried".
            if err == .success || err == .notificationAlreadyRegistered || err == .notificationUnsupported {
                registered.insert(n)
            }
        }
    }

    // MARK: Fallback timer

    private func startFallbackTimer() {
        guard fallbackTimer == nil else { return }
        let t = Timer(timeInterval: fallbackInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.observer == nil { self.syncToFrontmost() }
                self.onEvent?(.fallbackTick)
            }
        }
        t.tolerance = fallbackInterval * 0.25   // lets macOS coalesce wakeups: idle CPU stays ~0
        RunLoop.main.add(t, forMode: .common)
        fallbackTimer = t
    }

    private func stopFallbackTimer() {
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    fileprivate func deliver(_ name: String) {
        let event: Event
        switch name {
        case kAXFocusedUIElementChangedNotification: event = .focusChanged
        case kAXFocusedWindowChangedNotification: event = .focusedWindowChanged
        case kAXValueChangedNotification: event = .valueChanged
        case kAXSelectedTextChangedNotification: event = .selectionChanged
        case kAXWindowMovedNotification: event = .windowMoved
        case kAXWindowResizedNotification: event = .windowResized
        default: return
        }
        onEvent?(event)
    }
}

/// Weak reference passed through the AXObserver refcon.
private final class WeakBox: @unchecked Sendable {   // only read/written on the main thread
    weak var tracker: AXTracker?
    init(_ t: AXTracker) { tracker = t }
}

/// C callback: runs on the main run loop (the source is added to `CFRunLoopGetMain()`).
private func axTrackerCallback(_ observer: AXObserver, _ element: AXUIElement, _ name: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let box = Unmanaged<WeakBox>.fromOpaque(refcon).takeUnretainedValue()
    let n = name as String
    MainActor.assumeIsolated { box.tracker?.deliver(n) }
}
