import AppKit
import Foundation
import LensCore
import Security

/// Webex without its windows: the Webex REST API (webexapis.com) lists your chats and their files, downloads files
/// straight to ~/Downloads/Webex/<chat>/ (no pop-ups); `webexteams://` jumps the app to a chat (attachments are pasted
/// into its message box by TextIO.attach after Accessibility verification, never sent by Lens).
/// Token: Keychain item "lens-webex" (Lens's "Connect Webex" popup), or $LENS_WEBEX_TOKEN. API base: setting `webex_api`.
/// Usage: `try await Webex(config: c).rooms()`
struct Webex: Sendable {
    struct Room: Sendable { let id: String; let title: String; let type: String }
    struct FileRef: Sendable { let url: String; let messageID: String; let from: String; let created: String }

    enum Failure: Error, CustomStringConvertible {
        case noToken, unauthorized, invalidURL(String), http(Int, String)
        var description: String {
            switch self {
            case .noToken: "Webex is not connected: run \"Connect Webex\" in the Lens popup over Webex."
            case .unauthorized: "Webex token expired or was rejected (401). Run \"Connect Webex\" to paste a fresh token."
            case .invalidURL(let u): "Invalid Webex URL: \(u)"
            case .http(let c, let m): "Webex API \(c): \(m)"
            }
        }
    }

    static let keychainService = "lens-webex"
    private static let stateLock = NSLock()
    nonisolated(unsafe) private static var _tokenInvalidated = false

    let base: String
    let token: String

    init(config: Config) throws {
        base = (config.settings["webex_api"]?.string ?? "https://webexapis.com/v1").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let envToken = ProcessInfo.processInfo.environment["LENS_WEBEX_TOKEN"].flatMap { $0.isEmpty ? nil : $0 }
        guard !Self.tokenInvalidated,
              let t = envToken ?? Self.storedToken(),
              !t.isEmpty else { throw Failure.noToken }
        token = t
    }

    // MARK: token (Keychain)

    static var tokenInvalidated: Bool {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _tokenInvalidated }
        set { stateLock.lock(); _tokenInvalidated = newValue; stateLock.unlock() }
    }

    static func markUnauthorized() {
        tokenInvalidated = true
        Log.error("webex", "token rejected (401): marked disconnected until reconnected")
    }

    static func storedToken() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keychainService,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func store(token: String) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keychainService]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecAttrAccount as String] = "webex"
        add[kSecValueData as String] = Data(token.utf8)
        let ok = SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        if ok { tokenInvalidated = false }
        Log.info("webex", ok ? "token saved to the Keychain (lens-webex)" : "could not save the token to the Keychain")
        return ok
    }

    @discardableResult
    static func disconnect() -> Bool {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: keychainService]
        let status = SecItemDelete(query as CFDictionary)
        tokenInvalidated = false
        let ok = status == errSecSuccess || status == errSecItemNotFound
        Log.info("webex", ok ? "disconnected (Keychain token removed)" : "disconnect failed (Keychain status \(status))")
        return ok
    }

    static var connected: Bool {
        guard !tokenInvalidated else { return false }
        if let env = ProcessInfo.processInfo.environment["LENS_WEBEX_TOKEN"], !env.isEmpty { return true }
        return !(storedToken() ?? "").isEmpty
    }

    // MARK: API

    private func request(_ path: String, method: String = "GET", timeout: TimeInterval = 30) throws -> URLRequest {
        let raw = path.hasPrefix("http") ? path : base + path
        guard let url = URL(string: raw) else { throw Failure.invalidURL(raw) }
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.timeoutInterval = timeout
        return r
    }

    private func json(_ path: String) async throws -> [String: Any] {
        let started = Date()
        let (data, resp) = try await URLSession.shared.data(for: try request(path))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        Log.info("webex", "GET \(path.split(separator: "?").first ?? "") → \(code) in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
        if code == 401 {
            Self.markUnauthorized()
            throw Failure.unauthorized
        }
        guard code == 200 else { throw Failure.http(code, String(decoding: data.prefix(300), as: UTF8.self)) }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    /// Your chats, most recent activity first.
    func rooms() async throws -> [Room] {
        let items = try await json("/rooms?sortBy=lastactivity&max=200")["items"] as? [[String: Any]] ?? []
        return items.compactMap { i in
            guard let id = i["id"] as? String, let t = i["title"] as? String else { return nil }
            return Room(id: id, title: t, type: i["type"] as? String ?? "")
        }
    }

    /// Files posted in a chat (newest first, from its last 100 messages).
    func files(room: String) async throws -> [FileRef] {
        let q = room.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? room
        let items = try await json("/messages?roomId=\(q)&max=100")["items"] as? [[String: Any]] ?? []
        return items.flatMap { m -> [FileRef] in
            (m["files"] as? [String] ?? []).map {
                FileRef(url: $0, messageID: m["id"] as? String ?? "", from: m["personEmail"] as? String ?? "", created: m["created"] as? String ?? "")
            }
        }
    }

    /// File name and size without downloading (HEAD → Content-Disposition / Content-Length, 5 s timeout, failures logged).
    func info(_ url: String) async -> (name: String, size: Int) {
        let fallback = URL(string: url)?.lastPathComponent ?? "file"
        let host = URL(string: url)?.host ?? "webex"
        do {
            let (_, resp) = try await URLSession.shared.data(for: try request(url, method: "HEAD", timeout: 5))
            guard let h = resp as? HTTPURLResponse else {
                Log.error("webex", "HEAD \(host)/…/\(fallback): non-HTTP response")
                return (fallback, 0)
            }
            if h.statusCode == 401 {
                Self.markUnauthorized()
                return (fallback, 0)
            }
            if h.statusCode != 200 {
                Log.error("webex", "HEAD \(host)/…/\(fallback) → HTTP \(h.statusCode)")
                return (fallback, 0)
            }
            return (Self.filename(h) ?? fallback, Int(h.value(forHTTPHeaderField: "Content-Length") ?? "") ?? 0)
        } catch {
            if !(error is CancellationError) && (error as NSError).code != NSURLErrorCancelled {
                Log.error("webex", "HEAD \(host)/…/\(fallback) failed: \(error.localizedDescription)")
            }
            return (fallback, 0)
        }
    }

    /// Download into ~/Downloads/Webex/<chat>/ and return the saved file (never overwrites).
    func download(_ url: String, chat: String) async throws -> URL {
        let started = Date()
        let (tmp, resp) = try await URLSession.shared.download(for: try request(url))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 {
            Self.markUnauthorized()
            throw Failure.unauthorized
        }
        guard let h = resp as? HTTPURLResponse, code == 200 else { throw Failure.http(code, "download failed") }
        let name = Self.filename(h) ?? URL(string: url)?.lastPathComponent ?? "file"
        let safeChat = UniquePath.sanitizeFolder(chat, fallback: "chat")
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/Webex/\(safeChat)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = URL(fileURLWithPath: UniquePath.next(in: dir.path, name: name, exists: FileManager.default.fileExists(atPath:)))
        try FileManager.default.moveItem(at: tmp, to: dest)
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dest.path)
        Log.info("webex", "downloaded \(dest.lastPathComponent) (\((try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) bytes) to \(dir.path) in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
        return dest
    }

    /// Bring the Webex app to a chat.
    static func open(room: String) {
        let q = room.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? room
        guard let url = URL(string: "webexteams://im?space=\(q)") else {
            Log.error("webex", "invalid room URL for chat \(room.prefix(24))")
            return
        }
        NSWorkspace.shared.open(url)
        Log.info("webex", "opened chat \(room.prefix(24))… in the Webex app")
    }

    static func filename(_ h: HTTPURLResponse) -> String? {
        guard let cd = h.value(forHTTPHeaderField: "Content-Disposition"),
              let r = cd.range(of: #"filename\*?=(?:UTF-8'')?"?([^";]+)"?"#, options: .regularExpression) else { return nil }
        var v = String(cd[r]).replacingOccurrences(of: #"^filename\*?=(?:UTF-8'')?"?"#, with: "", options: .regularExpression)
        v = v.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        let decoded = v.removingPercentEncoding ?? v
        let safe = UniquePath.sanitize(decoded, fallback: "")
        return safe.isEmpty ? nil : safe
    }
}
