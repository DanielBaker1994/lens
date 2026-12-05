import AppKit
import Foundation
import LensCore
import Security

/// Webex without its windows: the Webex REST API (webexapis.com) lists your chats and their files, downloads files
/// straight to ~/Downloads/Webex/<chat>/ (no pop-ups), sends files, and `webexteams://` jumps the app to a chat.
/// Token: Keychain item "lens-webex" (Lens's "Connect Webex" popup), or $LENS_WEBEX_TOKEN. API base: setting `webex_api`.
/// Usage: `try await Webex(config: c).rooms()`
struct Webex {
    struct Room: Sendable { let id: String; let title: String; let type: String }
    struct FileRef: Sendable { let url: String; let messageID: String; let from: String; let created: String }

    enum Failure: Error, CustomStringConvertible {
        case noToken, http(Int, String)
        var description: String {
            switch self {
            case .noToken: "Webex is not connected: run \"Connect Webex\" in the Lens popup over Webex."
            case .http(let c, let m): "Webex API \(c): \(m)"
            }
        }
    }

    static let keychainService = "lens-webex"
    let base: String
    let token: String

    init(config: Config) throws {
        base = (config.settings["webex_api"]?.string ?? "https://webexapis.com/v1").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let t = ProcessInfo.processInfo.environment["LENS_WEBEX_TOKEN"] ?? Self.storedToken(), !t.isEmpty else { throw Failure.noToken }
        token = t
    }

    // MARK: token (Keychain)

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
        Log.info("webex", ok ? "token saved to the Keychain (lens-webex)" : "could not save the token to the Keychain")
        return ok
    }

    static var connected: Bool { ProcessInfo.processInfo.environment["LENS_WEBEX_TOKEN"] != nil || storedToken() != nil }

    // MARK: API

    private func request(_ path: String, method: String = "GET") -> URLRequest {
        var r = URLRequest(url: URL(string: path.hasPrefix("http") ? path : base + path)!)
        r.httpMethod = method
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.timeoutInterval = 30
        return r
    }

    private func json(_ path: String) async throws -> [String: Any] {
        let started = Date()
        let (data, resp) = try await URLSession.shared.data(for: request(path))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        Log.info("webex", "GET \(path.split(separator: "?").first ?? "") → \(code) in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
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

    /// File name and size without downloading (HEAD → Content-Disposition / Content-Length).
    func info(_ url: String) async -> (name: String, size: Int) {
        guard let (_, resp) = try? await URLSession.shared.data(for: request(url, method: "HEAD")), let h = resp as? HTTPURLResponse else {
            return (URL(string: url)?.lastPathComponent ?? "file", 0)
        }
        return (Self.filename(h) ?? URL(string: url)?.lastPathComponent ?? "file", Int(h.value(forHTTPHeaderField: "Content-Length") ?? "") ?? 0)
    }

    /// Download into ~/Downloads/Webex/<chat>/ and return the saved file.
    func download(_ url: String, chat: String) async throws -> URL {
        let started = Date()
        let (tmp, resp) = try await URLSession.shared.download(for: request(url))
        guard let h = resp as? HTTPURLResponse, h.statusCode == 200 else { throw Failure.http((resp as? HTTPURLResponse)?.statusCode ?? 0, "download failed") }
        let name = Self.filename(h) ?? URL(string: url)?.lastPathComponent ?? "file"
        let safeChat = chat.replacingOccurrences(of: "/", with: "-")
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/Webex/\(safeChat)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var dest = dir.appendingPathComponent(name)
        var n = 1
        while FileManager.default.fileExists(atPath: dest.path) {   // never overwrite: name (2).ext
            let ext = (name as NSString).pathExtension, stem = (name as NSString).deletingPathExtension
            n += 1
            dest = dir.appendingPathComponent(ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)")
        }
        try FileManager.default.moveItem(at: tmp, to: dest)
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dest.path)
        Log.info("webex", "downloaded \(dest.lastPathComponent) (\((try? dest.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) bytes) to \(dir.path) in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
        return dest
    }

    /// Post files (one message each, the API takes one file per message) to a chat.
    func send(files: [String], room: String) async throws {
        for path in files {
            let boundary = "lens-\(UUID().uuidString)"
            var r = request("/messages", method: "POST")
            r.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            let url = URL(fileURLWithPath: path)
            let data = try Data(contentsOf: url)
            var body = Data()
            func add(_ s: String) { body.append(Data(s.utf8)) }
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"roomId\"\r\n\r\n\(room)\r\n")
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"files\"; filename=\"\(url.lastPathComponent)\"\r\nContent-Type: application/octet-stream\r\n\r\n")
            body.append(data)
            add("\r\n--\(boundary)--\r\n")
            r.httpBody = body
            let started = Date()
            let (resp, h) = try await URLSession.shared.data(for: r)
            let code = (h as? HTTPURLResponse)?.statusCode ?? 0
            Log.info("webex", "sent \(url.lastPathComponent) (\(data.count) bytes) → \(code) in \(String(format: "%.1f", Date().timeIntervalSince(started)))s")
            guard code == 200 else { throw Failure.http(code, String(decoding: resp.prefix(300), as: UTF8.self)) }
        }
    }

    /// Bring the Webex app to a chat.
    static func open(room: String) {
        let q = room.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? room
        NSWorkspace.shared.open(URL(string: "webexteams://im?space=\(q)")!)
        Log.info("webex", "opened chat \(room.prefix(24))… in the Webex app")
    }

    static func filename(_ h: HTTPURLResponse) -> String? {
        guard let cd = h.value(forHTTPHeaderField: "Content-Disposition"),
              let r = cd.range(of: #"filename\*?=(?:UTF-8'')?"?([^";]+)"?"#, options: .regularExpression) else { return nil }
        var v = String(cd[r]).replacingOccurrences(of: #"^filename\*?=(?:UTF-8'')?"?"#, with: "", options: .regularExpression)
        v = v.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        return v.removingPercentEncoding ?? v
    }
}
