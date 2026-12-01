import CoreGraphics
import Foundation
import ImageIO

/// Thông tin ảnh đọc từ header/EXIF/GPS.
public struct ImageMetadata: Sendable, Equatable {
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var orientation: Int = 1
    public var dpi: Double?
    public var colorModel: String?
    public var colorProfile: String?
    public var bitDepth: Int?
    public var hasAlpha = false

    public var cameraMake: String?
    public var cameraModel: String?
    public var lensModel: String?
    public var software: String?
    public var dateTaken: Date?
    public var iso: Int?
    public var exposureTime: Double?
    public var fNumber: Double?
    public var focalLength: Double?
    public var focalLength35mm: Int?
    public var exposureBias: Double?
    public var flashFired: Bool?

    public var latitude: Double?
    public var longitude: Double?
    public var altitude: Double?

    public init() {}

    /// Kích thước hiển thị (đã đổi chiều nếu ảnh xoay 90°).
    public var orientedSize: CGSize? {
        guard let w = pixelWidth, let h = pixelHeight else { return nil }
        return (5...8).contains(orientation) ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    public var hasCameraInfo: Bool {
        cameraModel != nil || lensModel != nil || iso != nil || exposureTime != nil || fNumber != nil
    }

    public var hasLocation: Bool { latitude != nil && longitude != nil }

    public static func read(from url: URL) -> ImageMetadata? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(
                  source, CGImageSourceGetPrimaryImageIndex(source), nil
              ) as? [CFString: Any]
        else { return nil }
        return ImageMetadata(properties: properties)
    }

    @concurrent
    public static func load(from url: URL) async -> ImageMetadata? {
        read(from: url)
    }

    public init(properties p: [CFString: Any]) {
        pixelWidth = p[kCGImagePropertyPixelWidth] as? Int
        pixelHeight = p[kCGImagePropertyPixelHeight] as? Int
        orientation = p[kCGImagePropertyOrientation] as? Int ?? 1
        dpi = p[kCGImagePropertyDPIWidth] as? Double
        colorModel = p[kCGImagePropertyColorModel] as? String
        colorProfile = p[kCGImagePropertyProfileName] as? String
        bitDepth = p[kCGImagePropertyDepth] as? Int
        hasAlpha = p[kCGImagePropertyHasAlpha] as? Bool ?? false

        let tiff = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let exifAux = p[kCGImagePropertyExifAuxDictionary] as? [CFString: Any] ?? [:]
        let gps = p[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]

        cameraMake = Self.clean(tiff[kCGImagePropertyTIFFMake] as? String)
        cameraModel = Self.clean(tiff[kCGImagePropertyTIFFModel] as? String)
        software = Self.clean(tiff[kCGImagePropertyTIFFSoftware] as? String)
        lensModel = Self.clean(exif[kCGImagePropertyExifLensModel] as? String)
            ?? Self.clean(exifAux[kCGImagePropertyExifAuxLensModel] as? String)

        iso = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first
        exposureTime = exif[kCGImagePropertyExifExposureTime] as? Double
        fNumber = exif[kCGImagePropertyExifFNumber] as? Double
        focalLength = exif[kCGImagePropertyExifFocalLength] as? Double
        focalLength35mm = exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? Int
        exposureBias = exif[kCGImagePropertyExifExposureBiasValue] as? Double
        if let flash = exif[kCGImagePropertyExifFlash] as? Int { flashFired = flash & 1 == 1 }

        if let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String
            ?? tiff[kCGImagePropertyTIFFDateTime] as? String {
            dateTaken = Self.parseExifDate(raw, offset: exif[kCGImagePropertyExifOffsetTimeOriginal] as? String)
        }

        if var lat = gps[kCGImagePropertyGPSLatitude] as? Double,
           var lon = gps[kCGImagePropertyGPSLongitude] as? Double {
            if (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased() == "S" { lat = -lat }
            if (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased() == "W" { lon = -lon }
            latitude = lat
            longitude = lon
        }
        if var alt = gps[kCGImagePropertyGPSAltitude] as? Double {
            if (gps[kCGImagePropertyGPSAltitudeRef] as? Int) == 1 { alt = -alt }
            altitude = alt
        }
    }

    static func parseExifDate(_ string: String, offset: String?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let offset, let zone = Self.timeZone(fromOffset: offset) {
            formatter.timeZone = zone
        }
        return formatter.date(from: string.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// "+07:00" → TimeZone(+7h)
    static func timeZone(fromOffset offset: String) -> TimeZone? {
        let parts = offset.dropFirst().split(separator: ":")
        guard let sign = offset.first, sign == "+" || sign == "-",
              let hours = parts.first.flatMap({ Int($0) })
        else { return nil }
        let minutes = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        let seconds = (hours * 3600 + minutes * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: seconds)
    }

    private static func clean(_ string: String?) -> String? {
        guard let trimmed = string?.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)),
              !trimmed.isEmpty
        else { return nil }
        return trimmed
    }
}
