import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

public enum ExportFormat: String, CaseIterable, Sendable, Identifiable, Codable {
    case png, jpeg, heic, tiff

    public var id: String { rawValue }

    public var utType: UTType {
        switch self {
        case .png: .png
        case .jpeg: .jpeg
        case .heic: .heic
        case .tiff: .tiff
        }
    }

    public var fileExtension: String {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .heic: "heic"
        case .tiff: "tiff"
        }
    }

    public var title: String {
        switch self {
        case .png: "PNG"
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .tiff: "TIFF"
        }
    }

    public var supportsQuality: Bool { self == .jpeg || self == .heic }

    /// Định dạng ghi được tương ứng với tệp gốc (nil nếu không ghi lại được, ví dụ RAW, GIF, WebP).
    public init?(contentType: UTType?) {
        guard let type = contentType else { return nil }
        if type.conforms(to: .png) { self = .png }
        else if type.conforms(to: .jpeg) { self = .jpeg }
        else if type.conforms(to: .heic) || type.conforms(to: .heif) { self = .heic }
        else if type.conforms(to: .tiff), !type.conforms(to: .rawImage) { self = .tiff }
        else { return nil }
    }
}

/// Metadata của tệp gốc (EXIF, TIFF, GPS, IPTC) để giữ lại khi lưu.
public struct SourceMetadata: @unchecked Sendable {
    let properties: [CFString: Any]

    public static func read(from url: URL) -> SourceMetadata? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(
                  source, CGImageSourceGetPrimaryImageIndex(source), nil
              ) as? [CFString: Any]
        else { return nil }
        return SourceMetadata(properties: properties)
    }

    /// Bỏ toạ độ GPS, giữ các thông tin khác (máy ảnh, ngày chụp…).
    public func removingLocation() -> SourceMetadata {
        var copy = properties
        copy[kCGImagePropertyGPSDictionary] = nil
        return SourceMetadata(properties: copy)
    }
}

public enum ImageExportError: Error, LocalizedError {
    case encodingFailed

    public var errorDescription: String? { "Không mã hóa được ảnh." }
}

public enum ImageExporter {
    public static func data(
        for image: CGImage,
        format: ExportFormat,
        quality: Double = 0.9,
        metadata: SourceMetadata? = nil
    ) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, format.utType.identifier as CFString, 1, nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, options(format: format, quality: quality, metadata: metadata) as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    @concurrent
    public static func encode(
        _ image: CGImage, format: ExportFormat, quality: Double, metadata: SourceMetadata?
    ) async throws -> Data {
        guard let data = data(for: image, format: format, quality: quality, metadata: metadata) else {
            throw ImageExportError.encodingFailed
        }
        return data
    }

    static func options(format: ExportFormat, quality: Double, metadata: SourceMetadata?) -> [CFString: Any] {
        var options: [CFString: Any] = [:]
        if let properties = metadata?.properties {
            for key in [kCGImagePropertyExifDictionary, kCGImagePropertyTIFFDictionary,
                        kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary] {
                if let value = properties[key] { options[key] = value }
            }
        }
        // Ảnh đã được xoay đúng chiều và có thể đã bị cắt: bỏ orientation/kích thước cũ.
        options[kCGImagePropertyOrientation] = 1
        if var tiff = options[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            options[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = options[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = nil
            exif[kCGImagePropertyExifPixelYDimension] = nil
            options[kCGImagePropertyExifDictionary] = exif
        }
        if format.supportsQuality {
            options[kCGImageDestinationLossyCompressionQuality] = quality
        }
        return options
    }
}

/// Ghi đè tệp an toàn: ghi bản mới ra tệp tạm, chuyển bản gốc vào Thùng rác, rồi đặt bản mới vào chỗ cũ.
public enum SafeReplace {
    @concurrent
    public static func replace(_ url: URL, with data: Data) async throws -> TrashedItem {
        let fileManager = FileManager.default
        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).viepreview-\(UUID().uuidString).tmp")
        try data.write(to: temp)
        var trashed: NSURL?
        do {
            try fileManager.trashItem(at: url, resultingItemURL: &trashed)
        } catch {
            try? fileManager.removeItem(at: temp)
            throw error
        }
        do {
            try fileManager.moveItem(at: temp, to: url)
        } catch {
            // Đặt lại bản gốc nếu không thay được.
            if let trashed = trashed as URL? { try? fileManager.moveItem(at: trashed, to: url) }
            try? fileManager.removeItem(at: temp)
            throw error
        }
        return TrashedItem(original: url, trashed: trashed as URL?)
    }

    @concurrent
    public static func write(_ data: Data, to url: URL) async throws {
        try data.write(to: url, options: .atomic)
    }
}

/// Nhận dạng chữ trong ảnh (OCR) bằng Vision, ưu tiên tiếng Việt + tiếng Anh.
public enum TextRecognizer {
    @concurrent
    public static func recognizeText(in image: CGImage) async throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let preferred = supported.filter { $0.lowercased().hasPrefix("vi") } + supported.filter { $0 == "en-US" }
        if !preferred.isEmpty { request.recognitionLanguages = preferred }

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        let observations = request.results ?? []
        // Vision dùng toạ độ chuẩn hóa với y hướng lên: sắp từ trên xuống, trái sang phải.
        return observations
            .sorted { a, b in
                abs(a.boundingBox.midY - b.boundingBox.midY) > 0.01
                    ? a.boundingBox.midY > b.boundingBox.midY
                    : a.boundingBox.minX < b.boundingBox.minX
            }
            .compactMap { $0.topCandidates(1).first?.string }
    }
}
