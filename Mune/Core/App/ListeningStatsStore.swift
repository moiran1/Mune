import Foundation
import Observation

struct ListeningStatsSnapshot: Codable, Sendable {
    var songs: [PlayStatEntry] = []
    var daily: [DailyListenRecord] = []
    var hourlyCounts: [Int] = Array(repeating: 0, count: 24)
    var totalPlays: Int = 0
    var totalListenMs: Int64 = 0
}

@Observable
final class ListeningStatsStore {
    private let prefs: AppPreferences
    private(set) var snapshot: ListeningStatsSnapshot

    init(prefs: AppPreferences) {
        self.prefs = prefs
        var loaded = prefs.loadStatsSnapshot()
        if loaded.hourlyCounts.count != 24 {
            loaded.hourlyCounts = Array(repeating: 0, count: 24)
        }
        self.snapshot = loaded
    }

    func recordListen(song: Song, durationMs: Int64, countAsPlay: Bool, date: Date = Date()) {
        guard durationMs > 0 || countAsPlay else { return }
        let safeMs = max(0, durationMs)
        let key = song.stableKey
        if let idx = snapshot.songs.firstIndex(where: { $0.key == key }) {
            if countAsPlay { snapshot.songs[idx].playCount += 1 }
            snapshot.songs[idx].listenMs += safeMs
            if snapshot.songs[idx].coverUrl == nil { snapshot.songs[idx].coverUrl = song.coverUrl }
        } else {
            snapshot.songs.append(PlayStatEntry(
                key: key,
                title: song.title,
                artist: song.artistText,
                provider: song.provider,
                albumName: song.album?.name ?? "",
                coverUrl: song.coverUrl,
                playCount: countAsPlay ? 1 : 0,
                listenMs: safeMs
            ))
        }

        let dateKey = Self.dateKey(for: date)
        if let dIdx = snapshot.daily.firstIndex(where: { $0.dateKey == dateKey }) {
            if countAsPlay { snapshot.daily[dIdx].playCount += 1 }
            snapshot.daily[dIdx].listenMs += safeMs
        } else {
            snapshot.daily.append(DailyListenRecord(dateKey: dateKey, playCount: countAsPlay ? 1 : 0, listenMs: safeMs))
        }
        if snapshot.daily.count > 400 {
            snapshot.daily.sort { $0.dateKey < $1.dateKey }
            snapshot.daily.removeFirst(snapshot.daily.count - 400)
        }

        if countAsPlay {
            let hour = Calendar.current.component(.hour, from: date)
            if hour >= 0 && hour < 24 {
                snapshot.hourlyCounts[hour] += 1
            }
            snapshot.totalPlays += 1
        }
        snapshot.totalListenMs += safeMs
        prefs.saveStatsSnapshot(snapshot)
    }

    var topSongs: [PlayStatEntry] {
        snapshot.songs.sorted {
            if $0.playCount != $1.playCount { return $0.playCount > $1.playCount }
            return $0.listenMs > $1.listenMs
        }
    }

    var topArtists: [(name: String, playCount: Int, listenMs: Int64)] {
        var acc: [String: (Int, Int64)] = [:]
        for item in snapshot.songs {
            let names = item.artist.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            for name in names {
                let prev = acc[name] ?? (0, 0)
                acc[name] = (prev.0 + item.playCount, prev.1 + item.listenMs)
            }
        }
        return acc.map { ($0.key, $0.value.0, $0.value.1) }.sorted {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return $0.2 > $1.2
        }
    }

    var topAlbums: [(name: String, artist: String, playCount: Int, coverUrl: String?)] {
        var acc: [String: (String, Int, String?)] = [:]
        for item in snapshot.songs where !item.albumName.isEmpty {
            let prev = acc[item.albumName] ?? (item.artist, 0, item.coverUrl)
            acc[item.albumName] = (prev.0, prev.1 + item.playCount, prev.2 ?? item.coverUrl)
        }
        return acc.map { ($0.key, $0.value.0, $0.value.1, $0.value.2) }.sorted { $0.2 > $1.2 }
    }

    var streakDays: Int {
        let activeDates = Set(snapshot.daily.filter { $0.playCount > 0 || $0.listenMs >= 10_000 }.map(\.dateKey))
        guard !activeDates.isEmpty else { return 0 }
        var streak = 0
        var day = Date()
        let cal = Calendar.current
        if !activeDates.contains(Self.dateKey(for: day)) {
            guard let yesterday = cal.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        while activeDates.contains(Self.dateKey(for: day)) {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return streak
    }

    var peakHourLabel: String {
        guard let maxVal = snapshot.hourlyCounts.max(), maxVal > 0,
              let hour = snapshot.hourlyCounts.firstIndex(of: maxVal) else {
            return "暂无"
        }
        switch hour {
        case 5..<9: return "清晨 \(hour):00"
        case 9..<12: return "上午 \(hour):00"
        case 12..<14: return "午间 \(hour):00"
        case 14..<18: return "下午 \(hour):00"
        case 18..<22: return "傍晚 \(hour):00"
        default: return "深夜 \(hour):00"
        }
    }

    func mergeImportedStats(_ entries: [PlayStatEntry]) {
        for entry in entries {
            if let idx = snapshot.songs.firstIndex(where: { $0.key == entry.key }) {
                snapshot.songs[idx].playCount = max(snapshot.songs[idx].playCount, entry.playCount)
                snapshot.songs[idx].listenMs = max(snapshot.songs[idx].listenMs, entry.listenMs)
            } else {
                snapshot.songs.append(entry)
            }
        }
        snapshot.totalPlays = snapshot.songs.reduce(0) { $0 + $1.playCount }
        snapshot.totalListenMs = snapshot.songs.reduce(0) { $0 + $1.listenMs }
        prefs.saveStatsSnapshot(snapshot)
    }

    func clearAll() {
        snapshot = ListeningStatsSnapshot()
        prefs.saveStatsSnapshot(snapshot)
    }

    static func dateKey(for date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }
}
