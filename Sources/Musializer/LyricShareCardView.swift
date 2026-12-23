import SwiftUI
#if os(iOS)
import Photos
import UIKit
#endif

struct LyricCardPosterView: View {
    let track: Track
    let lines: [String]

    private var quoteText: String {
        lines.joined(separator: "\n")
    }

    private var fontSize: CGFloat {
        switch lines.count {
        case 0, 1: return 26
        case 2: return 23
        case 3: return 20
        case 4: return 18
        default: return 16
        }
    }

    private var cardHeight: CGFloat {
        switch lines.count {
        case 0, 1, 2: return 360
        case 3, 4: return 390
        default: return 430
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(spacing: 12) {
                ArtworkView(cacheKey: track.artworkCacheKey, title: track.title, size: 46, cornerRadius: 10)
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 4)

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: lines.count > 1 ? 8 : 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    let prefix = index == 0 ? "“" : ""
                    let suffix = index == lines.count - 1 ? "”" : ""
                    Text("\(prefix)\(line)\(suffix)")
                        .font(.system(size: fontSize, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineSpacing(3)
                        .minimumScaleFactor(0.65)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Image(systemName: "waveform")
                    .font(.caption2.bold())
                Text("Musializer")
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
            }
            .foregroundStyle(.white.opacity(0.68))
        }
        .padding(24)
        .frame(width: 320, height: cardHeight)
        .background {
            ZStack {
                #if os(iOS)
                if let image = ArtworkCache.shared.image(forKey: track.artworkCacheKey) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 320, height: cardHeight)
                        .clipped()
                        .blur(radius: 42)
                        .scaleEffect(1.3)
                        .saturation(1.25)
                } else {
                    LinearGradient(
                        colors: [Color(red: 0.24, green: 0.14, blue: 0.34), Color(red: 0.08, green: 0.06, blue: 0.12)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                #else
                LinearGradient(
                    colors: [Color(red: 0.24, green: 0.14, blue: 0.34), Color(red: 0.08, green: 0.06, blue: 0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                #endif

                LinearGradient(
                    colors: [.black.opacity(0.25), .black.opacity(0.65)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: 320, height: cardHeight)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        )
    }
}

struct LyricShareCardSheet: View {
    @Environment(\.dismiss) private var dismiss
    let track: Track
    let allLines: [LyricLine]
    let initialLine: LyricLine

    @State private var selectedIDs: Set<UUID>
    @State private var showLinePicker = false
    @State private var renderedImage: Image?
    #if os(iOS)
    @State private var renderedUIImage: UIImage?
    #endif
    @State private var saveMessage: String?
    @State private var isSaving = false

    private let maxLines = 6

    init(track: Track, allLines: [LyricLine], initialLine: LyricLine) {
        self.track = track
        let filtered = allLines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        self.allLines = filtered.isEmpty ? [initialLine] : filtered
        self.initialLine = initialLine
        self._selectedIDs = State(initialValue: [initialLine.id])
    }

    private var selectedLines: [LyricLine] {
        let chosen = allLines.filter { selectedIDs.contains($0.id) }
        return chosen.isEmpty ? [initialLine] : chosen
    }

    private var selectedTexts: [String] {
        selectedLines.map(\.text)
    }

    private var canAddPrevious: Bool {
        guard selectedIDs.count < maxLines,
              let firstIdx = allLines.firstIndex(where: { selectedIDs.contains($0.id) }) else {
            return false
        }
        return firstIdx > 0
    }

    private var canAddNext: Bool {
        guard selectedIDs.count < maxLines,
              let lastIdx = allLines.lastIndex(where: { selectedIDs.contains($0.id) }) else {
            return false
        }
        return lastIdx + 1 < allLines.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.06, green: 0.06, blue: 0.09).ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        LyricCardPosterView(track: track, lines: selectedTexts)
                            .shadow(color: .black.opacity(0.5), radius: 24, y: 12)
                            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: selectedIDs)
                            .padding(.top, 8)

                        // Multi-line controls
                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                Button {
                                    addPreviousLine()
                                } label: {
                                    Label("Add Above", systemImage: "plus")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(canAddPrevious ? .white : .white.opacity(0.35))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(.white.opacity(canAddPrevious ? 0.14 : 0.06), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(!canAddPrevious)

                                Button {
                                    addNextLine()
                                } label: {
                                    Label("Add Below", systemImage: "plus")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(canAddNext ? .white : .white.opacity(0.35))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(.white.opacity(canAddNext ? 0.14 : 0.06), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .disabled(!canAddNext)

                                Button {
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                        showLinePicker.toggle()
                                    }
                                } label: {
                                    Label("Lines (\(selectedLines.count)/\(maxLines))", systemImage: "checklist")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(showLinePicker ? .black : .white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(showLinePicker ? .white : .white.opacity(0.14), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }

                            if showLinePicker {
                                VStack(spacing: 4) {
                                    ForEach(allLines) { line in
                                        let isSelected = selectedIDs.contains(line.id)
                                        let isDisabled = !isSelected && selectedIDs.count >= maxLines
                                        Button {
                                            toggleLine(line)
                                        } label: {
                                            HStack(spacing: 10) {
                                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                                    .foregroundStyle(isSelected ? Color.musicAccent : .white.opacity(0.35))
                                                    .font(.subheadline)
                                                Text(line.text)
                                                    .font(.subheadline)
                                                    .foregroundStyle(isSelected ? .white : .white.opacity(isDisabled ? 0.28 : 0.65))
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                Spacer()
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(
                                                isSelected ? Color.white.opacity(0.10) : Color.clear,
                                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(isDisabled)
                                    }
                                }
                                .padding(10)
                                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .padding(.horizontal, 24)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }
                        }

                        if let renderedImage {
                            VStack(spacing: 10) {
                                #if os(iOS)
                                Button {
                                    saveToPhotos()
                                } label: {
                                    Label(isSaving ? "Saving…" : "Save to Photos", systemImage: "square.and.arrow.down")
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.black)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .disabled(isSaving)
                                #endif

                                ShareLink(
                                    item: renderedImage,
                                    preview: SharePreview("\(track.title) — \(track.artist)", image: renderedImage)
                                ) {
                                    Label("Share Lyric Card", systemImage: "square.and.arrow.up")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 14)
                                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                            }
                            .padding(.horizontal, 24)
                        }

                        if let saveMessage {
                            Label(saveMessage, systemImage: saveMessage.contains("Saved") ? "checkmark.circle.fill" : "exclamationmark.circle")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(saveMessage.contains("Saved") ? Color.green : Color.orange)
                                .transition(.opacity.combined(with: .scale(scale: 0.94)))
                        }
                    }
                    .padding(.bottom, 24)
                }
            }
            .navigationTitle("Lyric Card")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(.white)
                }
                if selectedIDs.count > 1 {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Reset") {
                            selectedIDs = [initialLine.id]
                            renderCard()
                        }
                        .foregroundStyle(.white.opacity(0.8))
                    }
                }
            }
            .task {
                renderCard()
            }
            .onChange(of: selectedIDs) { _, _ in
                saveMessage = nil
                renderCard()
            }
        }
        .presentationDetents([.large])
    }

    private func addPreviousLine() {
        guard selectedIDs.count < maxLines,
              let firstIdx = allLines.firstIndex(where: { selectedIDs.contains($0.id) }),
              firstIdx > 0 else { return }
        selectedIDs.insert(allLines[firstIdx - 1].id)
    }

    private func addNextLine() {
        guard selectedIDs.count < maxLines,
              let lastIdx = allLines.lastIndex(where: { selectedIDs.contains($0.id) }),
              lastIdx + 1 < allLines.count else { return }
        selectedIDs.insert(allLines[lastIdx + 1].id)
    }

    private func toggleLine(_ line: LyricLine) {
        if selectedIDs.contains(line.id) {
            if selectedIDs.count > 1 {
                selectedIDs.remove(line.id)
            }
        } else if selectedIDs.count < maxLines {
            selectedIDs.insert(line.id)
        }
    }

    @MainActor
    private func renderCard() {
        let renderer = ImageRenderer(content: LyricCardPosterView(track: track, lines: selectedTexts))
        renderer.scale = 3.0
        #if os(iOS)
        if let uiImage = renderer.uiImage {
            renderedUIImage = uiImage
            renderedImage = Image(uiImage: uiImage)
        }
        #endif
    }

    #if os(iOS)
    private func saveToPhotos() {
        guard let image = renderedUIImage, !isSaving else { return }
        isSaving = true
        saveMessage = nil

        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                await MainActor.run {
                    isSaving = false
                    withAnimation { saveMessage = "Allow Photos access in Settings to save." }
                }
                return
            }

            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
                await MainActor.run {
                    isSaving = false
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation { saveMessage = "Saved to Photos" }
                }
            } catch {
                await MainActor.run {
                    isSaving = false
                    withAnimation { saveMessage = "Could not save image." }
                }
            }
        }
    }
    #endif
}
