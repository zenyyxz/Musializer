import AVFoundation
import Foundation
#if os(iOS)
import UIKit
#endif

struct ExtractedMetadata: Sendable {
    let title: String
    let artist: String
    let album: String
    let duration: TimeInterval
    let artworkData: Data?
}

enum MetadataExtractor {
    static let supportedExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "flac", "alac", "aiff", "aif", "caf", "m4b", "opus"
    ]

    static func extract(from url: URL) async -> ExtractedMetadata {
        let fallbackTitle = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let asset = AVURLAsset(url: url)

        var title = fallbackTitle.isEmpty ? "Untitled Track" : fallbackTitle
        var artist = "Unknown Artist"
        var album = "Unknown Album"
        var duration: TimeInterval = 0
        var artworkData: Data?

        if let loadedDuration = try? await asset.load(.duration) {
            let seconds = loadedDuration.seconds
            if seconds.isFinite && seconds > 0 {
                duration = seconds
            }
        }

        if let items = try? await asset.load(.commonMetadata) {
            for item in items {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let value = try? await item.load(.stringValue),
                       !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        title = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyArtist:
                    if let value = try? await item.load(.stringValue),
                       !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        artist = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyAlbumName:
                    if let value = try? await item.load(.stringValue),
                       !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        album = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                case .commonKeyArtwork:
                    if artworkData == nil, let data = try? await item.load(.dataValue) {
                        artworkData = data
                    }
                default:
                    break
                }
            }
        }

        return ExtractedMetadata(
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            artworkData: artworkData
        )
    }
}

#if os(iOS)
@MainActor
final class ArtworkCache {
    static let shared = ArtworkCache()

    private let memory = NSCache<NSString, UIImage>()
    private let cacheDirectory: URL

    private init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        cacheDirectory = base.appendingPathComponent("Artwork", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        memory.countLimit = 120
    }

    func save(data: Data, forKey key: String) {
        let url = cacheDirectory.appendingPathComponent("\(key).jpg")
        if let image = UIImage(data: data) {
            memory.setObject(image, forKey: key as NSString)
            if let jpeg = image.jpegData(compressionQuality: 0.8) {
                try? jpeg.write(to: url, options: .atomic)
            }
        }
    }

    func image(forKey key: String?) -> UIImage? {
        guard let key else { return nil }
        if let cached = memory.object(forKey: key as NSString) {
            return cached
        }
        let url = cacheDirectory.appendingPathComponent("\(key).jpg")
        guard let data = try? Data(contentsOf: url),
              let image = UIImage(data: data) else {
            return nil
        }
        memory.setObject(image, forKey: key as NSString)
        return image
    }

    func remove(forKey key: String?) {
        guard let key else { return }
        memory.removeObject(forKey: key as NSString)
        let url = cacheDirectory.appendingPathComponent("\(key).jpg")
        try? FileManager.default.removeItem(at: url)
    }
}
#endif
