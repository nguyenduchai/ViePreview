import CoreGraphics
import Foundation

/// Histogram RGB + độ sáng, 256 mức mỗi kênh, tính trên bản thu nhỏ của ảnh.
public struct Histogram: Sendable, Equatable {
    public var red: [Int]
    public var green: [Int]
    public var blue: [Int]
    public var luminance: [Int]

    public static func compute(from image: CGImage, maxSide: Int = 256) -> Histogram? {
        let scale = min(1, Double(maxSide) / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale))
        let height = max(1, Int(Double(image.height) * scale))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }

        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        var r = [Int](repeating: 0, count: 256)
        var g = r, b = r, l = r
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i + 3] != 0 {
            let rv = Int(pixels[i]), gv = Int(pixels[i + 1]), bv = Int(pixels[i + 2])
            r[rv] += 1
            g[gv] += 1
            b[bv] += 1
            l[(rv * 2126 + gv * 7152 + bv * 722) / 10000] += 1
        }
        return Histogram(red: r, green: g, blue: b, luminance: l)
    }

    /// Tính histogram cho một tệp, dùng lại thumbnail 256px trong cache.
    @concurrent
    public static func make(for file: ImageFile) async -> Histogram? {
        guard let thumbnail = await ThumbnailProvider.shared.thumbnail(for: file, maxPixelSize: 256) else {
            return nil
        }
        return compute(from: thumbnail)
    }
}
