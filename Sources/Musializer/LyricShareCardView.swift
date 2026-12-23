import SwiftUI
#if os(iOS)
import UIKit
#endif

struct LyricCardPosterView: View {
    let track: Track
    let quote: String

    var body: some View {
        ZStack {
            // Background
            Group {
                #if os(iOS)
                if let image = ArtworkCache.shared.image(forKey: track.artworkCacheKey) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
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
            }
            .overlay(
                LinearGradient(
                    colors: [.black.opacity(0.25), .black.opacity(0.62)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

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
                    Spacer()
                }

                Spacer(minLength: 10)

                Text("“\(quote)”")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineSpacing(4)
                    .minimumScaleFactor(0.65)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 10)

                HStack {
                    Image(systemName: "waveform")
                        .font(.caption2.bold())
                    Text("Musializer")
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                }
                .foregroundStyle(.white.opacity(0.65))
            }
            .padding(24)
        }
        .frame(width: 320, height: 380)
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
    @State private var savedBanner = false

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
                        ShareLink(
                            item: renderedImage,
                            preview: SharePreview("\(track.title) — \(track.artist)", image: renderedImage)
                        ) {
                            Label("Share Lyric Card", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .padding(.horizontal, 32)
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
            renderedImage = Image(uiImage: uiImage)
        }
        #endif
    }
}
