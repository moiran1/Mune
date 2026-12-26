import Foundation

struct ResolvedAudioStream: Sendable {
    var url: String
    var headers: [String: String]
    var sourceLabel: String
    var quality: String
    var isLx: Bool
    var durationMs: Int64
    var bitrate: Int
    var sizeBytes: Int64
    var isTrial: Bool
    var format: String

    init(
        url: String,
        headers: [String: String] = [:],
        sourceLabel: String,
        quality: String = "",
        isLx: Bool = false,
        durationMs: Int64 = 0,
        bitrate: Int = 0,
        sizeBytes: Int64 = 0,
        isTrial: Bool = false,
        format: String = ""
    ) {
        self.url = url
        self.headers = headers
        self.sourceLabel = sourceLabel
        self.quality = quality
        self.isLx = isLx
        self.durationMs = durationMs
        self.bitrate = bitrate
        self.sizeBytes = sizeBytes
        self.isTrial = isTrial
        self.format = format
    }
}

struct HomeFeedData: Sendable {
    var playlists: [Playlist] = []
    var songs: [Song] = []
    var charts: [Playlist] = []
    var albums: [Album] = []
    var artists: [Artist] = []
}

struct QrChannelInfo: Identifiable, Sendable {
    let id: String
    let name: String
    let prompt: String
}

struct QrCreateResult: Sendable {
    let key: String
    let url: String
    let imageBase64: String
    let prompt: String
}

struct QrCheckResult: Sendable {
    let status: String
    let credentials: [String: String]?
    let nickname: String?
    let message: String?
}

struct AuthSessionResult: Sendable {
    let credentials: [String: String]
    let nickname: String?
}

struct UserProfile: Sendable {
    let userId: String
    let nickname: String?
    let avatarUrl: String?
    let vipType: Int?
}

struct MembershipInfo: Sendable {
    let name: String
    let isMember: Bool
    let profile: UserProfile?
}

final class ScriptPlatform: @unchecked Sendable {
    let sourceId: String
    let displayName: String
    private let runtime: PluginRuntime

    init(sourceId: String, displayName: String, runtime: PluginRuntime) {
        self.sourceId = sourceId
        self.displayName = displayName
        self.runtime = runtime
    }

    func hasMember(_ capability: String, _ member: String) -> Bool {
        runtime.getRegisteredSource(sourceId)?.capabilities[capability]?.contains(member) == true
    }

    func canSearch() -> Bool { hasMember("search@1", "searchSongs") }
    func canAudio() -> Bool {
        hasMember("playback.audio@1", "getAudioSource") || hasMember("playback.audio@1", "getAudioUrl")
    }
    func isForeignSongSource() -> Bool {
        if hasMember("playback.audio@1", "getForeignAudioSource") { return true }
        return sourceId.lowercased().contains("foreign")
    }
    func canLogin() -> Bool {
        hasMember("auth@1", "createQr") ||
            hasMember("auth@1", "smsLogin") ||
            hasMember("auth@1", "sendSmsCode") ||
            hasMember("auth@1", "sendSms") ||
            hasMember("auth@1", "sendCaptcha") ||
            hasMember("auth@1", "webLogin") ||
            hasMember("auth@1", "login")
    }

    func canSmsLogin() -> Bool {
        (hasMember("auth@1", "sendSmsCode") || hasMember("auth@1", "sendSms") || hasMember("auth@1", "sendCaptcha")) &&
            (hasMember("auth@1", "smsLogin") || hasMember("auth@1", "loginBySms") || hasMember("auth@1", "loginWithPhone") || hasMember("auth@1", "verifySmsCode"))
    }

    func sendSmsCode(phone: String, countryCode: String = "86") async throws {
        if hasMember("auth@1", "sendSmsCode") {
            _ = try await runtime.invokeMember(
                sourceId: sourceId,
                capability: "auth@1",
                member: "sendSmsCode",
                args: [["phone": phone, "countryCode": countryCode]],
                timeoutSec: 600
            )
            return
        }
        let member = hasMember("auth@1", "sendSms") ? "sendSms" : "sendCaptcha"
        _ = try await runtime.invokeMember(sourceId: sourceId, capability: "auth@1", member: member, args: [phone], timeoutSec: 600)
    }

    func loginBySms(phone: String, code: String, countryCode: String = "86") async throws -> AuthSessionResult {
        let raw: String
        if hasMember("auth@1", "smsLogin") {
            raw = try await runtime.invokeMember(
                sourceId: sourceId,
                capability: "auth@1",
                member: "smsLogin",
                args: [["phone": phone, "countryCode": countryCode, "code": code]],
                timeoutSec: 600
            )
        } else {
            let member: String
            if hasMember("auth@1", "loginBySms") { member = "loginBySms" }
            else if hasMember("auth@1", "loginWithPhone") { member = "loginWithPhone" }
            else { member = "verifySmsCode" }
            raw = try await runtime.invokeMember(sourceId: sourceId, capability: "auth@1", member: member, args: [phone, code], timeoutSec: 600)
        }
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HostCryptoError.invalidInput("短信登录返回无效响应")
        }
        let creds = toStringMap(obj["credentials"]) ?? toStringMap(obj) ?? [:]
        guard !creds.isEmpty else {
            throw HostCryptoError.cryptoFailure(optString(obj["message"]) ?? "验证码登录失败")
        }
        return AuthSessionResult(credentials: creds, nickname: optString(obj["nickname"]))
    }
    func canHome() -> Bool {
        hasMember("coda.home@1", "getHomeFeed") ||
            hasMember("recommendations@1", "getRecommendedCollections") ||
            hasMember("recommendations@1", "getDailySongs") ||
            hasMember("coda.charts@1", "getToplists") ||
            hasMember("explore@1", "getShelves") ||
            hasMember("recommendations@1", "getRecommendedPlaylists") ||
            hasMember("explore@1", "getPlaylists")
    }

    private func callObj(_ capability: String, _ member: String, _ args: [Any] = [], timeoutSec: TimeInterval = 15) async -> [String: Any]? {
        guard let raw = try? await runtime.invokeMember(sourceId: sourceId, capability: capability, member: member, args: args, timeoutSec: timeoutSec) else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "null", let data = trimmed.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private func callArr(_ capability: String, _ member: String, _ args: [Any] = [], timeoutSec: TimeInterval = 15) async -> [Any]? {
        guard let raw = try? await runtime.invokeMember(sourceId: sourceId, capability: capability, member: member, args: args, timeoutSec: timeoutSec) else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "null", let data = trimmed.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else { return nil }
        if let arr = parsed as? [Any] { return arr }
        if let obj = parsed as? [String: Any] {
            return (obj["items"] as? [Any]) ?? (obj["songs"] as? [Any]) ?? (obj["playlists"] as? [Any])
        }
        return nil
    }

    // MARK: - Home / Discovery

    func getHomeFeed() async -> HomeFeedData {
        if hasMember("coda.home@1", "getHomeFeed") {
            if let raw = try? await runtime.invokeMember(sourceId: sourceId, capability: "coda.home@1", member: "getHomeFeed", args: [], timeoutSec: 10) {
                let parsed = parseHomeFeedRaw(raw)
                if !parsed.playlists.isEmpty || !parsed.songs.isEmpty {
                    return parsed
                }
            }
        }
        var pls: [Playlist] = []
        if hasMember("recommendations@1", "getRecommendedCollections") {
            pls = parsePlaylists(await callArr("recommendations@1", "getRecommendedCollections", [20], timeoutSec: 10))
        } else if hasMember("coda.charts@1", "getToplists") {
            pls = parsePlaylists(await callArr("coda.charts@1", "getToplists", [], timeoutSec: 10))
        } else if hasMember("recommendations@1", "getRecommendedPlaylists") {
            pls = parsePlaylists(await callArr("recommendations@1", "getRecommendedPlaylists", [], timeoutSec: 10))
        } else if hasMember("explore@1", "getPlaylists") {
            pls = parsePlaylists(await callArr("explore@1", "getPlaylists", [], timeoutSec: 10))
        }

        var songs: [Song] = []
        if hasMember("recommendations@1", "getDailySongs") {
            songs = parseSongs(await callArr("recommendations@1", "getDailySongs", [], timeoutSec: 10))
        } else if hasMember("recommendations@1", "getRecommendedSongs") {
            songs = parseSongs(await callArr("recommendations@1", "getRecommendedSongs", [], timeoutSec: 10))
        }
        return HomeFeedData(playlists: pls, songs: songs)
    }

    private func parseHomeFeedRaw(_ raw: String) -> HomeFeedData {
        var playlists: [Playlist] = []
        var songs: [Song] = []
        var seenPl = Set<String>()
        var seenSong = Set<String>()

        func pushPl(_ p: Playlist) { if !p.id.isEmpty && seenPl.insert(p.id).inserted { playlists.append(p) } }
        func pushSong(_ s: Song) { if !s.id.isEmpty && seenSong.insert(s.id).inserted { songs.append(s) } }
        func looksLikeSong(_ o: [String: Any]) -> Bool {
            o["artists"] != nil || o["durationMs"] != nil || o["duration"] != nil || o["album"] != nil
        }
        func parseSections(_ arr: [[String: Any]]?) {
            guard let arr = arr else { return }
            for sec in arr {
                let secType = ((sec["type"] as? String) ?? (sec["kind"] as? String) ?? "").lowercased()
                if let items = sec["items"] as? [[String: Any]] {
                    for item in items {
                        if secType == "songs" || secType == "tracks" || (secType.isEmpty && looksLikeSong(item)) {
                            if let s = parseSingleSong(item) { pushSong(s) }
                        } else if secType == "playlists" || secType == "collections" || secType == "charts" || item["title"] != nil {
                            pushPl(parsePlaylist(item))
                        }
                    }
                }
                parsePlaylists(sec["playlists"] as? [Any]).forEach(pushPl)
                parseSongs(sec["songs"] as? [Any]).forEach(pushSong)
            }
        }

        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) else {
            return HomeFeedData()
        }
        if let arr = parsed as? [[String: Any]] {
            parseSections(arr)
        } else if let root = parsed as? [String: Any] {
            parsePlaylists(root["playlists"] as? [Any]).forEach(pushPl)
            parseSongs(root["songs"] as? [Any]).forEach(pushSong)
            parseSections(root["sections"] as? [[String: Any]])
            parseSections(root["shelves"] as? [[String: Any]])
            parseSections(root["items"] as? [[String: Any]])
            let reserved: Set<String> = ["sections", "shelves", "items", "playlists", "songs"]
            for (k, v) in root where !reserved.contains(k) {
                guard let arr = v as? [[String: Any]] else { continue }
                for item in arr {
                    if looksLikeSong(item) {
                        if let s = parseSingleSong(item) { pushSong(s) }
                    } else if item["title"] != nil || item["name"] != nil {
                        pushPl(parsePlaylist(item))
                    }
                }
            }
        }
        return HomeFeedData(playlists: playlists, songs: songs)
    }

    // MARK: - Search

    func searchSongs(_ keyword: String, limit: Int = 30, offset: Int = 0) async -> [Song] {
        guard hasMember("search@1", "searchSongs") else { return [] }
        return parseSongs(await callArr("search@1", "searchSongs", [keyword, limit, offset], timeoutSec: 12))
    }

    func searchPlaylists(_ keyword: String, limit: Int = 20, offset: Int = 0) async -> [Playlist] {
        guard hasMember("search@1", "searchPlaylists") else { return [] }
        return parsePlaylists(await callArr("search@1", "searchPlaylists", [keyword, limit, offset], timeoutSec: 12))
    }

    func searchAlbums(_ keyword: String, limit: Int = 20, offset: Int = 0) async -> [Album] {
        guard hasMember("search@1", "searchAlbums") else { return [] }
        return parseAlbums(await callArr("search@1", "searchAlbums", [keyword, limit, offset], timeoutSec: 12))
    }

    func searchArtists(_ keyword: String, limit: Int = 20, offset: Int = 0) async -> [Artist] {
        guard hasMember("search@1", "searchArtists") else { return [] }
        return parseArtists(await callArr("search@1", "searchArtists", [keyword, limit, offset], timeoutSec: 12))
    }

    // MARK: - Catalog & Details

    func getPlaylistDetail(_ playlist: Playlist) async -> (Playlist?, [Song]) {
        let obj: [String: Any]?
        if hasMember("catalog@1", "getPlaylistDetail") {
            var pObj: [String: Any] = ["id": playlist.id, "title": playlist.title]
            if let dj = playlist.dataJson, let d = dj.data(using: .utf8), let parsed = try? JSONSerialization.jsonObject(with: d) {
                pObj["data"] = parsed
            }
            obj = await callObj("catalog@1", "getPlaylistDetail", [pObj])
        } else if hasMember("catalog@1", "getPlaylist") {
            obj = await callObj("catalog@1", "getPlaylist", [playlist.id])
        } else {
            obj = nil
        }
        guard let obj = obj else { return (nil, []) }
        let pl = (obj["playlist"] as? [String: Any]).map(parsePlaylist)
        let songs = parseSongs((obj["songs"] as? [Any]) ?? (obj["tracks"] as? [Any]))
        return (pl, songs)
    }

    func getAlbumDetail(_ album: Album) async -> (Album?, [Song]) {
        let obj: [String: Any]?
        if hasMember("catalog@1", "getAlbumDetail") {
            obj = await callObj("catalog@1", "getAlbumDetail", [["id": album.id, "title": album.title]])
        } else if hasMember("catalog@1", "getAlbum") {
            obj = await callObj("catalog@1", "getAlbum", [album.id])
        } else {
            obj = nil
        }
        guard let obj = obj else { return (nil, []) }
        let al = (obj["album"] as? [String: Any]).map(parseAlbum)
        let songs = parseSongs((obj["songs"] as? [Any]) ?? (obj["tracks"] as? [Any]))
        return (al, songs)
    }

    func getArtistDetail(_ artist: Artist) async -> (Artist?, [Song]) {
        let obj: [String: Any]?
        if hasMember("catalog@1", "getArtistDetail") {
            obj = await callObj("catalog@1", "getArtistDetail", [["id": artist.id, "name": artist.name]])
        } else if hasMember("catalog@1", "getArtist") {
            obj = await callObj("catalog@1", "getArtist", [artist.id])
        } else {
            obj = nil
        }
        guard let obj = obj else { return (nil, []) }
        let ar = (obj["artist"] as? [String: Any]).map(parseArtist)
        let songs = parseSongs((obj["songs"] as? [Any]) ?? (obj["hotSongs"] as? [Any]))
        return (ar, songs)
    }

    func getArtistAlbums(_ artist: Artist, limit: Int = 20) async -> [Album] {
        guard hasMember("catalog@1", "getArtistAlbums") else { return [] }
        return parseAlbums(await callArr("catalog@1", "getArtistAlbums", [["id": artist.id, "name": artist.name], limit, 0]))
    }

    func getSimilarArtists(_ artist: Artist) async -> [Artist] {
        guard hasMember("catalog@1", "getSimilarArtists") else { return [] }
        return parseArtists(await callArr("catalog@1", "getSimilarArtists", [["id": artist.id, "name": artist.name]]))
    }

    func getSimilarSongs(_ song: Song, limit: Int = 20) async -> [Song] {
        guard hasMember("catalog@1", "getSimilarSongs") else { return [] }
        return parseSongs(await callArr("catalog@1", "getSimilarSongs", [songToDict(song), limit]))
    }

    func getPersonalFm() async -> [Song] {
        guard hasMember("recommendations@1", "getPersonalFm") else { return [] }
        return parseSongs(await callArr("recommendations@1", "getPersonalFm", []))
    }

    func getToplists() async -> [Playlist] {
        guard hasMember("coda.charts@1", "getToplists") else { return [] }
        return parsePlaylists(await callArr("coda.charts@1", "getToplists", []))
    }

    // MARK: - Playback & Lyrics

    func getAudioUrl(_ song: Song, quality: AudioQuality) async -> ResolvedAudioStream? {
        let member: String
        if hasMember("playback.audio@1", "getAudioSource") {
            member = "getAudioSource"
        } else if hasMember("playback.audio@1", "getAudioUrl") {
            member = "getAudioUrl"
        } else {
            return nil
        }
        guard let raw = try? await runtime.invokeMember(
            sourceId: sourceId,
            capability: "playback.audio@1",
            member: member,
            args: [songToDict(song), quality.apiValue],
            timeoutSec: 12
        ) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "null" else { return nil }
        if trimmed.hasPrefix("{"), let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            guard var url = obj["url"] as? String, !url.isEmpty else { return nil }
            if let enc = obj["encryption"] as? [String: Any],
               let scheme = (enc["scheme"] as? String)?.lowercased(),
               let key = enc["key"] as? String, !key.isEmpty,
               (scheme == "qmc" || scheme == "qishui") {
                url = ContentDecryption.carryingKey(scheme: scheme, key: key, url: url)
            }
            var headers: [String: String] = [:]
            if let h = obj["headers"] as? [String: Any] {
                for (k, v) in h { headers[k] = String(describing: v) }
            }
            if !headers.keys.contains(where: { $0.lowercased() == "user-agent" }) {
                headers["User-Agent"] = defaultBrowserUserAgent
            }
            let rawDur = int64Val(obj["durationMs"]) ?? int64Val(obj["duration"]) ?? int64Val(obj["time"]) ?? 0
            let durMs: Int64 = (rawDur > 0 && rawDur < 1000) ? rawDur * 1000 : rawDur
            let br = Int(int64Val(obj["bitrate"]) ?? int64Val(obj["br"]) ?? 0)
            let sizeBytes = int64Val(obj["size"]) ?? int64Val(obj["sizeBytes"]) ?? 0
            let fmt = stringVal(obj["format"]).isEmpty ? stringVal(obj["type"]) : stringVal(obj["format"])
            let trialObj = obj["freeTrialInfo"]
            let hasFreeTrialInfo = trialObj != nil && !(trialObj is NSNull)
            let trialFlag = hasFreeTrialInfo
                || (obj["trial"] as? Bool == true)
                || (obj["isTrial"] as? Bool == true)
                || (obj["preview"] as? Bool == true)
                || (obj["isPreview"] as? Bool == true)
            return ResolvedAudioStream(
                url: url,
                headers: headers,
                sourceLabel: displayName,
                quality: obj["quality"] as? String ?? quality.apiValue,
                isLx: false,
                durationMs: durMs,
                bitrate: br,
                sizeBytes: sizeBytes,
                isTrial: trialFlag,
                format: fmt
            )
        } else {
            let clean = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            guard !clean.isEmpty else { return nil }
            return ResolvedAudioStream(
                url: clean,
                headers: ["User-Agent": defaultBrowserUserAgent],
                sourceLabel: displayName,
                quality: quality.apiValue,
                isLx: false
            )
        }
    }

    func getLyrics(_ song: Song) async -> LyricsData? {
        guard hasMember("lyrics@1", "getLyrics"),
              let obj = await callObj("lyrics@1", "getLyrics", [songToDict(song)], timeoutSec: 10) else {
            return nil
        }
        var lrc = obj["lrc"] as? String ?? ""
        var yrc = obj["yrc"] as? String ?? ""
        var qrc = obj["qrc"] as? String ?? ""
        var krc = obj["krc"] as? String ?? ""
        let ttml = obj["ttml"] as? String ?? ""
        if let main = obj["main"] as? [String: Any] {
            let fmt = (main["format"] as? String ?? "yrc").lowercased()
            var text = main["text"] as? String ?? ""
            let encrypted = main["encrypted"] as? Bool ?? false
            if !text.isEmpty {
                if encrypted && (fmt == "qrc" || fmt == "krc") {
                    if let dec = try? ContentDecryption.decryptLyrics(scheme: fmt, payload: text) {
                        text = dec
                    }
                }
                switch fmt {
                case "yrc": if yrc.isEmpty { yrc = text }
                case "qrc": if qrc.isEmpty { qrc = text }
                case "krc": if krc.isEmpty { krc = text }
                case "lrcx":
                    let decoded = (try? ContentDecryption.decryptLyrics(scheme: "lrcx", payload: text)) ?? text
                    if lrc.isEmpty { lrc = decoded }
                default: if lrc.isEmpty { lrc = text }
                }
            }
        }
        let trans = (obj["translation"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (obj["tlyric"] as? String ?? "")
        let roma = (obj["romanization"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (obj["romalrc"] as? String ?? "")
        var data = LyricsData(lrc: lrc, tlyric: trans, romalrc: roma, yrc: yrc, qrc: qrc, krc: krc, ttml: ttml)
        data.lines = LyricParser.parseLyricsData(data)
        return data
    }

    func getComments(_ song: Song, limit: Int = 30) async -> ([SongComment], [SongComment]) {
        guard hasMember("coda.comments@1", "getComments"),
              let obj = await callObj("coda.comments@1", "getComments", [songToDict(song), "hot", limit, 0]) else {
            return ([], [])
        }
        let hot = parseComments(obj["hotComments"] as? [Any])
        let latest = parseComments((obj["comments"] as? [Any]) ?? (obj["items"] as? [Any]))
        return (hot, latest)
    }

    // MARK: - Library

    func getUserPlaylists() async -> [Playlist] {
        guard hasMember("library@1", "getUserPlaylists") else { return [] }
        return parsePlaylists(await callArr("library@1", "getUserPlaylists", []))
    }

    func getLikedSongs() async -> [Song] {
        guard hasMember("library@1", "getLikedSongs") else { return [] }
        return parseSongs(await callArr("library@1", "getLikedSongs", []))
    }

    func getUserAlbums() async -> [Album] {
        guard hasMember("library@1", "getUserAlbums") else { return [] }
        return parseAlbums(await callArr("library@1", "getUserAlbums", []))
    }

    func getFollowedArtists() async -> [Artist] {
        guard hasMember("library@1", "getFollowedArtists") else { return [] }
        return parseArtists(await callArr("library@1", "getFollowedArtists", []))
    }

    func getCloudSongs(limit: Int = 50, offset: Int = 0) async -> [Song] {
        if hasMember("library@1", "getCloudSongs") {
            return parseSongs(await callArr("library@1", "getCloudSongs", [limit, offset]))
        }
        if hasMember("coda.cloud@1", "getCloudTracks") {
            return parseSongs(await callArr("coda.cloud@1", "getCloudTracks", [limit, offset]))
        }
        return []
    }

    // MARK: - Auth

    func getQrChannels() -> [QrChannelInfo] {
        guard let raw = runtime.getRegisteredSource(sourceId)?.valuesJsonMap["auth@1"],
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = obj["qrChannels"] as? [[String: Any]] else {
            return []
        }
        return arr.compactMap { o in
            let id = o["id"] as? String ?? ""
            let name = o["name"] as? String ?? ""
            guard !id.isEmpty, !name.isEmpty else { return nil }
            return QrChannelInfo(id: id, name: name, prompt: o["prompt"] as? String ?? "")
        }
    }

    func createQr(channel: String? = nil) async throws -> QrCreateResult {
        let args: [Any] = (channel?.isEmpty == false) ? [channel!] : []
        let raw = try await runtime.invokeMember(
            sourceId: sourceId,
            capability: "auth@1",
            member: "createQr",
            args: args,
            timeoutSec: 20
        )
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "null",
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HostCryptoError.cryptoFailure("插件未返回有效的二维码数据")
        }
        let key = stringVal(obj["key"])
        let url = nonEmpty(stringVal(obj["url"]), stringVal(obj["qrUrl"]))
        let imageBase64 = nonEmpty(stringVal(obj["imageBase64"]), stringVal(obj["qrImage"]))
        guard !url.isEmpty || !imageBase64.isEmpty else {
            throw HostCryptoError.cryptoFailure(nonEmpty(stringVal(obj["message"]), "二维码内容为空"))
        }
        return QrCreateResult(
            key: key,
            url: url,
            imageBase64: imageBase64,
            prompt: stringVal(obj["prompt"])
        )
    }

    func cancelQr(key: String) async {
        guard !key.isEmpty, hasMember("auth@1", "cancelQr") else { return }
        _ = try? await runtime.invokeMember(sourceId: sourceId, capability: "auth@1", member: "cancelQr", args: [key], timeoutSec: 8)
    }

    func logout() async {
        guard hasMember("auth@1", "logout") else { return }
        _ = try? await runtime.invokeMember(sourceId: sourceId, capability: "auth@1", member: "logout", args: [], timeoutSec: 8)
    }

    func checkLogin(key: String) async -> QrCheckResult {
        do {
            let raw = try await runtime.invokeMember(sourceId: sourceId, capability: "auth@1", member: "checkLogin", args: [key], timeoutSec: 12)
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed != "null",
                  let data = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return QrCheckResult(status: "error", credentials: nil, nickname: nil, message: "空响应")
            }
            return QrCheckResult(
                status: stringVal(obj["status"]).isEmpty ? "error" : stringVal(obj["status"]),
                credentials: toStringMap(obj["credentials"]),
                nickname: optString(obj["nickname"]),
                message: optString(obj["message"])
            )
        } catch {
            return QrCheckResult(status: "error", credentials: nil, nickname: nil, message: error.localizedDescription)
        }
    }

    static func isQrConfirmedStatus(_ status: String) -> Bool {
        let norm = status.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return norm == "confirmed" || norm == "authorized" || norm == "success"
    }

    func webLogin() async throws -> AuthSessionResult {
        let member = hasMember("auth@1", "webLogin") ? "webLogin" : "login"
        let raw = try await runtime.invokeMember(sourceId: sourceId, capability: "auth@1", member: member, args: [], timeoutSec: 600)
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HostCryptoError.cryptoFailure("网页登录已取消")
        }
        let creds = toStringMap(obj["credentials"]) ?? toStringMap(obj) ?? [:]
        guard !creds.isEmpty else {
            throw HostCryptoError.cryptoFailure(optString(obj["message"]) ?? "网页登录未获取到有效凭证")
        }
        return AuthSessionResult(
            credentials: creds,
            nickname: (obj["nickname"] as? String) ?? (obj["name"] as? String)
        )
    }

    func restoreSession(credentials: [String: String]) async {
        guard hasMember("auth@1", "restoreSession") else { return }
        _ = try? await runtime.invokeMember(sourceId: sourceId, capability: "auth@1", member: "restoreSession", args: [credentials], timeoutSec: 10)
    }

    func getProfile(credentials: [String: String]) async -> UserProfile? {
        guard hasMember("auth@1", "getProfile"),
              let obj = await callObj("auth@1", "getProfile", [credentials]) else { return nil }
        return UserProfile(
            userId: (obj["userId"] as? String) ?? (obj["id"] as? String) ?? "",
            nickname: (obj["nickname"] as? String) ?? (obj["name"] as? String),
            avatarUrl: obj["avatarUrl"] as? String,
            vipType: obj["vipType"] as? Int
        )
    }

    // MARK: - JSON Parsing Helpers

    private func toStringMap(_ raw: Any?) -> [String: String]? {
        guard let dict = raw as? [String: Any] else { return nil }
        var out: [String: String] = [:]
        for (k, v) in dict { out[k] = String(describing: v) }
        return out
    }

    private func songToDict(_ song: Song) -> [String: Any] {
        var dict: [String: Any] = [
            "id": song.id,
            "provider": song.provider.isEmpty ? sourceId : song.provider,
            "title": song.title,
            "artists": song.artists.map { a -> [String: Any] in
                var o: [String: Any] = ["name": a.name]
                if let id = a.id { o["id"] = id }
                return o
            }
        ]
        if let alb = song.album {
            var o: [String: Any] = ["name": alb.name]
            if let id = alb.id { o["id"] = id }
            dict["album"] = o
        }
        if let cover = song.coverUrl { dict["coverUrl"] = cover }
        if song.durationMs > 0 { dict["durationMs"] = song.durationMs }
        if let dj = song.dataJson, let d = dj.data(using: .utf8), let parsed = try? JSONSerialization.jsonObject(with: d) {
            dict["data"] = parsed
        }
        return dict
    }

    private func parseSingleSong(_ o: [String: Any]) -> Song? {
        let id = stringVal(o["id"])
        guard !id.isEmpty else { return nil }
        let album: AlbumRef?
        if let s = o["album"] as? String {
            album = AlbumRef(name: s)
        } else if let ao = o["album"] as? [String: Any] {
            album = AlbumRef(id: optString(ao["id"]), name: stringVal(ao["name"]))
        } else {
            album = nil
        }
        var dataJson: String?
        if let d = o["data"], JSONSerialization.isValidJSONObject(d),
           let data = try? JSONSerialization.data(withJSONObject: d) {
            dataJson = String(data: data, encoding: .utf8)
        }
        let title = nonEmpty(stringVal(o["title"]), stringVal(o["name"]), "未知歌曲")
        let cover = extractCoverUrl(o)
        let dur = int64Val(o["durationMs"]) ?? int64Val(o["duration"]) ?? 0
        return Song(
            id: id,
            provider: nonEmpty(stringVal(o["provider"]), sourceId),
            title: title,
            artists: parseArtistCredits(o["artists"]),
            album: album,
            coverUrl: cover,
            durationMs: dur,
            vip: o["vip"] as? Bool ?? false,
            dataJson: dataJson
        )
    }

    private func parseSongs(_ arr: [Any]?) -> [Song] {
        guard let arr = arr else { return [] }
        return arr.compactMap { ($0 as? [String: Any]).flatMap(parseSingleSong) }
    }

    private func parsePlaylists(_ arr: [Any]?) -> [Playlist] {
        guard let arr = arr else { return [] }
        return arr.compactMap { ($0 as? [String: Any]).map(parsePlaylist) }
    }

    private func parsePlaylist(_ o: [String: Any]) -> Playlist {
        var dataJson: String?
        if let d = o["data"], JSONSerialization.isValidJSONObject(d),
           let data = try? JSONSerialization.data(withJSONObject: d) {
            dataJson = String(data: data, encoding: .utf8)
        }
        return Playlist(
            id: stringVal(o["id"]),
            provider: nonEmpty(stringVal(o["provider"]), sourceId),
            title: nonEmpty(stringVal(o["title"]), stringVal(o["name"]), "歌单"),
            description: stringVal(o["description"]),
            coverUrl: extractCoverUrl(o),
            trackCount: (o["trackCount"] as? NSNumber)?.intValue,
            creatorName: optString(o["creatorName"]),
            isOwned: o["isOwned"] as? Bool ?? false,
            dataJson: dataJson
        )
    }

    private func parseAlbums(_ arr: [Any]?) -> [Album] {
        guard let arr = arr else { return [] }
        return arr.compactMap { ($0 as? [String: Any]).map(parseAlbum) }
    }

    private func parseAlbum(_ o: [String: Any]) -> Album {
        Album(
            id: stringVal(o["id"]),
            provider: nonEmpty(stringVal(o["provider"]), sourceId),
            title: nonEmpty(stringVal(o["title"]), stringVal(o["name"]), "专辑"),
            description: stringVal(o["description"]),
            coverUrl: extractCoverUrl(o),
            artists: parseArtistCredits(o["artists"]),
            trackCount: (o["trackCount"] as? NSNumber)?.intValue,
            publishTime: optString(o["publishTime"])
        )
    }

    private func parseArtists(_ arr: [Any]?) -> [Artist] {
        guard let arr = arr else { return [] }
        return arr.compactMap { ($0 as? [String: Any]).map(parseArtist) }
    }

    private func parseArtist(_ o: [String: Any]) -> Artist {
        Artist(
            id: stringVal(o["id"]),
            provider: nonEmpty(stringVal(o["provider"]), sourceId),
            name: nonEmpty(stringVal(o["name"]), "歌手"),
            description: stringVal(o["description"]),
            coverUrl: extractCoverUrl(o),
            trackCount: (o["trackCount"] as? NSNumber)?.intValue,
            albumCount: (o["albumCount"] as? NSNumber)?.intValue
        )
    }

    private func parseArtistCredits(_ raw: Any?) -> [ArtistCredit] {
        if let s = raw as? String, !s.isEmpty { return [ArtistCredit(name: s)] }
        if let arr = raw as? [Any] {
            return arr.compactMap { item in
                if let s = item as? String, !s.isEmpty { return ArtistCredit(name: s) }
                if let o = item as? [String: Any] {
                    return ArtistCredit(id: optString(o["id"]), name: stringVal(o["name"]), coverUrl: optString(o["coverUrl"]))
                }
                return nil
            }
        }
        return []
    }

    private func parseComments(_ arr: [Any]?) -> [SongComment] {
        guard let arr = arr else { return [] }
        return arr.enumerated().compactMap { idx, raw in
            guard let o = raw as? [String: Any] else { return nil }
            let content = stringVal(o["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { return nil }
            let user = o["user"] as? [String: Any]
            let author = nonEmpty(optString(user?["nickname"]) ?? "", stringVal(o["author"]), "听友")
            let avatar = optString(user?["avatarUrl"]) ?? optString(o["avatarUrl"])
            return SongComment(
                id: nonEmpty(stringVal(o["id"]), "\(idx)"),
                author: author,
                avatarUrl: avatar,
                content: content,
                likedCount: (o["likedCount"] as? NSNumber)?.intValue ?? (o["likes"] as? NSNumber)?.intValue ?? 0,
                timeText: nonEmpty(stringVal(o["timeStr"]), stringVal(o["timeText"]))
            )
        }
    }

    private func stringVal(_ raw: Any?) -> String {
        if let s = raw as? String { return s }
        if let n = raw as? NSNumber { return n.stringValue }
        return ""
    }

    private func extractCoverUrl(_ o: [String: Any]) -> String? {
        for key in ["coverUrl", "cover", "picUrl", "coverImgUrl", "imgUrl", "imageUrl"] {
            if let s = optString(o[key]) { return s }
        }
        if let alb = o["album"] as? [String: Any] {
            if let s = optString(alb["coverUrl"]) ?? optString(alb["picUrl"]) { return s }
        }
        if let al = o["al"] as? [String: Any] {
            if let s = optString(al["picUrl"]) ?? optString(al["coverUrl"]) { return s }
        }
        return nil
    }

    private func optString(_ raw: Any?) -> String? {
        let s = stringVal(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    private func int64Val(_ raw: Any?) -> Int64? {
        if let n = raw as? NSNumber { return n.int64Value }
        if let s = raw as? String { return Int64(s) }
        return nil
    }

    private func nonEmpty(_ values: String...) -> String {
        values.first { !$0.isEmpty } ?? ""
    }
}
