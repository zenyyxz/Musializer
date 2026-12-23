import SwiftUI
#if os(iOS)
import Photos
import UIKit
#endif

struct LyricCardPosterView: View {
    let track: Track
    let quote: String

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Header
            HStack(spacing: 12) {
                ArtworkView(cacheKey: track.artworkCacheKey, title: track.title, size: 48, cornerRadius: 10)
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

            Spacer(minLength: 10)

            Text("“\(quote)”")
                .font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineSpacing(4)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 10)

            HStack(spacing: 6) {
                Image(systemName: "waveform")
                    .font(.caption2.bold())
                Text("Musializer")
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
            }
            .foregroundStyle(.white.opacity(0.68))
        }
        .padding(26)
        .frame(width: 320, height: 380)
        .background {
            ZStack {
                #if os(iOS)
                if let image = ArtworkCache.shared.image(forKey: track.artworkCacheKey) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 320, height: 380)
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
            .frame(width: 320, height: 380)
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
    let quote: String

    @State private var renderedImage: Image?
    #if os(iOS)
    @State private var renderedUIImage: UIImage?
    #endif
    @State private var saveMessage: String?
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.06, green: 0.06, blue: 0.09).ignoresSafeArea()

                VStack(spacing: 24) {
                    Spacer()

                    LyricCardPosterView(track: track, quote: quote)
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 12)

                    Text("Share this lyric card with friends or save it to Photos.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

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
                        .padding(.horizontal, 32)
                    }

                    if let saveMessage {
                        Label(saveMessage, systemImage: saveMessage.contains("Saved") ? "checkmark.circle.fill" : "exclamationmark.circle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(saveMessage.contains("Saved") ? Color.green : Color.orange)
                            .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }

                    Spacer()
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
            }
            .task {
                renderCard()
            }
        }
        .presentationDetents([.large])
    }

    @MainActor
    private func renderCard() {
        let renderer = ImageRenderer(content: LyricCardPosterView(track: track, quote: quote))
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
