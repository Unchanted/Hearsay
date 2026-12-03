import CoreImage
import UIKit
import Vision

/// Interprets photos entirely on device with the Vision framework.
///
/// The Foundation Models on-device model only accepts text, so each photo is
/// turned into a short structured description (scene labels, people, light,
/// any visible text) that the narrator can work from.
struct PhotoAnalyzer: Sendable {
    /// Labels Vision emits that are too generic to be useful in a story, or
    /// that describe the medium (painting, illustration) rather than a place.
    private static let ignoredLabels: Set<String> = [
        "structure", "material", "textile", "liquid", "art", "pattern", "document",
        "conveyance", "consumer_electronics", "container", "machine", "tool", "equipment",
        "painting", "illustrations", "drawing", "screenshot", "graphic", "abstract",
    ]

    func analyze(_ image: UIImage) async -> PhotoInsight {
        guard let cgImage = image.normalizedCGImage() else { return .empty }

        async let labels = classify(cgImage)
        async let text = recognizeText(cgImage)
        async let faces = countFaces(cgImage)
        let (brightness, warmth) = Self.colorStats(cgImage)

        return PhotoInsight(
            labels: await labels,
            recognizedText: await text,
            faceCount: await faces,
            brightness: brightness,
            warmth: warmth
        )
    }

    private func classify(_ image: CGImage) async -> [String] {
        do {
            let observations = try await ClassifyImageRequest().perform(on: image)
            return observations
                .filter { $0.confidence > 0.2 }
                .sorted { $0.confidence > $1.confidence }
                .map(\.identifier)
                .filter { !Self.ignoredLabels.contains($0) }
                .prefix(6)
                .map { $0.replacingOccurrences(of: "_", with: " ") }
        } catch {
            return []
        }
    }

    private func recognizeText(_ image: CGImage) async -> [String] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .fast
        do {
            let observations = try await request.perform(on: image)
            return observations
                .compactMap { $0.topCandidates(1).first?.string }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { $0.count >= 3 && $0.count <= 40 }
                .prefix(4)
                .map { $0 }
        } catch {
            return []
        }
    }

    private func countFaces(_ image: CGImage) async -> Int {
        (try? await DetectFaceRectanglesRequest().perform(on: image).count) ?? 0
    }

    /// Average brightness and warmth from a single averaged pixel.
    private static func colorStats(_ image: CGImage) -> (Double, Double) {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: input,
            kCIInputExtentKey: CIVector(cgRect: input.extent),
        ]), let output = filter.outputImage else { return (0.5, 0) }

        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(
            output, toBitmap: &pixel, rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
            format: .RGBA8, colorSpace: nil
        )
        let r = Double(pixel[0]) / 255, g = Double(pixel[1]) / 255, b = Double(pixel[2]) / 255
        let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
        return (luminance, r - b)
    }
}

extension UIImage {
    /// A CGImage with orientation baked in, so Vision sees the photo upright.
    func normalizedCGImage() -> CGImage? {
        if imageOrientation == .up, let cgImage { return cgImage }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format)
            .image { _ in draw(in: CGRect(origin: .zero, size: size)) }
            .cgImage
    }

    /// Downscales so the longest side is at most `maxDimension` points.
    func downscaled(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }
        let scale = maxDimension / longest
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
