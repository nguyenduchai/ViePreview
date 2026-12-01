import CoreGraphics
import Foundation
import ImageIO

/// Giải mã ảnh bằng ImageIO. Mọi kết quả đều đã xoay đúng theo EXIF orientation.
public enum ImageDecoder {
    private static var sourceOptions: CFDictionary { [kCGImageSourceShouldCache: false] as CFDictionary }

    /// Thumbnail có cạnh dài nhất ≤ `maxPixelSize`.
    /// Ưu tiên thumbnail nhúng sẵn trong tệp (rất nhanh); nếu nó quá nhỏ thì giải mã từ ảnh gốc.
    public static func thumbnail(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        let originalMax = pixelSize(of: source, at: index).map { Int(max($0.width, $0.height)) } ?? maxPixelSize
        let wanted = min(maxPixelSize, originalMax)

        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
        ]
        if let embedded = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary),
           max(embedded.width, embedded.height) * 4 >= wanted * 3 {
            return embedded
        }
        options[kCGImageSourceCreateThumbnailFromImageIfAbsent] = nil
        options[kCGImageSourceCreateThumbnailFromImageAlways] = true
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
    }

    /// Ảnh thu nhỏ chính xác (luôn giải mã từ ảnh gốc, không dùng thumbnail nhúng), đã xoay theo orientation.
    public static func resizedImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), options as CFDictionary)
    }

    /// Ảnh đầy đủ độ phân giải, đã xoay theo orientation.
    public static func fullImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        if let size = pixelSize(of: source, at: index) {
            // Dùng API thumbnail với kích thước = ảnh gốc để ImageIO tự áp dụng orientation.
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(max(size.width, size.height)),
                kCGImageSourceShouldCacheImmediately: true,
            ]
            if let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) {
                return image
            }
        }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        return CGImageSourceCreateImageAtIndex(source, index, options)
    }

    /// Kích thước pixel sau khi xoay theo orientation (chỉ đọc header, rất nhanh).
    public static func orientedPixelSize(at url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return nil }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard let size = pixelSize(of: source, at: index) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let orientation = properties?[kCGImagePropertyOrientation] as? Int ?? 1
        return (5...8).contains(orientation) ? CGSize(width: size.height, height: size.width) : size
    }

    @concurrent
    public static func orientedPixelSize(of url: URL) async -> CGSize? {
        orientedPixelSize(at: url)
    }

    private static func pixelSize(of source: CGImageSource, at index: Int) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0
        else { return nil }
        return CGSize(width: width, height: height)
    }
}
