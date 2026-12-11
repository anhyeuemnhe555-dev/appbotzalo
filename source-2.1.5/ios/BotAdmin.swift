import SwiftUI
import PhotosUI
import Security
import UIKit

struct BotConfig: Codable, Equatable {
    var enabled = false
    var groupIDs: [String] = []
    var adminID = ""
    var replyText = ""
    var paymentText = ""
    var paymentImageURL = ""
    var stickerID = ""
    var warnLinks = false
    var warnFiles = false
    var dryRun = true
}

struct HistoryEntry: Codable, Identifiable {
    let id: String
    let time: String
    let kind: String
    let detail: String
    var title: String {
        switch kind {
        case "config": return "Cấu hình"
        case "test": return "Mô phỏng"
        case "dry_run": return "Chạy thử"
        case "sent": return "Đã gửi"
        case "send_error": return "Gửi không thành công"
        case "moderation": return "Cảnh báo nhóm"
        case "image": return "Ảnh QR"
        default: return kind
        }
    }
    var timestamp: String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: time) {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: time)?.formatted(date: .abbreviated, time: .shortened) ?? time
    }
}

struct ConsoleStatus: Decodable {
    struct Reading: Decodable {
        let kind: String
        let commandCount: Int?
        let groupCount: Int?
    }
    struct Event: Decodable {
        let at: String
        let kind: String
        let message: String
    }
    struct Sending: Decodable {
        let pending: Int
        let rejected: Int
    }
    let name: String
    let style: String
    let palette: String
    let guardEnabled: Bool
    let customerFast: Bool
    let aiReady: Bool
    let canStart: Bool
    let reading: Reading
    let events: [Event]
    let sendStatus: Sending?
    let sendSlowUntil: Double
    private enum CodingKeys: String, CodingKey {
        case name, style, palette, customerFast, aiReady, canStart, reading, events, sendStatus, sendSlowUntil
        case guardEnabled = "guard"
    }
}
private struct ConsoleAction: Encodable { let action: String }
private struct ConsoleProfile: Encodable { let name: String; let style: String; let palette: String }

private struct History: Decodable { let entries: [HistoryEntry] }
private struct Trial: Codable { let text: String }
private struct TrialResult: Decodable { let detail: String }
private struct PhotoResult: Decodable { let url: String }
private struct ErrorPayload: Decodable { let error: String? }

private enum APIError: LocalizedError {
    case address, authorization, invalidResponse, rejected(Int, String?), photo, storage, remixFileSize
    var errorDescription: String? {
        switch self {
        case .address: return "Nhập địa chỉ HTTPS của máy chủ, ví dụ https://bot.example.com."
        case .authorization: return "Khóa quản trị không hợp lệ hoặc đã đổi."
        case .invalidResponse: return "Máy chủ trả dữ liệu không đúng định dạng."
        case let .rejected(status, reason): return reason.map { "Máy chủ từ chối (\(status)): \($0)" } ?? "Máy chủ từ chối (\(status))."
        case .photo: return "Không đọc được ảnh. Hãy thử một ảnh khác."
        case .storage: return "Không lưu được khóa quản trị vào Keychain."
        case .remixFileSize: return "Không đọc được tệp MP3 hoặc tệp không có dữ liệu âm thanh."
        }
    }
}

private enum Credentials {
    static let service = "app.tiwen.zalobotadmin"
    static let baseKey = "botBaseURL"
    static func query(_ origin: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: origin]
    }
    static func read(_ origin: String) -> String {
        var search = query(origin)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess,
              let data = found as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
    static func save(_ token: String, for origin: String) throws {
        let filter = query(origin)
        let updated = [kSecValueData as String: Data(token.utf8)]
        let status = SecItemUpdate(filter as CFDictionary, updated as CFDictionary)
        if status == errSecSuccess { return }
        if status == errSecItemNotFound {
            var value = filter.merging(updated) { _, new in new }
            value[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            if SecItemAdd(value as CFDictionary, nil) == errSecSuccess { return }
        }
        throw APIError.storage
    }
    static func forget(_ origin: String) {
        SecItemDelete(query(origin) as CFDictionary)
    }
}

private final class RejectRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct API {
    static let session: URLSession = {
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 15
        options.timeoutIntervalForResource = 25
        options.httpShouldSetCookies = false
        options.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: options, delegate: RejectRedirects(), delegateQueue: nil)
    }()
    private static let mediaUploadSession: URLSession = {
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 45
        options.timeoutIntervalForResource = 90
        options.httpShouldSetCookies = false
        options.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: options, delegate: RejectRedirects(), delegateQueue: nil)
    }()
    let origin: String
    let token: String
    static func canonical(_ value: String) throws -> String {
        let input = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: input),
              parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/" else { throw APIError.address }
        var normalized = parts
        normalized.scheme = "https"
        normalized.host = host.lowercased()
        normalized.path = ""
        guard let origin = normalized.string else { throw APIError.address }
        return origin
    }
    func send<T: Decodable>(_ endpoint: String, method: String = "GET", body: Data? = nil,
                            contentType: String = "application/json", mediaDescription: String? = nil, musicTitle: String? = nil) async throws -> T {
        let data = try await request(endpoint, method: method, body: body, contentType: contentType,
            accept: "application/json", mediaDescription: mediaDescription, musicTitle: musicTitle)
        guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw APIError.invalidResponse }
        return value
    }
    func request(_ endpoint: String, method: String = "GET", body: Data? = nil,
                 contentType: String = "application/json", accept: String,
                 mediaDescription: String? = nil, musicTitle: String? = nil) async throws -> Data {
        guard let url = URL(string: origin + endpoint) else { throw APIError.address }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            request.setValue("1", forHTTPHeaderField: "X-Console-Action")
        }
        if let musicTitle {
            request.setValue(musicTitle, forHTTPHeaderField: "X-Music-Title")
            request.setValue("yes", forHTTPHeaderField: "X-Music-Approved")
        }
        if let mediaDescription {
            request.setValue(mediaDescription, forHTTPHeaderField: "X-Command-Media-Description")
        }
        let (data, response) = try await Self.session.data(for: request)
        return try checked(data, response, accept: accept)
    }

    private static let remixFileSession: URLSession = {
        let options = URLSessionConfiguration.ephemeral
        options.timeoutIntervalForRequest = 165
        options.timeoutIntervalForResource = 300
        options.httpShouldSetCookies = false
        options.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: options, delegate: RejectRedirects(), delegateQueue: nil)
    }()

    func uploadRemix(file: URL, size: Int, title: String) async throws -> Data {
        guard let url = URL(string: origin + "/api/music-library/remix") else { throw APIError.address }
        var request = URLRequest(url: url, timeoutInterval: 165)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("audio/mpeg", forHTTPHeaderField: "Content-Type")
        request.setValue(String(size), forHTTPHeaderField: "Content-Length")
        request.setValue("1", forHTTPHeaderField: "X-Console-Action")
        request.setValue("yes", forHTTPHeaderField: "X-Music-Approved")
        request.setValue(title, forHTTPHeaderField: "X-Music-Title")
        let (data, response) = try await Self.remixFileSession.upload(for: request, fromFile: file)
        return try checked(data, response, accept: "application/json", preserveForbidden: true)
    }

    func uploadCommandVideo(_ data: Data) async throws -> Data {
        guard let url = URL(string: origin + "/api/custom-command-video") else { throw APIError.address }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("video/mp4", forHTTPHeaderField: "Content-Type")
        request.setValue(String(data.count), forHTTPHeaderField: "Content-Length")
        request.setValue("1", forHTTPHeaderField: "X-Console-Action")
        let (receipt, response) = try await Self.mediaUploadSession.upload(for: request, from: data)
        return try checked(receipt, response, accept: "application/json", preserveForbidden: true)
    }

    private func checked(_ data: Data, _ response: URLResponse, accept: String, preserveForbidden: Bool = false) throws -> Data {
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if http.statusCode == 401 || (http.statusCode == 403 && !preserveForbidden) { throw APIError.authorization }
        guard (200..<300).contains(http.statusCode) else {
            let reason = (try? JSONDecoder().decode(ErrorPayload.self, from: data))?.error
            throw APIError.rejected(http.statusCode, reason)
        }
        if accept == "image/jpeg" {
            guard http.mimeType == "image/jpeg", data.count <= 256_000 else { throw APIError.invalidResponse }
        }
        return data
    }
}

struct CommandMediaReceipt: Decodable {
    let count: Int
    let descriptionStored: Bool?
}
struct CommandMediaGalleryItem: Decodable, Identifiable {
    let id: String
    var description: String
    let width: Int
    let height: Int
}
struct CommandMediaGallery: Decodable {
    let items: [CommandMediaGalleryItem]
    let count: Int
    var canDelete: Bool? = nil
}

enum CommandStateLoadingError: LocalizedError {
    case unsupported

    var errorDescription: String? {
        "Máy chủ chưa hỗ trợ xem trạng thái lệnh theo nhóm."
    }
}

private struct SalesReplyStatus: Decodable {
    let enabled: Bool
    let revision: String
}

@MainActor
final class BotStore: ObservableObject {
    @Published var baseURL = UserDefaults.standard.string(forKey: Credentials.baseKey) ?? ""
    @Published var key = ""
    @Published var config = BotConfig()
    @Published private(set) var console: ConsoleStatus?
    @Published var groupInput = ""
    @Published var history: [HistoryEntry] = []
    @Published var busy = false
    @Published var message = ""
    @Published var error = ""
    @Published private(set) var connected = false
    @Published private(set) var commandBookSnapshot: CommandBook?
    @Published private(set) var commandSessionID = UUID()
    private var commandRequestID = UUID()
    @Published var result = ""
    @Published private var salesReply: SalesReplyStatus?
    @Published private(set) var salesBusy = false
    @Published private(set) var salesNotice = ""
    var salesEnabled: Bool? { salesReply?.enabled }
    private var salesRequest = UUID()
    private static let salesPath = "/api/sales-auto-reply"

    private func salesFailure(_ error: Error) -> String {
        if let apiError = error as? APIError, case .rejected(404, _) = apiError {
            return "Máy chủ chưa có chức năng bật/tắt AI trong app."
        }
        return "Chưa xác nhận được trạng thái trên VPS. Bấm Làm mới rồi thử lại."
    }

    func refreshSalesReply() async {
        guard let api, connected, !salesBusy else { return }
        let request = UUID()
        salesRequest = request
        do {
            let status: SalesReplyStatus = try await api.send(Self.salesPath)
            guard salesRequest == request, !Task.isCancelled else { return }
            salesReply = status
            salesNotice = ""
        } catch {
            guard salesRequest == request, !Task.isCancelled else { return }
            salesReply = nil
            salesNotice = salesFailure(error)
        }
    }

    func setSalesReply(_ enabled: Bool) async {
        guard let api, connected, let current = salesReply,
              current.enabled != enabled, !salesBusy else { return }
        struct Change: Encodable { let enabled: Bool; let revision: String }
        let request = UUID()
        salesRequest = request
        salesBusy = true
        salesNotice = ""
        defer { if salesRequest == request { salesBusy = false } }
        do {
            let data = try JSONEncoder().encode(Change(enabled: enabled, revision: current.revision))
            let updated: SalesReplyStatus = try await api.send(Self.salesPath, method: "PUT", body: data)
            guard salesRequest == request else { return }
            salesReply = updated
        } catch {
            guard salesRequest == request else { return }
            salesReply = nil
            salesNotice = salesFailure(error)
        }
    }

    private var api: API?
    private var snapshot: BotConfig?
    private var restoring = false
    private var lastRestoreAttempt: Date?
    private var fetchingConsole = false
    private var lastConsoleRefresh: Date?
    private var loadedHistory = false
    var hasChanges: Bool { connected && candidate() != snapshot }

    func musicTracks() async throws -> [String] {
        guard let api, connected else { throw APIError.authorization }
        struct Response: Decodable { let tracks: [String] }
        let response: Response = try await api.send("/api/music-library")
        return response.tracks
    }

    func addMusicTrack(title: String, file: URL) async throws {
        guard let api, connected else { throw APIError.authorization }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: allowed) else { throw APIError.invalidResponse }
        let access = file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        guard ["mp3", "m4a"].contains(file.pathExtension.lowercased()) else { throw APIError.invalidResponse }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: 16_000_001), data.count <= 16_000_000 else {
            throw URLError(.dataLengthExceedsMaximum)
        }
        struct Receipt: Decodable { let title: String }
        let _: Receipt = try await api.send("/api/music-library", method: "POST", body: data,
            contentType: file.pathExtension.lowercased() == "mp3" ? "audio/mpeg" : "audio/mp4", musicTitle: encoded)
    }

    func remixTracks() async throws -> [String] {
        guard let api, connected else { throw APIError.authorization }
        struct Response: Decodable { let tracks: [String] }
        do {
            let response: Response = try await api.send("/api/music-library/remix")
            return response.tracks
        } catch APIError.rejected(404, _) {
            throw APIError.rejected(404, "Máy chủ chưa có đường dẫn kho MP3 remix; cần cập nhật gateway.")
        }
    }

    func addRemixTrack(filename: String, file: URL) async throws {
        guard let api, connected else { throw APIError.authorization }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard filename.lowercased().hasSuffix(".mp3"), filename.utf16.count <= 100,
              filename == (filename as NSString).lastPathComponent,
              let encoded = filename.addingPercentEncoding(withAllowedCharacters: allowed) else {
            throw APIError.invalidResponse
        }
        let info = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize,
              size >= 16 else { throw APIError.remixFileSize }
        struct Receipt: Decodable { let title: String }
        do {
            let data = try await api.uploadRemix(file: file, size: size, title: encoded)
            _ = try JSONDecoder().decode(Receipt.self, from: data)
        } catch APIError.rejected(413, let reason) {
            throw APIError.rejected(413, reason ?? "Tệp vượt giới hạn tải MP3 do máy chủ quy định.")
        } catch APIError.rejected(404, _) {
            throw APIError.rejected(404, "Máy chủ chưa có đường dẫn tải MP3; cần cập nhật gateway.")
        }
    }

    func uploadCustomCommandVideo(_ data: Data) async throws -> String {
        guard let api, connected else { throw APIError.authorization }
        guard (12...CustomCommandVideoLimits.maxBytes).contains(data.count) else { throw APIError.invalidResponse }
        struct Receipt: Decodable { let id: String }
        let value: Receipt
        do {
            value = try JSONDecoder().decode(Receipt.self, from: await api.uploadCommandVideo(data))
        } catch APIError.rejected(404, _) {
            throw APIError.rejected(404, "Cổng HTTPS của máy chủ chưa hỗ trợ tải video cho lệnh riêng.")
        }
        guard let uuid = UUID(uuidString: value.id), uuid.uuidString.lowercased() == value.id else {
            throw APIError.invalidResponse
        }
        return value.id
    }

    func supportsCommandMediaDescriptions() async throws -> Bool {
        guard let api, connected else { throw APIError.authorization }
        struct Capabilities: Decodable { let editableMediaDescriptions: Bool? }
        let reply: Capabilities = try await api.send("/api/commands")
        return reply.editableMediaDescriptions == true
    }

    func uploadCommandMedia(_ key: String, data: Data, description: String) async throws -> CommandMediaReceipt {
        guard let api, connected else { throw APIError.authorization }
        guard ["anhgirl", "anhsexygirl", "vdgirl"].contains(key) else { throw APIError.invalidResponse }
        let contentType = key == "vdgirl" ? "video/mp4" : "image/jpeg"
        let trimmed = description.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf16.count <= 240 else { throw URLError(.dataLengthExceedsMaximum) }
        let ascii = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: ascii) else { throw APIError.invalidResponse }
        return try await api.send("/api/command-media/" + key, method: "POST", body: data,
            contentType: contentType, mediaDescription: trimmed.isEmpty ? nil : encoded)
    }

    func wasCommandMediaRejected(_ error: Error) -> Bool {
        guard let error = error as? APIError else { return false }
        switch error {
        case .address, .authorization: return true
        case let .rejected(status, _): return (400..<500).contains(status)
        default: return false
        }
    }

    private func commandMediaPath(_ key: String, id: String? = nil) throws -> String {
        guard ["anhgirl", "anhsexygirl", "vdgirl"].contains(key) else { throw APIError.invalidResponse }
        let base = "/api/command-media/" + key
        guard let id else { return base }
        guard id.range(of: "^[a-f0-9-]{36}-[0-9]{2,4}x[0-9]{2,4}\\.(jpg|mp4)$", options: .regularExpression) != nil,
              id.hasSuffix(key == "vdgirl" ? ".mp4" : ".jpg") else { throw APIError.invalidResponse }
        return base + "/" + id
    }

    func loadCommandMediaGallery(_ key: String) async throws -> CommandMediaGallery {
        guard let api, connected else { throw APIError.authorization }
        let gallery: CommandMediaGallery = try await api.send(commandMediaPath(key))
        let valid = gallery.items.filter { (try? commandMediaPath(key, id: $0.id)) != nil }
        return CommandMediaGallery(items: Array(valid.prefix(30)), count: gallery.count, canDelete: gallery.canDelete)
    }

    func commandMediaThumbnail(_ key: String, id: String) async -> Data? {
        guard let api, connected, key != "vdgirl", let path = try? commandMediaPath(key, id: id) else { return nil }
        for attempt in 0..<3 {
            guard !Task.isCancelled else { return nil }
            do {
                return try await api.request(path + "/thumbnail", accept: "image/jpeg")
            } catch APIError.rejected(429, _) where attempt < 2 {
                do { try await Task.sleep(for: .milliseconds(200 * (attempt + 1) + Int.random(in: 0...160))) }
                catch { return nil }
            } catch { return nil }
        }
        return nil
    }

    func updateCommandMediaDescription(_ key: String, id: String, description: String) async throws -> String {
        guard let api, connected else { throw APIError.authorization }
        struct Edit: Encodable { let description: String }
        struct Receipt: Decodable { let id: String; let description: String }
        let trimmed = description.precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.utf16.count <= 240 else { throw URLError(.dataLengthExceedsMaximum) }
        let reply: Receipt = try await api.send(commandMediaPath(key, id: id), method: "PATCH",
            body: JSONEncoder().encode(Edit(description: trimmed)))
        guard reply.id == id else { throw APIError.invalidResponse }
        return reply.description
    }

    func deleteCommandMedia(_ key: String, id: String) async throws {
        guard let api, connected else { throw APIError.authorization }
        struct Removed: Decodable { let id: String; let deleted: Bool }
        let result: Removed = try await api.send(commandMediaPath(key, id: id), method: "DELETE", body: Data())
        guard result.id == id && result.deleted else { throw APIError.invalidResponse }
    }

    func candidate() -> BotConfig {
        var updated = config
        updated.groupIDs = groupInput.split { $0 == "," || $0.isWhitespace }.map(String.init)
        return updated
    }

    private func perform(_ action: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = ""
        error = ""
        defer { busy = false }
        do { try await action() } catch { self.error = error.localizedDescription }
    }
    func restore() async {
        guard !connected, !busy, !restoring,
              let origin = UserDefaults.standard.string(forKey: Credentials.baseKey),
              baseURL == origin, key.isEmpty,
              !Credentials.read(origin).isEmpty else { return }
        if let lastRestoreAttempt, Date().timeIntervalSince(lastRestoreAttempt) < 8 { return }
        lastRestoreAttempt = Date()
        restoring = true
        defer { restoring = false }
        // No global spinner or alert for a saved connection; an explicit connect
        // in the server sheet still shows its outcome and any errors.
        do { try await openConnection(restoringSaved: true) } catch { }
    }

    func connect() async {
        await perform { try await openConnection(restoringSaved: false) }
    }

    private func openConnection(restoringSaved: Bool) async throws {
        let origin = try API.canonical(baseURL)
        let input = key
        let clean = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = clean.isEmpty ? Credentials.read(origin) : clean
        guard !token.isEmpty, !token.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw APIError.authorization
        }
        let next = API(origin: origin, token: token)
        let consoleValue: ConsoleStatus?
        let value: BotConfig
        do {
            consoleValue = try await next.send("/api/console/status")
            value = BotConfig()
        } catch APIError.rejected(404, _) {
            consoleValue = nil
            value = try await next.send("/api/config")
        }
        try Task.checkCancellation()
        if restoringSaved {
            // An explicit connect/disconnect or edited settings win over a restored request.
            guard !busy, !connected, baseURL == origin, key == input,
                  UserDefaults.standard.string(forKey: Credentials.baseKey) == origin else { return }
        } else {
            try Credentials.save(token, for: origin)
            if let previous = UserDefaults.standard.string(forKey: Credentials.baseKey), previous != origin {
                Credentials.forget(previous)
            }
            UserDefaults.standard.set(origin, forKey: Credentials.baseKey)
            baseURL = origin
            key = ""
        }
        console = consoleValue
        lastConsoleRefresh = consoleValue == nil ? nil : Date()
        config = value
        snapshot = value
        groupInput = value.groupIDs.joined(separator: "\n")
        history = []
        loadedHistory = false
        result = ""
        api = next
        resetCommandSession()
        connected = true
        if !restoringSaved { message = "Đã kết nối." }
    }
    func disconnect() {
        guard !busy else { return }
        if let saved = UserDefaults.standard.string(forKey: Credentials.baseKey) { Credentials.forget(saved) }
        UserDefaults.standard.removeObject(forKey: Credentials.baseKey)
        api = nil
        resetCommandSession()
        console = nil
        snapshot = nil
        lastConsoleRefresh = nil
        loadedHistory = false
        config = BotConfig()
        history = []
        groupInput = ""
        baseURL = ""
        key = ""
        result = ""
        error = ""
        message = ""
        connected = false
    }
    func save() async {
        guard let api else { return }
        await perform {
            let data = try JSONEncoder().encode(candidate())
            let value: BotConfig = try await api.send("/api/config", method: "PUT", body: data)
            config = value
            groupInput = value.groupIDs.joined(separator: "\n")
            snapshot = value
            message = "Đã lưu cấu hình."
        }
    }
    func refreshConsole(quiet: Bool = false) async {
        guard console != nil, let api, !fetchingConsole else { return }
        if quiet, let lastConsoleRefresh, Date().timeIntervalSince(lastConsoleRefresh) < 30 { return }
        fetchingConsole = true
        defer { fetchingConsole = false }
        if quiet {
            guard !busy, let value: ConsoleStatus = try? await api.send("/api/console/status"),
                  !Task.isCancelled, !busy, self.api?.origin == api.origin,
                  self.api?.token == api.token else { return }
            console = value
            lastConsoleRefresh = Date()
        } else {
            await perform {
                console = try await api.send("/api/console/status")
                lastConsoleRefresh = Date()
            }
        }
    }
    func consoleAction(_ action: String) async {
        guard console != nil, let api else { return }
        await perform {
            let data = try JSONEncoder().encode(ConsoleAction(action: action))
            console = try await api.send("/api/control", method: "POST", body: data)
        }
    }
    func saveConsoleProfile(name: String, palette: String, style: String? = nil) async {
        guard let console, let api else { return }
        await perform {
            let profile = ConsoleProfile(name: name, style: style ?? console.style, palette: palette)
            let data = try JSONEncoder().encode(profile)
            self.console = try await api.send("/api/profile", method: "POST", body: data)
        }
    }
    private func resetCommandSession() {
        salesRequest = UUID()
        salesReply = nil
        salesNotice = ""
        salesBusy = false
        commandBookSnapshot = nil
        commandSessionID = UUID()
        commandRequestID = UUID()
    }
    private func publishCommandBook(_ value: CommandBook) {
        if commandBookSnapshot != value { commandBookSnapshot = value }
    }
    func loadCommandStates() async throws -> CommandStateSnapshot {
        guard connected, let api else { throw APIError.authorization }
        let session = commandSessionID
        do {
            let result: CommandStateSnapshot = try await api.send("/api/command-states")
            guard !Task.isCancelled, connected, commandSessionID == session else {
                throw CancellationError()
            }
            return result
        } catch APIError.rejected(404, _) {
            throw CommandStateLoadingError.unsupported
        }
    }
    func refreshCommandBook() async {
        guard connected, !busy, let api else { return }
        let session = commandSessionID, request = UUID()
        commandRequestID = request
        guard let value: CommandBook = try? await api.send("/api/commands"),
              !Task.isCancelled, !busy, connected, commandSessionID == session,
              commandRequestID == request else { return }
        publishCommandBook(value)
    }
    func loadCommands() async -> CommandBook? {
        guard connected, !busy, let api else { return nil }
        let session = commandSessionID
        commandRequestID = UUID()
        var value: CommandBook?
        await perform { value = try await api.send("/api/commands") }
        guard !Task.isCancelled, commandSessionID == session, let value else { return nil }
        publishCommandBook(value)
        return value
    }
    func saveCommands(_ draft: CommandBook, relativeTo previous: CommandBook?) async -> CommandBook? {
        guard connected, !busy, let api else { return nil }
        let session = commandSessionID
        commandRequestID = UUID()
        struct CommandWrite: Encodable {
            let rev: String
            let commands: [CommandEntry]
            let builtins: [String: BuiltinOptions]?
            let legacyDisabled: [String]?
            let menuDescriptions: [String: String]?
        }
        let payload = CommandWrite(rev: draft.rev, commands: draft.commands,
                                   builtins: draft.builtins == previous?.builtins ? nil : draft.builtins,
                                   legacyDisabled: draft.legacyDisabled == previous?.legacyDisabled ? nil : draft.legacyDisabled,
                                   menuDescriptions: draft.menuDescriptions == previous?.menuDescriptions ? nil : draft.menuDescriptions)
        var value: CommandBook?
        await perform {
            value = try await api.send("/api/commands", method: "POST", body: JSONEncoder().encode(payload))
        }
        guard commandSessionID == session, let value else { return nil }
        if let requested = payload.menuDescriptions, value.menuDescriptions != requested {
            error = "Máy chủ chưa xác nhận mô tả menu. Bản nháp vẫn còn để thử lại."
            return nil
        }
        if let requested = payload.builtins {
            for (command, options) in requested {
                let before = previous?.builtins?[command]?.texts ?? [:]
                let after = options.texts ?? [:]
                if before != after && (value.builtins?[command]?.texts ?? [:]) != after {
                    error = "Máy chủ chưa xác nhận chữ của lệnh. Bản nháp vẫn còn để thử lại."
                    return nil
                }
            }
        }
        // Older backends may return a smaller document on POST than GET.
        let snapshot = value.includingMissingReadMetadata(from: commandBookSnapshot ?? previous)
        publishCommandBook(snapshot)
        return snapshot
    }
    fileprivate func readReplies() async -> ReplyPreferences? {
        guard let api else { return nil }
        var value: ReplyPreferences?
        await perform { value = try await api.send("/api/replies") }
        return value
    }
    fileprivate func saveReplies(_ draft: ReplyPreferences) async -> ReplyPreferences? {
        guard let api else { return nil }
        var value: ReplyPreferences?
        await perform {
            value = try await api.send("/api/replies", method: "POST", body: JSONEncoder().encode(draft))
            message = "Đã lưu câu trả lời mẫu."
        }
        return value
    }
    fileprivate func previewReply(_ sample: String) async -> String? {
        guard let api else { return nil }
        var detail: String?
        await perform {
            let value: TrialResult = try await api.send("/api/replies/preview", method: "POST",
                body: JSONEncoder().encode(Trial(text: sample)))
            detail = value.detail
        }
        return detail
    }
    func loadHistory(quiet: Bool = false) async {
        if quiet && loadedHistory { return }
        if console != nil {
            await refreshConsole(quiet: quiet)
            guard !Task.isCancelled, connected else { return }
            if let events = console?.events {
                loadedHistory = true
                history = events.enumerated().map { offset, event in
                    HistoryEntry(id: "\(event.at)-\(offset)", time: event.at, kind: event.kind, detail: event.message)
                }
            }
            return
        }
        guard let api else { return }
        if quiet {
            guard let value: History = try? await api.send("/api/history"), !Task.isCancelled,
                  self.api?.origin == api.origin, self.api?.token == api.token else { return }
            history = value.entries
            loadedHistory = true
        } else {
            await perform {
                let value: History = try await api.send("/api/history")
                history = value.entries
                loadedHistory = true
            }
        }
    }
    func test(_ input: String) async {
        if console != nil { result = await previewReply(input) ?? ""; return }
        guard let api else { return }
        await perform {
            result = ""
            let data = try JSONEncoder().encode(Trial(text: input.trimmingCharacters(in: .whitespacesAndNewlines)))
            let response: TrialResult = try await api.send("/api/test", method: "POST", body: data)
            result = response.detail
        }
    }
    func upload(_ selection: PhotosPickerItem) async {
        guard let api else { return }
        await perform {
            guard let data = try await selection.loadTransferable(type: Data.self),
                  let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { throw APIError.photo }
            let scale = min(1, 1024 / max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let resized = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            guard let packed = resized.jpegData(compressionQuality: 0.84) else { throw APIError.photo }
            let response: PhotoResult = try await api.send("/api/payment-image", method: "POST", body: packed, contentType: "image/jpeg")
            config.paymentImageURL = response.url
            message = "Đã tải ảnh lên. Bấm Lưu thay đổi để dùng ảnh này."
        }
    }
}

@main
struct BotAdminApp: App {
    @StateObject private var store = BotStore()
    @AppStorage("bot.appearance") private var appearance = "system"
    @AppStorage("bot.language") private var language = "system"
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            AdminView()
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: language == "system" ? (Locale.preferredLanguages.first?.hasPrefix("vi") == true ? "vi" : "en") : language))
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
                .tint(.teal)
                .task { await store.restore() }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    Task { await store.restore() }
                }
        }
    }
}

struct AdminView: View {
    @EnvironmentObject private var bot: BotStore
    @SceneStorage("bot.admin.selected-tab") private var selectedTab = "overview"
    @Environment(\.scenePhase) private var scenePhase

    private struct CommandSyncScope: Equatable {
        let active: Bool
        let authenticated: Bool
        let showingCommands: Bool
        let session: UUID
    }
    private var commandSyncScope: CommandSyncScope {
        CommandSyncScope(active: scenePhase == .active, authenticated: bot.connected,
                         showingCommands: selectedTab == "commands", session: bot.commandSessionID)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { Overview() }
                .tabItem { Label("Tổng quan", systemImage: "square.grid.2x2") }.tag("overview")
            NavigationStack {
                if let status = bot.console {
                    ConsoleSettings(status: status)
                        .scrollContentBackground(.hidden).background { BotBackdrop() }
                        .navigationTitle("Vận hành")
                } else if bot.connected {
                    Settings()
                } else {
                    ContentUnavailableView("Chưa kết nối", systemImage: "slider.horizontal.3",
                        description: Text("Kết nối máy chủ trong Tổng quan để quản lý vận hành."))
                        .background { BotBackdrop() }.navigationTitle("Vận hành")
                }
            }.tabItem { Label("Vận hành", systemImage: "slider.horizontal.3") }.tag("operations")
            NavigationStack { CommandStudio().id(bot.commandSessionID) }
                .tabItem { Label("Lệnh", systemImage: "terminal") }.tag("commands")
            NavigationStack { AppPreferences() }
                .tabItem { Label("Cài đặt", systemImage: "gearshape") }.tag("preferences")
            NavigationStack { HistoryView() }
                .tabItem { Label("Lịch sử", systemImage: "clock") }.tag("history")
        }
        .task(id: commandSyncScope) {
            let scope = commandSyncScope
            guard scope.active, scope.authenticated else { return }
            await bot.refreshCommandBook()
            guard scope.showingCommands else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(25)) } catch { return }
                guard !Task.isCancelled, commandSyncScope == scope else { return }
                await bot.refreshCommandBook()
            }
        }
        .alert("Chưa thực hiện được", isPresented: Binding(
            get: { !bot.error.isEmpty }, set: { if !$0 { bot.error = "" } }
        )) { Button("Đóng", role: .cancel) {} } message: { Text(bot.error) }
        .overlay(alignment: .bottom) {
            if bot.busy { ProgressView().padding(12).background(.regularMaterial, in: Capsule()).padding(.bottom, 60).allowsHitTesting(false) }
        }
    }
}

private let botAqua = Color(red: 0.12, green: 0.72, blue: 0.74)

private struct BotBackdrop: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            (scheme == .dark ? Color(red: 0.023, green: 0.052, blue: 0.105) :
                Color(red: 0.93, green: 0.98, blue: 0.99))
            RadialGradient(colors: [botAqua.opacity(scheme == .dark ? 0.32 : 0.24), .clear],
                           center: .topTrailing, startRadius: 20, endRadius: 390)
            RadialGradient(colors: [Color.blue.opacity(scheme == .dark ? 0.23 : 0.15), .clear],
                           center: .bottomLeading, startRadius: 20, endRadius: 330)
        }.ignoresSafeArea().accessibilityHidden(true)
    }
}

private struct GlassAction: ViewModifier {
    let prominent: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if prominent { content.buttonStyle(.glassProminent) }
            else { content.buttonStyle(.glass) }
        } else {
            if prominent { content.buttonStyle(.borderedProminent) }
            else { content.buttonStyle(.bordered) }
        }
    }
}

private struct BotCard: ViewModifier {
    var neutral = false

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 27, style: .continuous)
        if neutral {
            content.padding(19)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
                .overlay { shape.strokeBorder(Color(uiColor: .separator).opacity(0.55), lineWidth: 1).allowsHitTesting(false) }
        } else {
            content.padding(19)
                .background(.thinMaterial, in: shape)
                .overlay { shape.strokeBorder(botAqua.opacity(0.22), lineWidth: 1).allowsHitTesting(false) }
        }
    }
}

struct Overview: View {
    @EnvironmentObject private var bot: BotStore
    @Environment(\.colorScheme) private var scheme
    private var ink: Color {
        scheme == .dark ? Color(red: 0.63, green: 0.76, blue: 0.89)
                        : Color(red: 0.15, green: 0.29, blue: 0.44)
    }
    @Environment(\.scenePhase) private var scenePhase
    @State private var showServer = false
    @State private var showDemo = false

    private var status: String {
        if bot.busy && !bot.connected { return "Đang kiểm tra kết nối" }
        if let console = bot.console {
            switch console.reading.kind {
            case "online": return "Bot đang chạy"
            case "starting": return "Bot đang khởi động"
            case "stopping": return "Bot đang dừng"
            case "degraded": return "Không đọc được trạng thái bot"
            case "paused": return "Bot đã tạm dừng"
            default: return "Đã kết nối · Bot chưa chạy"
            }
        }
        if bot.connected { return bot.config.enabled ? (bot.config.dryRun ? "Đang chạy thử" : "Đã bật gửi thật") : "Đã kết nối · Bot đang tắt" }
        return "Chưa kết nối máy chủ"
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                statusCard
                if bot.connected { salesReplyCard }
                VStack(spacing: 0) {
                    NavigationLink { StickerStudio() } label: {
                        toolRow("Tạo sticker", "Tạo và lưu PNG 512 × 512", "face.smiling", "chevron.right")
                    }.buttonStyle(.plain)
                    Divider().padding(.leading, 55)
                    Button { showDemo = true } label: {
                        toolRow("Chạy thử", "Mô phỏng tin nhắn, không gửi thật", "play.circle", "chevron.right")
                    }.buttonStyle(.plain)
                }.modifier(BotCard(neutral: true))
            }
            .frame(maxWidth: 570).padding(.horizontal, 20).padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .background { Color(uiColor: .systemGroupedBackground).ignoresSafeArea() }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showServer) { NavigationStack { BotServerSheet() } }
        .sheet(isPresented: $showDemo) { NavigationStack { BotDemoSheet() } }
        .task(id: scenePhase == .active && bot.connected ? bot.commandSessionID : nil) {
            if scenePhase == .active && bot.connected { await bot.refreshSalesReply() }
        }
    }

    private var salesReplyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("AI tự trả lời Zalo", systemImage: "bubble.left.and.bubble.right.fill")
                .font(.headline)
            Text("Chỉ chat riêng bán hàng. Khi bật, VPS vẫn trực 24/24 dù bạn đóng app.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let enabled = bot.salesEnabled {
                Toggle(isOn: Binding(
                    get: { bot.salesEnabled ?? enabled },
                    set: { value in Task { await bot.setSalesReply(value) } }
                )) {
                    Text(bot.salesBusy ? "Đang lưu trên VPS…" : enabled ? "Đang bật trên VPS" : "Đang tắt trên VPS")
                }
                .accessibilityLabel("AI tự trả lời Zalo")
                .disabled(bot.salesBusy)
            } else {
                Text(bot.salesNotice.isEmpty ? "Chưa đọc được trạng thái VPS." : bot.salesNotice)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button("Làm mới trạng thái") { Task { await bot.refreshSalesReply() } }
                .font(.footnote)
                .disabled(bot.salesBusy)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(BotCard(neutral: true))
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top) {
                Image(systemName: "bubble.left.and.text.bubble.right").font(.title2.weight(.semibold))
                    .frame(width: 50, height: 50)
                    .foregroundStyle(ink)
                    .background(ink.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                Spacer(minLength: 12)
                Label(LocalizedStringKey(bot.connected ? "Đã kết nối" : "Offline"), systemImage: bot.connected ? "checkmark.circle.fill" : "bolt.horizontal.circle")
                    .font(.caption.weight(.semibold)).padding(.vertical, 7).padding(.horizontal, 10)
                    .foregroundStyle(.primary)
                    .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
            }
            Text(LocalizedStringKey(status)).font(.system(.title2, design: .default, weight: .bold))
            Button { showServer = true } label: {
                Label(LocalizedStringKey(bot.connected ? "Quản lý kết nối" : "Kết nối máy chủ"), systemImage: "server.rack")
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 5)
            }.modifier(GlassAction(prominent: false)).tint(ink)
        }.modifier(BotCard(neutral: true))
    }

    private func toolRow(_ title: String, _ subtitle: String, _ icon: String, _ accessory: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3)
                .foregroundStyle(ink).frame(width: 37, height: 37)
                .background(ink.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(title)).font(.subheadline.weight(.semibold))
                Text(LocalizedStringKey(subtitle)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Image(systemName: accessory).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
        }.padding(.vertical, 9).contentShape(Rectangle())
    }
}

private struct BotServerSheet: View {
    @EnvironmentObject private var bot: BotStore
    @Environment(\.dismiss) private var dismiss
    @State private var forget = false
    var body: some View {
        Form {
            Section {
                Label("Máy chủ và iPhone là hai phần riêng", systemImage: "server.rack").font(.headline)
                Text("Sau khi triển khai bot, nhập URL HTTPS của máy chủ và ADMIN_API_KEY bạn đã đặt. Không dùng mật khẩu hay cookie Zalo.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section("Thông tin kết nối") {
                TextField("Địa chỉ HTTPS", text: $bot.baseURL).keyboardType(.URL).textContentType(.URL)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().disabled(bot.connected)
                if bot.connected {
                    Label("Khóa đã lưu an toàn trên iPhone", systemImage: "lock.shield.fill").font(.footnote)
                    Button("Quên kết nối", role: .destructive) { forget = true }.disabled(bot.busy)
                } else {
                    SecureField("Khóa quản trị", text: $bot.key).textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Kết nối") { Task { await bot.connect() } }
                        .disabled(bot.busy || bot.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if !bot.message.isEmpty { Text(bot.message).font(.footnote).foregroundStyle(.secondary) }
                if !bot.error.isEmpty { Text(bot.error).font(.footnote).foregroundStyle(.red) }
            }
        }
        .scrollContentBackground(.hidden).background { BotBackdrop() }
        .navigationTitle("Kết nối").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
        .confirmationDialog("Quên kết nối trên iPhone này?", isPresented: $forget, titleVisibility: .visible) {
            Button("Quên kết nối", role: .destructive) { bot.disconnect() }
            Button("Hủy", role: .cancel) {}
        } message: { Text("Chỉ xóa khóa trên iPhone. Bot và lịch sử trên máy chủ vẫn giữ nguyên.") }
    }
}

private struct BotDemoSheet: View {
    @EnvironmentObject private var bot: BotStore
    @Environment(\.dismiss) private var dismiss
    @State private var sample = "xin qr"
    @State private var localResult = ""
    var body: some View {
        Form {
            Section {
                Label(LocalizedStringKey(bot.connected ? "Mô phỏng trên máy chủ" : "Bản thử offline"), systemImage: "bolt.shield")
                Text(LocalizedStringKey(bot.connected ? "Dùng cấu hình đã lưu. Không gửi tin đến Zalo." : "Dữ liệu mẫu, không cần tài khoản và không gửi tin. Kết quả không phải lịch sử của bot."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Tin nhắn mẫu") {
                TextField("Nhập nội dung", text: $sample)
                Button("Thử phản hồi") {
                    if bot.connected { Task { await bot.test(sample) } }
                    else { localResult = preview(sample) }
                }.disabled(bot.busy || sample.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !(bot.connected ? bot.result : localResult).isEmpty {
                Section("Kết quả mô phỏng") {
                    Text(bot.connected ? bot.result : localResult).textSelection(.enabled)
                }
            }
            if !bot.error.isEmpty { Section { Text(bot.error).foregroundStyle(.red) } }
        }
        .scrollContentBackground(.hidden).background { BotBackdrop() }
        .navigationTitle("Chạy thử").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
    }

    private func preview(_ text: String) -> String {
        let clean = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "vi"))
        if clean.hasPrefix("!ai") { return "Ví dụ: AI chỉ trả lời khi admin gõ lệnh và đã bật AI trên máy chủ. Không gọi AI trong chế độ offline." }
        if clean.trimmingCharacters(in: .whitespacesAndNewlines) == "!sticker" { return "Ví dụ: bot gửi sticker đã cấu hình. Không có sticker nào được gửi trong bản thử." }
        if clean.range(of: #"\b(xin qr|ma qr|chuyen khoan|xin bill)\b"#, options: .regularExpression) != nil {
            return "Bot sẽ trả lời hướng dẫn thanh toán và đính kèm QR nếu đã cấu hình."
        }
        if clean.range(of: #"\b(mua file|ib)\b"#, options: .regularExpression) != nil {
            return "Bot sẽ phản hồi yêu cầu hỗ trợ và có thể gắn thẻ admin."
        }
        return "Không có quy tắc mẫu khớp tin nhắn này."
    }
}

struct ConsoleSettings: View {
    @EnvironmentObject private var bot: BotStore
    let status: ConsoleStatus
    @State private var name = ""
    @State private var palette = "ocean"
    @State private var confirmStart = false

    private var processLabel: String {
        switch status.reading.kind {
        case "online": return "Đang chạy"
        case "starting": return "Đang khởi động"
        case "stopping": return "Đang dừng"
        case "paused": return "Đã tạm dừng"
        case "degraded": return "Không đọc được trạng thái"
        default: return "Chưa chạy"
        }
    }
    private var mayStart: Bool {
        status.canStart && ["offline", "paused"].contains(status.reading.kind)
    }
    @State private var initializedProfile = false
    var body: some View {
        Form {
            Section("Vận hành") {
                LabeledContent { Text(LocalizedStringKey(processLabel)) } label: { Text("Trạng thái") }
                if let count = status.reading.commandCount { LabeledContent("Lệnh đã tải", value: String(count)) }
                Button { confirmStart = true } label: {
                    Label("Khởi động bot", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 4)
                }.modifier(GlassAction(prominent: true)).disabled(!mayStart)
                Button { Task { await bot.consoleAction("pause") } } label: {
                    Label("Tạm dừng", systemImage: "pause.fill").frame(maxWidth: .infinity).padding(.vertical, 4)
                }.modifier(GlassAction(prominent: false)).tint(.orange)
                    .disabled(!["online", "starting", "degraded"].contains(status.reading.kind))
            }
            Section {
                Toggle("Ưu tiên lượt trả lời đầu cho khách", isOn: Binding(
                    get: { bot.console?.customerFast ?? false },
                    set: { enabled in Task { await bot.consoleAction(enabled ? "customer-on" : "customer-off") } }
                ))
                if let sending = status.sendStatus {
                    LabeledContent("Đang chờ", value: String(sending.pending))
                    LabeledContent("Đã từ chối vì quá giới hạn", value: String(sending.rejected))
                } else {
                    Text("Chưa có số liệu nhịp gửi.").foregroundStyle(.secondary)
                }
            } header: { Text("Nhịp gửi") } footer: {
                Text("Ưu tiên một câu trả lời khi khách vừa nhắn riêng. Không vượt giới hạn toàn bot hoặc gửi dồn.")
            }
            Section {
                Toggle("AI trực thay bạn", isOn: Binding(
                    get: { bot.console?.guardEnabled ?? false },
                    set: { enabled in Task { await bot.consoleAction(enabled ? "guard-on" : "guard-off") } }
                )).disabled(!status.aiReady)
                if !status.aiReady { Text("Chưa cấu hình Workers AI.").foregroundStyle(.secondary) }
            } header: { Text("AI trực") } footer: {
                Text("AI chỉ nhận số liệu vận hành, có thể giảm nhịp hoặc yêu cầu dừng. Không đọc nội dung chat.")
            }
            Section("Nhận diện") {
                HStack(spacing: 12) {
                    let initials = name.split(whereSeparator: { $0.isWhitespace }).prefix(2)
                        .compactMap { $0.first }.map { String($0) }.joined().uppercased()
                    let tint: Color = palette == "mint" ? .mint : palette == "plum" ? .purple : palette == "sunset" ? .orange : .teal
                    Text(initials.isEmpty ? "B" : initials).font(.title2.bold())
                        .foregroundStyle(.white).frame(width: 54, height: 54)
                        .background(tint.gradient, in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityHidden(true)
                    TextField("Tên hiển thị", text: $name)
                }
                Picker("Màu avatar", selection: $palette) {
                    Text("Biển xanh").tag("ocean")
                    Text("Bạc hà").tag("mint")
                    Text("Tím mận").tag("plum")
                    Text("Hoàng hôn").tag("sunset")
                }
                Button("Lưu hồ sơ") { Task { await bot.saveConsoleProfile(name: name, palette: palette) } }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 40)
            }
        }
        .disabled(bot.busy)
        .onAppear {
            guard !initializedProfile else { return }
            initializedProfile = true
            name = status.name
            palette = status.palette
        }
        .refreshable { await bot.refreshConsole() }
        .task { await bot.refreshConsole(quiet: true) }
        .confirmationDialog("Khởi động bot thật?", isPresented: $confirmStart, titleVisibility: .visible) {
            Button("Khởi động") { Task { await bot.consoleAction("start") } }
            Button("Hủy", role: .cancel) {}
        } message: { Text("Máy chủ sẽ chạy bot với tài khoản và cấu hình hiện có.") }
    }
}

struct Settings: View {
    @EnvironmentObject private var bot: BotStore
    @State private var photo: PhotosPickerItem?
    @State private var confirmLive = false
    var body: some View {
        Group {
            if let status = bot.console {
                ConsoleSettings(status: status)
            } else if !bot.connected {
                ContentUnavailableView("Chưa kết nối", systemImage: "slider.horizontal.3", description: Text("Vào Tổng quan → Kết nối máy chủ để dùng dữ liệu thật. Bạn vẫn có thể thử offline."))
            } else {
                Form {
                    Section {
                        Toggle("Bật bot", isOn: $bot.config.enabled)
                        Toggle("Chế độ thử", isOn: $bot.config.dryRun)
                    } header: { Text("Vận hành") } footer: { Text("Chế độ thử chỉ ghi kết quả vào lịch sử, không gửi tin đến Zalo.") }
                    Section {
                        TextField("ID nhóm, mỗi ID một dòng", text: $bot.groupInput, axis: .vertical)
                            .lineLimit(2...6).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("ID admin", text: $bot.config.adminID).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Toggle("Cảnh báo khi gửi liên kết", isOn: $bot.config.warnLinks)
                        Toggle("Cảnh báo khi gửi tệp", isOn: $bot.config.warnFiles)
                    } header: { Text("Nhóm được phép") } footer: { Text("Bot chỉ hoạt động ở các nhóm đã chọn. Tùy chọn cảnh báo không tự xóa tin hoặc đuổi thành viên.") }
                    Section {
                        TextField("Trả lời khi khách hỏi mua", text: $bot.config.replyText, axis: .vertical).lineLimit(2...6)
                        TextField("Nội dung gửi kèm mã QR", text: $bot.config.paymentText, axis: .vertical).lineLimit(2...6)
                        TextField("URL ảnh QR (HTTPS)", text: $bot.config.paymentImageURL).keyboardType(.URL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        PhotosPicker(selection: $photo, matching: .images) { Label("Chọn ảnh QR chuyển khoản", systemImage: "qrcode") }
                        TextField("ID sticker Zalo", text: $bot.config.stickerID).textInputAutocapitalization(.never).autocorrectionDisabled()
                    } header: {
                        Text("Nội dung phản hồi")
                    } footer: {
                        Text("!sticker gửi sticker Zalo đã cấu hình. Tiện ích tạo PNG trong Tổng quan không đăng ký sticker trên Zalo. !ai <câu hỏi> chỉ dành cho admin nếu đã bật AI trên máy chủ.")
                    }
                    Section {
                        Button("Lưu thay đổi") {
                            if bot.config.enabled && !bot.config.dryRun { confirmLive = true }
                            else { Task { await bot.save() } }
                        }.disabled(!bot.hasChanges || bot.busy)
                        if !bot.message.isEmpty { Text(bot.message).font(.footnote).foregroundStyle(.secondary) }
                    }
                }
                .disabled(bot.busy)
            }
        }
        .scrollContentBackground(.hidden).background { BotBackdrop() }
        .navigationTitle("Cấu hình")
        .confirmationDialog("Lưu cấu hình gửi thật?", isPresented: $confirmLive, titleVisibility: .visible) {
            Button("Lưu và cho phép gửi") { Task { await bot.save() } }
            Button("Hủy", role: .cancel) {}
        } message: { Text("Bot có thể tự phản hồi trong các nhóm đã chọn khi máy chủ đã được kết nối Zalo.") }
        .onChange(of: photo) { _, selection in
            guard let selection else { return }
            Task { await bot.upload(selection); photo = nil }
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject private var bot: BotStore
    @State private var search = ""
    var entries: [HistoryEntry] {
        search.isEmpty ? bot.history : bot.history.filter {
            $0.title.localizedCaseInsensitiveContains(search) || $0.detail.localizedCaseInsensitiveContains(search)
        }
    }
    var body: some View {
        Group {
            if bot.connected {
                List(entries) { entry in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.title).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(entry.timestamp).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(entry.detail).font(.subheadline).textSelection(.enabled)
                    }.padding(.vertical, 3)
                }
                .overlay {
                    if entries.isEmpty && !bot.busy {
                        ContentUnavailableView(LocalizedStringKey(search.isEmpty ? "Chưa có hoạt động" : "Không có kết quả"), systemImage: "clock")
                    }
                }
                .searchable(text: $search, prompt: "Tìm trong lịch sử")
                .refreshable { await bot.loadHistory() }
            } else {
                ContentUnavailableView("Chưa kết nối", systemImage: "clock", description: Text("Vào Tổng quan → Kết nối máy chủ để dùng dữ liệu thật. Bạn vẫn có thể thử offline."))
            }
        }
        .scrollContentBackground(.hidden).background { BotBackdrop() }
        .navigationTitle("Lịch sử")
        .toolbar {
            if bot.connected {
                Button { Task { await bot.loadHistory() } } label: { Label("Làm mới", systemImage: "arrow.clockwise") }.disabled(bot.busy)
            }
        }
        .task(id: bot.connected) { if bot.connected { await bot.loadHistory(quiet: true) } }
    }
}

private struct ReplyVariant: Codable, Equatable {
    var text = ""
    var tone = "any"
}

private struct ReplyRule: Codable, Equatable {
    var title = ""
    var keywords: [String] = []
    var variants = [ReplyVariant()]
}

private struct ReplyPreferences: Codable, Equatable {
    var enabled = false
    var dryRun = true
    var groups: [String] = []
    var rules: [ReplyRule] = []
    var directFallback: [ReplyVariant]? = nil
}

private let replyTones: [(String, String)] = [
    ("natural", "Thân thiện"), ("concise", "Ngắn gọn"), ("formal", "Trang trọng")
]

private struct AppPreferences: View {
    @EnvironmentObject private var bot: BotStore
    @AppStorage("bot.appearance") private var appearance = "system"
    @AppStorage("bot.language") private var language = "system"
    @State private var tone = "natural"
    var body: some View {
        Form {
            Section("Giao diện iPhone") {
                Picker("Ngôn ngữ", selection: $language) {
                    Text("Theo hệ thống").tag("system")
                    Text(verbatim: "Tiếng Việt").tag("vi")
                    Text(verbatim: "English").tag("en")
                }
                Picker("Chế độ", selection: $appearance) {
                    Label("Theo hệ thống", systemImage: "circle.lefthalf.filled").tag("system")
                    Label("Sáng", systemImage: "sun.max").tag("light")
                    Label("Tối", systemImage: "moon.stars").tag("dark")
                }
            }
            if let status = bot.console {
                Section {
                    Picker("Cách bot viết", selection: $tone) {
                        ForEach(replyTones.indices, id: \.self) { i in
                            Text(LocalizedStringKey(replyTones[i].1)).tag(replyTones[i].0)
                        }
                    }
                    Button {
                        Task { await bot.saveConsoleProfile(name: status.name, palette: status.palette, style: tone) }
                    } label: {
                        Label("Lưu phong cách", systemImage: "checkmark")
                    }.modifier(GlassAction(prominent: false)).disabled(tone == status.style || bot.busy)
                    NavigationLink { ReplyRulesView() } label: {
                        Label("Câu trả lời mẫu", systemImage: "text.bubble")
                    }
                } header: { Text("Tin nhắn") } footer: {
                    Text("Bot ưu tiên biến thể có đúng phong cách được chọn. Nếu không có, bot dùng câu mẫu khác đã lưu.")
                }
            } else if bot.connected {
                Section("Máy chủ cũ") {
                    NavigationLink { Settings() } label: { Label("Cấu hình hiện có", systemImage: "slider.horizontal.3") }
                }
            } else {
                Section("Máy chủ") {
                    NavigationLink { BotServerSheet() } label: { Label("Kết nối Bot Console", systemImage: "server.rack") }
                }
            }
        }
        .scrollContentBackground(.hidden).background { BotBackdrop() }
        .navigationTitle("Cài đặt")
        .onAppear { tone = bot.console?.style ?? "natural" }
        .onChange(of: bot.console?.style) { _, value in if let value { tone = value } }
    }
}

struct ReplyRulesView: View {
    @EnvironmentObject private var bot: BotStore
    @State private var draft = ReplyPreferences()
    @State private var saved: ReplyPreferences?
    @State private var groups = ""
    @State private var sample = ""
    @State private var preview = ""
    @State private var confirmLive = false

    private func lines(_ input: String) -> [String] {
        input.split(whereSeparator: { $0.isNewline || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    private func persist() async {
        var candidate = draft
        candidate.groups = lines(groups)
        if let result = await bot.saveReplies(candidate) {
            if !((candidate.directFallback ?? []).isEmpty) && result.directFallback == nil {
                bot.error = "Cần cập nhật Bot Console lên 1.4 để lưu mẫu dự phòng."
            }
            saved = result; draft = result; groups = result.groups.joined(separator: "\n")
        }
    }
    var body: some View {
        Form {
            if let saved {
                Section {
                    Toggle("Bật câu trả lời mẫu", isOn: $draft.enabled)
                    Toggle("Chỉ chạy thử", isOn: $draft.dryRun)
                    TextField("ID nhóm cho phép, mỗi ID một dòng", text: $groups, axis: .vertical)
                        .keyboardType(.numbersAndPunctuation).lineLimit(1...4)
                    Button {
                        if draft.enabled && !draft.dryRun { confirmLive = true }
                        else { Task { await persist() } }
                    } label: { Label("Lưu quy tắc", systemImage: "checkmark.circle.fill") }
                        .modifier(GlassAction(prominent: true))
                        .disabled(draft == saved && lines(groups) == saved.groups)
                } header: { Text("Phạm vi") } footer: { Text("Tin nhắn riêng có thể được trả lời khi mẫu khớp. Trong nhóm, bot chỉ trả lời mẫu ở nhóm được cho phép và khi tin mở đầu bằng !bot.") }
                Section {
                    ForEach(draft.rules.indices, id: \.self) { i in
                        NavigationLink {
                            if draft.rules.indices.contains(i) { ReplyRuleView(rule: $draft.rules[i]) }
                        } label: {
                            LabeledContent {
                                Text("\(draft.rules[i].variants.count) biến thể")
                            } label: {
                                if draft.rules[i].title.isEmpty { Text("Mẫu mới") }
                                else { Text(verbatim: draft.rules[i].title) }
                            }
                        }
                    }.onDelete { draft.rules.remove(atOffsets: $0) }
                    Button {
                        draft.rules.append(ReplyRule())
                    } label: { Label("Thêm quy tắc", systemImage: "plus.circle.fill") }.disabled(draft.rules.count >= 24)
                    if draft.rules.isEmpty {
                        Button("Thêm ví dụ QR, mua file và bảng giá") {
                            draft.rules = [
                                ReplyRule(title: "Xin QR", keywords: ["xin qr", "mã chuyển khoản"], variants: [
                                    ReplyVariant(text: "Mình sẽ xác nhận đơn rồi gửi mã QR trong tin nhắn riêng nhé.", tone: "natural"),
                                    ReplyVariant(text: "Mã QR sẽ được gửi riêng sau khi xác nhận đơn.", tone: "concise")]),
                                ReplyRule(title: "Mua file", keywords: ["mua file", "đặt mua"], variants: [
                                    ReplyVariant(text: "Bạn gửi mình tên file muốn mua nha.", tone: "natural"),
                                    ReplyVariant(text: "Bạn muốn mua file nào?", tone: "concise")]),
                                ReplyRule(title: "Bảng giá", keywords: ["bảng giá", "giá bao nhiêu"], variants: [
                                    ReplyVariant(text: "Bạn muốn xem giá file nào để mình gửi đúng thông tin?", tone: "natural"),
                                    ReplyVariant(text: "Vui lòng cho biết tên file bạn muốn hỏi giá.", tone: "formal")])
                            ]
                        }
                    }
                } header: { Text("Mẫu và biến thể") } footer: { Text("Vuốt trái để xóa. Bot không tự tạo mã QR hay số tài khoản.") }
                Section {
                    NavigationLink {
                        ReplyFallbackView(variants: Binding(
                            get: { draft.directFallback ?? [] },
                            set: { draft.directFallback = $0 }
                        ))
                    } label: {
                        Label("Trả lời khi không khớp mẫu", systemImage: "bubble.left")
                    }
                } footer: {
                    Text("Chỉ dùng cho tin nhắn riêng. Để trống nếu không cần. Mỗi cuộc trò chuyện nhận tối đa một tin dự phòng mỗi 10 phút.")
                }
                Section {
                    TextField("Ví dụ: bạn cho mình xin QR", text: $sample)
                    Button {
                        Task { preview = await bot.previewReply(sample) ?? "" }
                    } label: { Label("Thử câu trả lời", systemImage: "play.circle") }
                        .modifier(GlassAction(prominent: false)).disabled(sample.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if !preview.isEmpty { Text(preview).textSelection(.enabled) }
                } header: { Text("Chạy thử") } footer: { Text("Dùng mẫu đã lưu. Không gửi tin Zalo.") }
            } else {
                Label("Cần Bot Console 1.3 để quản lý câu trả lời mẫu.", systemImage: "info.circle")
            }
        }
        .disabled(bot.busy)
        .scrollContentBackground(.hidden).background { BotBackdrop() }
        .navigationTitle("Câu trả lời mẫu")
        .task {
            if let value = await bot.readReplies() {
                saved = value; draft = value; groups = value.groups.joined(separator: "\n")
            }
        }
        .confirmationDialog("Bật gửi mẫu thật?", isPresented: $confirmLive, titleVisibility: .visible) {
            Button("Lưu và bật gửi mẫu") { Task { await persist() } }
            Button("Hủy", role: .cancel) {}
        } message: { Text("Bot có thể gửi một câu theo quy tắc hoặc mẫu dự phòng trong tin nhắn riêng.") }
    }
}

private struct ReplyRuleView: View {
    @Binding var rule: ReplyRule
    @State private var words = ""
    var body: some View {
        Form {
            Section("Nhận diện câu hỏi") {
                TextField("Tên mẫu", text: $rule.title)
                TextField("Cụm từ, mỗi cụm một dòng", text: $words, axis: .vertical).lineLimit(2...5)
            }
            ForEach(rule.variants.indices, id: \.self) { i in
                Section("Biến thể \(i + 1)") {
                    TextField("Nội dung trả lời", text: $rule.variants[i].text, axis: .vertical).lineLimit(2...7)
                    Picker("Phong cách", selection: $rule.variants[i].tone) {
                        Text("Bất kỳ").tag("any")
                        ForEach(replyTones.indices, id: \.self) { j in Text(LocalizedStringKey(replyTones[j].1)).tag(replyTones[j].0) }
                    }
                    if rule.variants.count > 1 {
                        Button("Xóa biến thể", role: .destructive) { rule.variants.remove(at: i) }
                    }
                }
            }
            Button { rule.variants.append(ReplyVariant()) } label: {
                Label("Thêm biến thể", systemImage: "plus.circle")
            }.disabled(rule.variants.count >= 9)
        }
        .scrollContentBackground(.hidden).background { BotBackdrop() }
        .navigationTitle("Sửa câu trả lời")
        .onAppear { words = rule.keywords.joined(separator: "\n") }
        .onChange(of: words) { _, value in
            rule.keywords = value.split(whereSeparator: { $0.isNewline || $0 == "," })
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
    }
}



private struct ReplyFallbackView: View {
    @Binding var variants: [ReplyVariant]

    var body: some View {
        Form {
            ForEach(variants.indices, id: \.self) { index in
                Section("Biến thể \(index + 1)") {
                    TextField("Nội dung trả lời", text: $variants[index].text, axis: .vertical).lineLimit(2...7)
                    Picker("Phong cách", selection: $variants[index].tone) {
                        Text("Bất kỳ").tag("any")
                        ForEach(replyTones.indices, id: \.self) { i in
                            Text(LocalizedStringKey(replyTones[i].1)).tag(replyTones[i].0)
                        }
                    }
                    Button("Xóa biến thể", role: .destructive) { variants.remove(at: index) }
                }
            }
            Button { variants.append(ReplyVariant()) } label: {
                Label("Thêm biến thể", systemImage: "plus.circle")
            }.disabled(variants.count >= 9)
        }
        .navigationTitle("Trả lời khi không khớp mẫu")
    }
}
