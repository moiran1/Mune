import Foundation

struct CookieEntry: Codable, Hashable, Sendable {
    var name: String
    var value: String
    var domain: String
    var path: String
    var expires: Int64?

    init(name: String, value: String, domain: String, path: String = "/", expires: Int64? = nil) {
        self.name = name
        self.value = value
        self.domain = domain
        self.path = path
        self.expires = expires
    }
}

final class CookieJar: @unchecked Sendable {
    private let storageKey: String
    private let defaults: UserDefaults
    private let lock = NSLock()
    private var entries: [CookieEntry] = []

    init(storageKey: String, defaults: UserDefaults = .standard) {
        self.storageKey = storageKey
        self.defaults = defaults
        load()
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([CookieEntry].self, from: data) else {
            return
        }
        entries = decoded
    }

    private func persistLocked() {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: storageKey)
        }
    }

    func list(domain: String? = nil) -> [CookieEntry] {
        lock.lock()
        defer { lock.unlock() }
        let nowSec = Int64(Date().timeIntervalSince1970)
        let before = entries.count
        entries.removeAll { entry in
            guard let exp = entry.expires else { return false }
            return exp > 0 && exp <= nowSec
        }
        if entries.count != before {
            persistLocked()
        }
        guard let domain = domain, !domain.trimmingCharacters(in: .whitespaces).isEmpty else {
            return entries
        }
        let norm = Self.normalizeDomain(domain)
        return entries.filter { Self.domainMatches(host: norm, cookieDomain: Self.normalizeDomain($0.domain)) }
    }

    func set(_ entry: CookieEntry) {
        guard !entry.name.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        let normDomain = Self.normalizeDomain(entry.domain)
        entries.removeAll { $0.name == entry.name && Self.normalizeDomain($0.domain) == normDomain }
        var normalized = entry
        normalized.domain = normDomain
        entries.append(normalized)
        persistLocked()
    }

    func remove(name: String? = nil, domain: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        let before = entries.count
        if name == nil && domain == nil {
            entries.removeAll()
        } else {
            let norm = domain.map(Self.normalizeDomain)
            entries.removeAll { entry in
                let nameMatch = (name == nil || entry.name == name)
                let domainMatch = (norm == nil || Self.domainMatches(host: norm!, cookieDomain: Self.normalizeDomain(entry.domain)) || Self.normalizeDomain(entry.domain) == norm!)
                return nameMatch && domainMatch
            }
        }
        if entries.count != before {
            persistLocked()
        }
    }

    func buildCookieHeader(url: String) -> String {
        guard let host = URL(string: url)?.host?.lowercased() else { return "" }
        return list(domain: host).map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    func applySetCookieHeaders(url: String, headers: [String]) {
        let defaultDomain = URL(string: url)?.host?.lowercased() ?? ""
        lock.lock()
        defer { lock.unlock() }
        var dirty = false
        for raw in headers {
            let parts = raw.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let pair = parts.first, let eqIdx = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<eqIdx]).trimmingCharacters(in: .whitespaces)
            let value = String(pair[pair.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            var domain = defaultDomain
            var path = "/"
            for attr in parts.dropFirst() {
                guard let aEq = attr.firstIndex(of: "=") else { continue }
                let ak = String(attr[..<aEq]).trimmingCharacters(in: .whitespaces).lowercased()
                let av = String(attr[attr.index(after: aEq)...]).trimmingCharacters(in: .whitespaces)
                if ak == "domain" && !av.isEmpty { domain = Self.normalizeDomain(av) }
                if ak == "path" && !av.isEmpty { path = av }
            }
            let normDomain = Self.normalizeDomain(domain)
            entries.removeAll { $0.name == name && Self.normalizeDomain($0.domain) == normDomain }
            if !value.isEmpty {
                entries.append(CookieEntry(name: name, value: value, domain: normDomain, path: path))
            }
            dirty = true
        }
        if dirty {
            persistLocked()
        }
    }

    static func normalizeDomain(_ d: String) -> String {
        var s = d.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while s.hasPrefix(".") { s.removeFirst() }
        return s
    }

    static func domainMatches(host: String, cookieDomain: String) -> Bool {
        guard !cookieDomain.isEmpty else { return false }
        return host == cookieDomain || host.hasSuffix(".\(cookieDomain)")
    }
}
