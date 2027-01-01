import CryptoKit
import Foundation
import Security

/// The sign-in, readable for the app and its "Teilen" extension only. It never leaves this iPhone, except for RJ Love on the own paired watch.
enum ChatAccess {
    /// `ready` is false while the server is still older than this chat: then everything waits in the outbox.
    struct Account: Codable { var base: String; var token: String; var userID: String; var ready: Bool? }
    static let group = "group.de.rj.love"
    /// Can only be read while the iPhone is unlocked. The preview in a notification then knows whether it may show older messages.
    static var unlockedMark: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent("unlocked.mark") }
    #if os(iOS)
    static func leaveMark() { if let file = unlockedMark, !FileManager.default.fileExists(atPath: file.path) { try? Data("1".utf8).write(to: file, options: .completeFileProtection) } }
    #endif
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "de.rj.love.share", kSecAttrAccount as String: "account", kSecAttrAccessGroup as String: group]
    }
    static func save(_ account: Account?) {
        SecItemDelete(query as CFDictionary)
        guard let account, let data = try? JSONEncoder().encode(account) else { return }
        var item = query
        item[kSecValueData as String] = data; item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
    static func load() -> Account? {
        var item = query; item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Account.self, from: data)
    }
}

enum ChatSendError: LocalizedError {
    case signedOut, offline(String), refused(Int, String)
    var errorDescription: String? {
        switch self {
        case .signedOut: "Bitte zuerst RJ Love öffnen und anmelden."
        case .offline: "Keine Verbindung. Wird später gesendet."
        case .refused(_, let message): message
        }
    }
    /// Trying again helps, nothing was refused for good.
    var temporary: Bool { switch self { case .refused(let code, _): code == 401 || code == 408 || code == 429 || code >= 500; default: true } }
}

private final class ChunkProgress: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let report: @Sendable (Int64) -> Void
    init(_ report: @escaping @Sendable (Int64) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) { report(totalBytesSent) }
}

/// A small client of its own, because the extension cannot use the whole app.
struct ChatTransport: Sendable {
    let base: String, token: String
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 45; configuration.timeoutIntervalForResource = 600
        return URLSession(configuration: configuration)
    }()
    private struct Failure: Decodable { let message: String?; let received: Int64? }
    struct Upload: Decodable { let id: String; var size: Int64?; var received: Int64?; var ready: Bool? }

    init?(_ account: ChatAccess.Account? = ChatAccess.load()) { guard let account, account.ready != false else { return nil }; base = account.base; token = account.token }

    private func request(_ path: String, _ method: String, query: [URLQueryItem] = [], json: Data? = nil) throws -> URLRequest {
        guard var parts = URLComponents(string: base) else { throw ChatSendError.signedOut }
        parts.path = (parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path) + path
        if !query.isEmpty { parts.queryItems = query }
        guard let url = parts.url else { throw ChatSendError.signedOut }
        var request = URLRequest(url: url); request.httpMethod = method; request.httpBody = json
        request.setValue(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "13.13.0", forHTTPHeaderField: "X-RJ-App-Version")
        request.setValue("5", forHTTPHeaderField: "X-RJ-Protocol")
        #if os(watchOS)
        request.setValue("watch", forHTTPHeaderField: "X-RJ-Device")
        #endif
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        if json != nil { request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type") }
        return request
    }
    private func answer(_ request: URLRequest, body: Data? = nil, progress: (@Sendable (Int64) -> Void)? = nil) async throws -> (Int, Data) {
        do {
            let (data, response) = if let body { try await Self.session.upload(for: request, from: body, delegate: progress.map(ChunkProgress.init)) } else { try await Self.session.data(for: request) }
            guard let http = response as? HTTPURLResponse else { throw ChatSendError.offline("") }
            return (http.statusCode, data)
        } catch let error as ChatSendError { throw error }
        catch { if Task.isCancelled { throw CancellationError() }; throw ChatSendError.offline(error.localizedDescription) }
    }
    private func decoded<T: Decodable>(_ result: (Int, Data), as type: T.Type) throws -> T {
        guard (200..<300).contains(result.0) else { throw ChatSendError.refused(result.0, (try? JSONDecoder().decode(Failure.self, from: result.1))?.message ?? "Serverfehler (HTTP \(result.0)).") }
        do { return try JSONDecoder().decode(T.self, from: result.1) } catch { throw ChatSendError.refused(500, "Der Server hat eine ungültige Antwort gesendet.") }
    }

    /// `reply`: answered in the notification, "wrist" when that very likely happened on the watch.
    func send(id: String, payload: ChatPayload, reply: String? = nil) async throws -> ChatMessage {
        struct Answer: Decodable { let message: ChatMessage }
        var body = try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any] ?? [:]
        body["id"] = id
        var call = try request("/v1/chat/messages", "POST", json: JSONSerialization.data(withJSONObject: body))
        if let reply { call.setValue(reply, forHTTPHeaderField: "X-RJ-Reply") }
        return try decoded(await answer(call), as: Answer.self).message
    }

    /// The end of the conversation, for the preview in a notification. Reading it there does not count as read.
    struct Recent: Decodable { let messages: [ChatMessage]; var theme: Theme?; struct Theme: Decodable { var theme: String?; var bubble: String?; var bubble2: String? } }
    func recent(_ count: Int) async throws -> Recent {
        var call = try request("/v1/chat", "GET", query: [URLQueryItem(name: "limit", value: String(count))]); call.timeoutInterval = 12
        return try decoded(await answer(call), as: Recent.self)
    }
    func asset(_ id: String, small: Bool = false) async throws -> Data {
        let result = try await answer(request("/v1/assets/\(id)" + (small ? "/thumbnail" : ""), "GET"))
        guard result.0 == 200 else { throw ChatSendError.refused(result.0, "Nicht mehr da.") }
        return result.1
    }
    func heard(_ message: String, _ asset: String, _ share: Double) async {
        guard let body = try? JSONSerialization.data(withJSONObject: ["id": message, "asset_id": asset, "share": share]), let call = try? request("/v1/chat/heard", "POST", json: body) else { return }
        _ = try? await answer(call)
    }

    func schedule(id: String, payload: ChatPayload, plan: ChatPlanTime) async throws {
        struct Answer: Decodable {}
        var body = plan.body
        body["id"] = id; body["message"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload))
        _ = try decoded(await answer(try request("/v1/chat/scheduled", "POST", json: JSONSerialization.data(withJSONObject: body))), as: Answer.self)
    }

    static func fingerprint(_ file: URL) throws -> (String, Int64) {
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        var hash = SHA256(), size: Int64 = 0
        while let data = try autoreleasepool(invoking: { try handle.read(upToCount: 1 << 20) }), !data.isEmpty { hash.update(data: data); size += Int64(data.count) }
        return (hash.finalize().map { String(format: "%02x", $0) }.joined(), size)
    }
    func begin(name: String, mime: String, size: Int64, sha: String) async throws -> String {
        let body: [String: Any] = ["filename": name, "mime_type": mime, "size_bytes": size, "sha256": sha, "chunked": true]
        return try decoded(await answer(try request("/v1/assets", "POST", json: JSONSerialization.data(withJSONObject: body))), as: Upload.self).id
    }
    /// Asks how far an upload got. nil: the server no longer knows it and it has to start again.
    func state(_ id: String) async throws -> Upload? {
        do { return try decoded(await answer(try request("/v1/assets/\(id)/upload", "GET")), as: Upload.self) }
        catch ChatSendError.refused(404, _) { return nil }
    }
    func thumbnail(_ id: String, _ data: Data) async throws { _ = try decoded(await answer(try request("/v1/assets/\(id)/thumbnail", "POST"), body: data), as: Upload.self) }

    /// Sends what is still missing, in pieces that grow and shrink with the connection.
    func upload(_ file: URL, id: String, from start: Int64, size: Int64, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        var position = start, piece = 1 << 20, troubles = 0
        while position < size {
            try Task.checkCancellation()
            try handle.seek(toOffset: UInt64(position))
            guard let data = try handle.read(upToCount: piece), !data.isEmpty else { throw ChatSendError.refused(400, "Die Datei ist nicht mehr vollständig.") }
            let begun = Date.now, here = position
            var call = try request("/v1/assets/\(id)/chunk", "POST", query: [URLQueryItem(name: "offset", value: String(position))])
            call.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            do {
                let result = try await answer(call, body: data) { progress(here + $0) }
                if result.0 == 409, let known = (try? JSONDecoder().decode(Failure.self, from: result.1))?.received { position = known; troubles += 1; if troubles > 6 { throw ChatSendError.offline("") }; continue }
                if result.0 == 413 { guard piece > 1 << 18 else { throw ChatSendError.refused(413, "Der Server oder sein Proxy nimmt keine so großen Stücke an.") }; piece /= 2; continue }
                let state = try decoded(result, as: Upload.self)
                position = state.ready == true ? size : state.received ?? position + Int64(data.count)
                troubles = 0; progress(position)
                let took = Date.now.timeIntervalSince(begun)
                if took < 1.5 { piece = min(piece * 2, 8 << 20) } else if took > 8 { piece = max(piece / 2, 1 << 18) }
            } catch let error as ChatSendError where error.temporary {
                troubles += 1; piece = max(piece / 2, 1 << 18)
                if troubles > 3 { throw error }
                try await Task.sleep(for: .seconds(Double(troubles)))
                if let known = try? await state(id) { position = known.ready == true ? size : known.received ?? position }
            }
        }
    }
}
