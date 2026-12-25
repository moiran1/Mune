import Foundation

enum WebDavSyncService {
    private static let backupFileName = "mune-backup.json"

    static func buildEndpointUrl(_ baseUrl: String) -> URL? {
        var s = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.hasSuffix("/") && !s.lowercased().hasSuffix(".json") {
            s.append("/")
        }
        let target = s.lowercased().hasSuffix(".json") ? s : "\(s)\(backupFileName)"
        return URL(string: target)
    }

    static func uploadBackup(
        baseUrl: String,
        username: String,
        password: String,
        payload: BackupPayload
    ) async throws {
        guard let url = buildEndpointUrl(baseUrl) else {
            throw HostCryptoError.invalidInput("WebDAV 地址无效")
        }
        let data = try JSONEncoder().encode(payload)
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.timeoutInterval = 25
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        applyAuth(&req, username: username, password: password)
        req.httpBody = data
        let (_, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw HostCryptoError.cryptoFailure("WebDAV 上传失败：HTTP \(http.statusCode)")
        }
    }

    static func downloadBackup(
        baseUrl: String,
        username: String,
        password: String
    ) async throws -> BackupPayload {
        guard let url = buildEndpointUrl(baseUrl) else {
            throw HostCryptoError.invalidInput("WebDAV 地址无效")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 25
        applyAuth(&req, username: username, password: password)
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw HostCryptoError.cryptoFailure("WebDAV 拉取失败：HTTP \(http.statusCode)")
        }
        return try JSONDecoder().decode(BackupPayload.self, from: data)
    }

    private static func applyAuth(_ req: inout URLRequest, username: String, password: String) {
        guard !username.isEmpty || !password.isEmpty else { return }
        let token = Data("\(username):\(password)".utf8).base64EncodedString()
        req.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
    }
}
