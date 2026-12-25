import SwiftUI

struct StatsView: View {
    let app: AppRuntime
    let isWide: Bool
    let bottomPadding: CGFloat

    @State private var rankTab = 0
    @Environment(\.munePalette) private var palette

    var body: some View {
        let store = app.statsStore
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("听歌统计")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(palette.textPrimary)
                    Text("记录你的每一段旋律足迹")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            if isWide {
                HStack(alignment: .top, spacing: 16) {
                    ScrollView {
                        insightsPanel(store)
                            .padding(.bottom, bottomPadding)
                    }
                    .frame(maxWidth: .infinity)

                    ScrollView {
                        rankingsPanel(store)
                            .padding(.bottom, bottomPadding)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 16)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        insightsPanel(store)
                        rankingsPanel(store)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, bottomPadding)
                }
            }
        }
        .background(palette.canvasBg)
    }

    private func insightsPanel(_ store: ListeningStatsStore) -> some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                bentoCard(title: "累计播放", value: "\(store.snapshot.totalPlays) 首", icon: "play.circle.fill")
                bentoCard(title: "听歌时长", value: TimeFormatHelper.formatDurationHours(store.snapshot.totalListenMs), icon: "clock.fill")
                bentoCard(title: "连续听歌", value: "\(store.streakDays) 天", icon: "flame.fill")
                bentoCard(title: "偏好时段", value: store.peakHourLabel, icon: "moon.stars.fill")
            }

            // 24 小时分布柱状图
            VStack(alignment: .leading, spacing: 10) {
                Text("24 小时活跃分布")
                    .font(.subheadline.bold())
                    .foregroundStyle(palette.textPrimary)
                let maxVal = max(1, store.snapshot.hourlyCounts.max() ?? 1)
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(0..<24, id: \.self) { hour in
                        let v = store.snapshot.hourlyCounts[hour]
                        let ratio = CGFloat(v) / CGFloat(maxVal)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(v > 0 ? palette.accent : palette.surfaceElevated)
                            .frame(height: max(6, ratio * 76))
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 80, alignment: .bottom)
                HStack {
                    Text("0:00")
                    Spacer()
                    Text("6:00")
                    Spacer()
                    Text("12:00")
                    Spacer()
                    Text("18:00")
                    Spacer()
                    Text("23:00")
                }
                .font(.caption2)
                .foregroundStyle(palette.textTertiary)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.surfaceElevated))
        }
    }

    private func rankingsPanel(_ store: ListeningStatsStore) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("排行", selection: $rankTab) {
                Text("常听歌曲").tag(0)
                Text("常听歌手").tag(1)
                Text("常听专辑").tag(2)
            }
            .pickerStyle(.segmented)

            if rankTab == 0 {
                let songs = store.topSongs
                if songs.isEmpty {
                    emptyHint("播放歌曲后会自动累积统计")
                } else {
                    ForEach(Array(songs.prefix(30).enumerated()), id: \.element.key) { idx, entry in
                        HStack(spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                                .foregroundStyle(idx < 3 ? palette.accent : palette.textTertiary)
                                .frame(width: 24)
                            MuneArtwork(urlString: entry.coverUrl, size: 42, cornerRadius: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.title).font(.subheadline.weight(.medium)).foregroundStyle(palette.textPrimary).lineLimit(1)
                                Text(entry.artist).font(.caption).foregroundStyle(palette.textSecondary).lineLimit(1)
                            }
                            Spacer()
                            Text("\(entry.playCount) 次")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accent)
                        }
                        .padding(.vertical, 4)
                    }
                }
            } else if rankTab == 1 {
                let artists = store.topArtists
                if artists.isEmpty {
                    emptyHint("暂无歌手听歌数据")
                } else {
                    ForEach(Array(artists.prefix(20).enumerated()), id: \.offset) { idx, item in
                        HStack {
                            Text("\(idx + 1)")
                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                                .foregroundStyle(idx < 3 ? palette.accent : palette.textTertiary)
                                .frame(width: 24)
                            Text(item.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(palette.textPrimary)
                            Spacer()
                            Text("\(item.playCount) 次 · \(TimeFormatHelper.formatDurationHours(item.listenMs))")
                                .font(.caption)
                                .foregroundStyle(palette.textSecondary)
                        }
                        .padding(.vertical, 6)
                    }
                }
            } else {
                let albums = store.topAlbums
                if albums.isEmpty {
                    emptyHint("暂无专辑听歌数据")
                } else {
                    ForEach(Array(albums.prefix(20).enumerated()), id: \.offset) { idx, item in
                        HStack(spacing: 12) {
                            Text("\(idx + 1)")
                                .font(.system(size: 13, weight: .bold).monospacedDigit())
                                .foregroundStyle(idx < 3 ? palette.accent : palette.textTertiary)
                                .frame(width: 24)
                            MuneArtwork(urlString: item.coverUrl, size: 42, cornerRadius: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.subheadline.weight(.medium)).foregroundStyle(palette.textPrimary).lineLimit(1)
                                Text(item.artist).font(.caption).foregroundStyle(palette.textSecondary).lineLimit(1)
                            }
                            Spacer()
                            Text("\(item.playCount) 次")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.accent)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.surfaceElevated))
    }

    private func bentoCard(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(palette.accent)
                Spacer()
            }
            Text(value)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.surfaceElevated))
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(palette.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
    }
}
