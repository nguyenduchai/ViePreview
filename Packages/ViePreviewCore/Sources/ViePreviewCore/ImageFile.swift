import Foundation
import UniformTypeIdentifiers

/// Một tệp ảnh trong thư mục đang duyệt.
public struct ImageFile: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let fileSize: Int64
    public let creationDate: Date?
    public let modificationDate: Date?
    public let contentType: UTType?

    public init(
        url: URL,
        name: String? = nil,
        fileSize: Int64 = 0,
        creationDate: Date? = nil,
        modificationDate: Date? = nil,
        contentType: UTType? = nil
    ) {
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.fileSize = fileSize
        self.creationDate = creationDate
        self.modificationDate = modificationDate
        self.contentType = contentType
    }

    public var id: URL { url }

    /// Khóa cache, đổi khi tệp bị sửa (thời gian sửa hoặc dung lượng khác đi).
    public var cacheKey: String {
        "\(url.path)|\(modificationDate?.timeIntervalSinceReferenceDate ?? 0)|\(fileSize)"
    }
}
