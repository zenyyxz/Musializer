import SwiftUI
#if os(iOS)
import WidgetKit

private let widgetAccent = Color(red: 0.98, green: 0.24, blue: 0.36)
private let widgetBgTop = Color(red: 0.08, green: 0.07, blue: 0.13)
private let widgetBgBottom = Color(red: 0.03, green: 0.03, blue: 0.06)

private struct SharedWidgetSnapshot: Codable, Sendable {
    var title: String
    var artist: String
    var album: String
    var isPlaying: Bool
    var progress: Double
    var currentTime: TimeInterval
    var duration: TimeInterval
    var totalSongs: Int
    var favoriteCount: Int
    var totalPlays: Int
    var listenedMinutes: Int
    var updatedAt: Date

    static let placeholder = SharedWidgetSnapshot(
        title: "Musializer",
        artist: "Tap to Resume",
        album: "Local Library",
        isPlaying: false,
        progress: 0.38,
        currentTime: 86,
        duration: 224,
        totalSongs: 0,
        favoriteCount: 0,
        totalPlays: 0,
        listenedMinutes: 0,
        updatedAt: Date()
    )
}

private enum SnapshotReader {
    static let appGroupID = "group.com.zendx.Musializer"
    static let key = "musializer.widget.snapshot"

    static func load() -> SharedWidgetSnapshot {
        let store = UserDefaults(suiteName: appGroupID) ?? .standard
        guard let data = store.data(forKey: key),
              let decoded = try? JSONDecoder().decode(SharedWidgetSnapshot.self, from: data) else {
            return .placeholder
        }
        return decoded
    }
}

private struct MusializerEntry: TimelineEntry {
    let date: Date
    let snapshot: SharedWidgetSnapshot
}

private struct MusializerProvider: TimelineProvider {
    func placeholder(in context: Context) -> MusializerEntry {
        MusializerEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (MusializerEntry) -> Void) {
        completion(MusializerEntry(date: Date(), snapshot: SnapshotReader.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MusializerEntry>) -> Void) {
        let entry = MusializerEntry(date: Date(), snapshot: SnapshotReader.load())
        let nextUpdate = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date().addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(nextUpdate)))
    }
}

// MARK: - Shared Branding Mark

private struct WaveformMark: View {
    var height: CGFloat = 18
    var color: Color = .white
    private let heights: [CGFloat] = [0.42, 0.72, 1.0, 0.65, 0.85, 0.50]

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(0..<heights.count, id: \.self) { i in
                Capsule()
                    .fill(color)
                    .frame(width: 2.6, height: max(4, height * heights[i]))
            }
        }
        .frame(height: height)
    }
}

private struct WidgetBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [widgetBgTop, widgetBgBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [widgetAccent.opacity(0.28), .clear],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 150
            )
        }
    }
}

// MARK: - 1. Now Playing Widget (Small & Medium)

private struct NowPlayingWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MusializerEntry

    var body: some View {
        switch family {
        case .systemSmall:
            smallBody
        case .systemMedium:
            mediumBody
        default:
            smallBody
        }
    }

    private var smallBody: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(widgetAccent.opacity(0.22))
                        .frame(width: 38, height: 38)
                    WaveformMark(height: 18, color: .white)
                }
                Spacer()
                Image(systemName: entry.snapshot.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(widgetAccent)
            }

            Spacer(minLength: 8)

            Text(entry.snapshot.title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)

            Text(entry.snapshot.artist)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.68))
                .lineLimit(1)
                .padding(.top, 2)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.18))
                        .frame(height: 3.5)
                    Capsule()
                        .fill(widgetAccent)
                        .frame(width: geo.size.width * max(entry.snapshot.progress, 0.04), height: 3.5)
                }
            }
            .frame(height: 3.5)
            .padding(.top, 8)
        }
        .padding(14)
        .containerBackground(for: .widget) { WidgetBackdrop() }
        .widgetURL(URL(string: "musializer://nowplaying"))
    }

    private var mediumBody: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [widgetAccent.opacity(0.55), Color(red: 0.24, green: 0.12, blue: 0.36)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 96, height: 96)
                WaveformMark(height: 40, color: .white)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(widgetAccent)
                        .frame(width: 6, height: 6)
                    Text(entry.snapshot.isPlaying ? "NOW PLAYING" : "LAST PLAYED")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer()
                }

                Text(entry.snapshot.title)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(entry.snapshot.artist)
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)

                Spacer(minLength: 4)

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(.white.opacity(0.18))
                            .frame(height: 4)
                        Capsule()
                            .fill(widgetAccent)
                            .frame(width: geo.size.width * max(entry.snapshot.progress, 0.04), height: 4)
                    }
                }
                .frame(height: 4)

                HStack {
                    Text(entry.snapshot.album)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: entry.snapshot.isPlaying ? "pause.fill" : "play.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(widgetAccent)
                }
                .padding(.top, 2)
            }
        }
        .padding(16)
        .containerBackground(for: .widget) { WidgetBackdrop() }
        .widgetURL(URL(string: "musializer://nowplaying"))
    }
}

struct MusializerNowPlayingWidget: Widget {
    let kind: String = "MusializerNowPlayingWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MusializerProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Now Playing")
        .description("Resume your last played song right from your Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: - 2. Quick Actions Widget (Medium)

private struct QuickActionsWidgetView: View {
    let entry: MusializerEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                WaveformMark(height: 14, color: widgetAccent)
                Text("Musializer")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                if entry.snapshot.totalSongs > 0 {
                    Text("\(entry.snapshot.totalSongs) songs")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                }
            }

            HStack(spacing: 10) {
                shortcutTile(title: "Shuffle", icon: "shuffle", url: "musializer://shuffle", tint: widgetAccent)
                shortcutTile(title: "Favorites", icon: "heart.fill", url: "musializer://favorites", tint: .pink)
                shortcutTile(title: "Library", icon: "square.stack.fill", url: "musializer://library", tint: .indigo)
                shortcutTile(title: "Resume", icon: "play.fill", url: "musializer://nowplaying", tint: .white)
            }
        }
        .padding(14)
        .containerBackground(for: .widget) { WidgetBackdrop() }
    }

    private func shortcutTile(title: String, icon: String, url: String, tint: Color) -> some View {
        Link(destination: URL(string: url)!) {
            VStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

struct MusializerQuickActionsWidget: Widget {
    let kind: String = "MusializerQuickActionsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MusializerProvider()) { entry in
            QuickActionsWidgetView(entry: entry)
        }
        .configurationDisplayName("Quick Actions")
        .description("Jump straight to Shuffle, Favorites, Library, or Resume.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - 3. Lock Screen Widget (Circular & Rectangular)

private struct LockScreenWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MusializerEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                WaveformMark(height: 18, color: .white)
            }
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(URL(string: "musializer://nowplaying"))

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: entry.snapshot.isPlaying ? "waveform" : "music.note")
                        .font(.caption2.bold())
                    Text("Musializer")
                        .font(.caption2.weight(.bold))
                }
                .foregroundStyle(.secondary)

                Text(entry.snapshot.title)
                    .font(.headline.weight(.bold))
                    .lineLimit(1)

                Text(entry.snapshot.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(URL(string: "musializer://nowplaying"))

        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "waveform")
            }
            .containerBackground(for: .widget) { Color.clear }
        }
    }
}

struct MusializerLockScreenWidget: Widget {
    let kind: String = "MusializerLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MusializerProvider()) { entry in
            LockScreenWidgetView(entry: entry)
        }
        .configurationDisplayName("Musializer")
        .description("Quickly launch and resume Musializer from your Lock Screen.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

@main
struct MusializerWidgetBundle: WidgetBundle {
    var body: some Widget {
        MusializerNowPlayingWidget()
        MusializerQuickActionsWidget()
        MusializerLockScreenWidget()
    }
}
#endif
