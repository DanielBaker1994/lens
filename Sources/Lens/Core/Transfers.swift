import AppKit
import UserNotifications

/// File transfers that outlive the popup: the popup closes at once, the menu bar lists what is running (Cancel),
/// and a notification says when it is done (click = show the file). Usage:
/// `Transfers.shared.start(title: "report.pdf → utm:~", reveal: nil) { await work() }`
@MainActor
final class Transfers: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Transfers()

    struct Running { let id: UUID; let title: String; let started: Date; let task: Task<Void, Never> }
    struct Finished { let title: String; let ok: Bool; let message: String; let reveal: String? }

    private(set) var running: [Running] = []
    private(set) var finished: [Finished] = []
    /// the menu bar redraws on every change (and every few seconds while something runs, for the elapsed time)
    var onChange: (() -> Void)?
    private var ticker: Timer?
    private var asked = false

    /// Runs `work` in the background. `reveal`: the file to show when the notification is clicked.
    func start(title: String, reveal: String?, work: @escaping @MainActor () async -> Executor.Outcome) {
        askForNotifications()
        let id = UUID()
        let task = Task { @MainActor in
            let out = await work()
            self.finish(id: id, title: title, reveal: reveal, outcome: out)
        }
        running.append(Running(id: id, title: title, started: Date(), task: task))
        Log.info("transfer", "started: \(title)")
        if ticker == nil {
            ticker = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in MainActor.assumeIsolated { Transfers.shared.onChange?() } }
        }
        onChange?()
    }

    func cancel(_ id: UUID) {
        guard let r = running.first(where: { $0.id == id }) else { return }
        Log.info("transfer", "cancel: \(r.title)")
        r.task.cancel()   // Runner kills scp's process group
    }

    func elapsed(_ r: Running) -> String {
        let s = Int(Date().timeIntervalSince(r.started))
        return s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s"
    }

    private func finish(id: UUID, title: String, reveal: String?, outcome: Executor.Outcome) {
        running.removeAll { $0.id == id }
        let (ok, message): (Bool, String) = switch outcome {
        case .done(let m, _): (true, m ?? "Cancelled")
        case .result(let text, _, _, _, _, _): (true, text)
        case .failed(let m): (false, m)
        }
        let cancelled: Bool = { if case .done(nil, _) = outcome { return true }; return false }()
        finished.insert(Finished(title: title, ok: ok && !cancelled, message: cancelled ? "Cancelled" : message, reveal: ok ? reveal : nil), at: 0)
        finished = Array(finished.prefix(3))
        Log.info("transfer", "\(cancelled ? "cancelled" : ok ? "done" : "failed"): \(title)")
        if !cancelled { notify(title: ok ? "Lens: done" : "Lens: transfer failed", body: message.components(separatedBy: "\n").prefix(3).joined(separator: "\n"), reveal: ok ? reveal : nil) }
        if running.isEmpty { ticker?.invalidate(); ticker = nil }
        onChange?()
    }

    private func askForNotifications() {
        guard !asked else { return }
        asked = true
        let c = UNUserNotificationCenter.current()
        c.delegate = self
        c.requestAuthorization(options: [.alert, .sound]) { granted, _ in Log.info("transfer", "notifications \(granted ? "allowed" : "not allowed")") }
    }

    private func notify(title: String, body: String, reveal: String?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let reveal { content.userInfo = ["reveal": reveal] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let path = response.notification.request.content.userInfo["reveal"] as? String else { return }
        await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
