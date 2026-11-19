import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Reads the text in a copied image with Vision. Local, and run off the main
/// thread by `ClipboardStore`, one image at a time.
enum ImageTextRecognizer {
    /// Images over this many pixels are skipped (a huge screenshot of a wall).
    static let maxPixels = 20_000_000
    /// Longest side Vision sees; bigger images are downscaled to it.
    static let maxSide = 2_000

    /// Whether an image of this size is worth reading, and the size to read it
    /// at. nil means skip.
    static func plan(pixelWidth: Int, pixelHeight: Int) -> (width: Int, height: Int)? {
        guard pixelWidth > 0, pixelHeight > 0, pixelWidth * pixelHeight <= maxPixels else { return nil }
        let longest = max(pixelWidth, pixelHeight)
        guard longest > maxSide else { return (pixelWidth, pixelHeight) }
        let k = Double(maxSide) / Double(longest)
        return (max(1, Int((Double(pixelWidth) * k).rounded())), max(1, Int((Double(pixelHeight) * k).rounded())))
    }

    /// The recognized text (lines joined by newlines), or nil for non-images,
    /// skipped sizes, or no text. Synchronous and slow: call off the main thread.
    static func recognize(imageData: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int,
              plan(pixelWidth: w, pixelHeight: h) != nil else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request]) } catch { return nil }
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
