import SwiftUI
import UniformTypeIdentifiers

struct LyricLine: Identifiable, Hashable, Sendable {
    let id = UUID()
    let time: TimeInterval?
    let text: String
}

enum LyricsParser {
    static func parse(_ raw: String) -> (lines: [LyricLine], isSynced: Bool) {
        let rows = raw.components(separatedBy: .newlines)
        var synced: [LyricLine] = []
        var plain: [LyricLine] = []

        for row in rows {
            let trimmed = row.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                plain.append(LyricLine(time: nil, text: ""))
                continue
            }

            if let parsed = parseLRCLine(trimmed) {
                synced.append(parsed)
            } else {
                plain.append(LyricLine(time: nil, text: trimmed))
            }
        }

        if !synced.isEmpty {
            let sorted = synced.sorted { ($0.time ?? 0) < ($1.time ?? 0) }
            return (sorted, true)
        }
        return (plain, false)
    }

    /// Parses lines like `[01:23.45] Hello world` or `[01:23] Hello world`
    private static func parseLRCLine(_ line: String) -> LyricLine? {
        guard line.hasPrefix("["), let closeIdx = line.firstIndex(of: "]") else {
            return nil
        }
        let stamp = String(line[line.index(after: line.startIndex)..<closeIdx])
        let parts = stamp.split(separator: ":")
        guard parts.count == 2,
              let minutes = Double(parts[0]),
              let seconds = Double(parts[1]) else {
            return nil
        }
        let time = minutes * 60 + seconds
        let textStart = line.index(after: closeIdx)
        let text = String(line[textStart...]).trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return LyricLine(time: time, text: text)
    }
}

/// Transparent inline lyrics surface rendered directly inside the full-screen Now Playing UI.
struct InlineLyricsView: View {
    @Bindable var player: AudioPlayerService
    @Bindable var library: LibraryStore
    let track: Track
    var autoFetchOnline: Bool = true

    @State private var rawLyrics: String = ""
    @State private var lines: [LyricLine] = []
    @State private var isSynced: Bool = false
    @State private var lyricsSource: LyricsSource?
    @State private var isLoading: Bool = true
    @State private var isEditing: Bool = false
    @State private var draftLyrics: String = ""
    @State private var showImporter: Bool = false
    @State private var shareCardLine: LyricLine?

    private var activeLineID: UUID? {
        guard isSynced, !lines.isEmpty else { return nil }
        let current = player.currentTime
        var active: LyricLine?
        for line in lines {
            if let t = line.time, t <= current + 0.15 {
                active = line
            } else {
                break
            }
        }
        return active?.id
    }

    var body: some View {
        VStack(spacing: 0) {
            // Subtle status/action row
            HStack(spacing: 8) {
                if let source = lyricsSource, !isEditing {
                    HStack(spacing: 5) {
                        Image(systemName: source == .online ? "cloud.fill" : (source == .embedded ? "waveform" : "internaldrive.fill"))
                            .font(.caption2)
                        Text("\(source.rawValue)\(isSynced ? " • Synced" : "")")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.white.opacity(0.14), in: Capsule())
                }

                Spacer()

                if isEditing {
                    Button("Cancel") {
                        withAnimation(.easeInOut(duration: 0.2)) { isEditing = false }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.75))

                    Button("Save") {
                        applyAndSave(draftLyrics)
                        withAnimation(.easeInOut(duration: 0.2)) { isEditing = false }
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Color.musicAccent, in: Capsule())
                } else {
                    Menu {
                        if !lines.isEmpty {
                            Button {
                                if let active = lines.first(where: { $0.id == activeLineID && !$0.text.isEmpty }) ?? lines.first(where: { !$0.text.isEmpty }) {
                                    shareCardLine = active
                                }
                            } label: {
                                Label("Create Lyric Card", systemImage: "quote.bubble")
                            }
                            Divider()
                        }
                        Button {
                            Task { await fetchLyrics(forceOnline: true) }
                        } label: {
                            Label("Refetch Online", systemImage: "arrow.clockwise.icloud")
                        }
                        Button {
                            draftLyrics = rawLyrics
                            withAnimation(.easeInOut(duration: 0.2)) { isEditing = true }
                        } label: {
                            Label(rawLyrics.isEmpty ? "Paste Lyrics" : "Edit Lyrics", systemImage: "square.and.pencil")
                        }
                        Button {
                            showImporter = true
                        } label: {
                            Label("Import .lrc / .txt", systemImage: "doc.badge.plus")
                        }
                        if !rawLyrics.isEmpty {
                            Divider()
                            Button(role: .destructive) {
                                applyAndSave("")
                            } label: {
                                Label("Clear Cached Lyrics", systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.12), in: Circle())
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 10)

            // Main lyrics content
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        Spacer()
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.1)
                        Text("Finding lyrics…")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.85))
                        Text("Checking embedded tags, then online")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                        Spacer()
                    }
                } else if isEditing {
                    VStack(spacing: 10) {
                        Text("Paste plain text or time-synced LRC (`[mm:ss.xx] line`)")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .frame(maxWidth: .infinity, alignment: .leading)

                        TextEditor(text: $draftLyrics)
                            .scrollContentBackground(.hidden)
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 8)
                } else if lines.isEmpty {
                    VStack(spacing: 14) {
                        Spacer()
                        Image(systemName: "quote.bubble")
                            .font(.system(size: 46))
                            .foregroundStyle(.white.opacity(0.4))
                        Text("No Lyrics Found")
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                        Text("Checked embedded tags, local `.lrc`/`.txt`, and LRCLIB online.")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)

                        HStack(spacing: 10) {
                            Button {
                                Task { await fetchLyrics(forceOnline: true) }
                            } label: {
                                Label("Retry Online", systemImage: "arrow.clockwise")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(Color.musicAccent, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)

                            Button {
                                draftLyrics = ""
                                withAnimation(.easeInOut(duration: 0.2)) { isEditing = true }
                            } label: {
                                Label("Paste", systemImage: "square.and.pencil")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(.white.opacity(0.16), in: Capsule())
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)

                            Button {
                                showImporter = true
                            } label: {
                                Label("Import", systemImage: "doc.badge.plus")
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(.white.opacity(0.16), in: Capsule())
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 20) {
                                ForEach(lines) { line in
                                    let isActive = isSynced && line.id == activeLineID
                                    if line.text.isEmpty {
                                        Spacer().frame(height: 4)
                                    } else {
                                        Button {
                                            if let time = line.time {
                                                player.seek(to: time)
                                            }
                                        } label: {
                                            Text(line.text)
                                                .font(isSynced ? .title2.weight(isActive ? .bold : .semibold) : .title3.weight(.medium))
                                                .foregroundStyle(isSynced ? (isActive ? .white : .white.opacity(0.36)) : .white.opacity(0.92))
                                                .scaleEffect(isActive ? 1.03 : 1.0, anchor: .leading)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .animation(.easeInOut(duration: 0.25), value: isActive)
                                        }
                                        .buttonStyle(.plain)
                                        .simultaneousGesture(
                                            LongPressGesture(minimumDuration: 0.45)
                                                .onEnded { _ in
                                                    #if os(iOS)
                                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                                    #endif
                                                    shareCardLine = line
                                                }
                                        )
                                        .id(line.id)
                                    }
                                }
                            }
                            .padding(.horizontal, 26)
                            .padding(.vertical, 20)
                        }
                        .mask(
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0.0),
                                    .init(color: .black, location: 0.06),
                                    .init(color: .black, location: 0.92),
                                    .init(color: .clear, location: 1.0),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .onChange(of: activeLineID) { _, newID in
                            if let newID {
                                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                                    proxy.scrollTo(newID, anchor: .center)
                                }
                            }
                        }
                    }
                }
            }
        }
        .task(id: track.id) {
            await fetchLyrics(forceOnline: false)
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.plainText, .text],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                if let text = try? String(contentsOf: url, encoding: .utf8) {
                    applyAndSave(text)
                }
            }
        }
        .sheet(item: $shareCardLine) { line in
            LyricShareCardSheet(track: track, allLines: lines, initialLine: line)
        }
    }

    private func fetchLyrics(forceOnline: Bool) async {
        isLoading = true
        if let result = await library.loadLyrics(for: track, forceOnlineRefresh: forceOnline, allowOnlineFetch: autoFetchOnline) {
            rawLyrics = result.text
            lyricsSource = result.source
            let parsed = LyricsParser.parse(result.text)
            lines = parsed.lines
            isSynced = parsed.isSynced
        } else {
            rawLyrics = ""
            lyricsSource = nil
            lines = []
            isSynced = false
        }
        isLoading = false
    }

    private func applyAndSave(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        rawLyrics = cleaned
        lyricsSource = cleaned.isEmpty ? nil : .manual
        let parsed = LyricsParser.parse(cleaned)
        lines = parsed.lines
        isSynced = parsed.isSynced
        library.updateLyrics(for: track.id, lyrics: cleaned.isEmpty ? nil : cleaned)
    }
}
