import SwiftUI
#if os(iOS)
import CoreImage
import UIKit
#endif

@MainActor
enum ArtworkColorExtractor {
    private static var cache: [String: Color] = [:]

    static func dominantColor(forCacheKey key: String?, fallback: Color) -> Color {
        guard let key else { return fallback }
        if let cached = cache[key] {
            return cached
        }
        #if os(iOS)
        guard let image = ArtworkCache.shared.image(forKey: key),
              let extracted = extractVibrantColor(from: image) else {
            return fallback
        }
        cache[key] = extracted
        return extracted
        #else
        return fallback
        #endif
    }

    #if os(iOS)
    private static func extractVibrantColor(from image: UIImage) -> Color? {
        guard let cgImage = image.cgImage else { return nil }
        let inputImage = CIImage(cgImage: cgImage)
        let extent = inputImage.extent
        let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: inputImage,
            kCIInputExtentKey: CIVector(cgRect: extent),
        ])
        guard let outputImage = filter?.outputImage else { return nil }

        var bitmap = [UInt8](repeating: 0, count: 4)
        let context = CIContext(options: [.workingColorSpace: kCFNull as Any])
        context.render(
            outputImage,
            toBitmap: &bitmap,
            rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8,
            colorSpace: nil
        )

        let r = CGFloat(bitmap[0]) / 255.0
        let g = CGFloat(bitmap[1]) / 255.0
        let b = CGFloat(bitmap[2]) / 255.0

        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bri: CGFloat = 0
        var alpha: CGFloat = 0
        UIColor(red: r, green: g, blue: b, alpha: 1.0).getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)

        // Lift dark/muted covers so the accent remains crisp and readable on dark glass
        let boostedSat = sat < 0.14 ? 0.08 : min(max(sat * 1.25, 0.52), 0.88)
        let boostedBri = min(max(bri * 1.2, 0.72), 0.96)
        return Color(hue: Double(hue), saturation: Double(boostedSat), brightness: Double(boostedBri))
    }
    #endif
}
