import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum SortKey: String, CaseIterable, Sendable, Identifiable {
    case name, dateModified, dateCreated, size, kind
    public var id: String { rawValue }
}

/// Liệt kê các ảnh mà ImageIO giải mã được trong một thư mục.
public enum FolderScanner {
    static let resourceKeys: [URLResourceKey] = [
        .isRegularFileKey, .contentTypeKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey,
    ]

    /// Các UTI mà ImageIO trên máy này đọc được (JPEG, HEIC, RAW, WebP, AVIF, JXL…).
    public static let supportedTypeIdentifiers: Set<String> = {
        Set(CGImageSourceCopyTypeIdentifiers() as? [String] ?? [])
    }()

    public static func isSupported(_ type: UTType) -> Bool {
        supportedTypeIdentifiers.contains(type.identifier) || type.conforms(to: .rawImage)
    }

    /// Quét thư mục ở luồng nền.
    @concurrent
    public static func scan(folder: URL, includeSubfolders: Bool) async throws -> [ImageFile] {
        try scanSync(folder: folder, includeSubfolders: includeSubfolders)
    }

    public static func scanSync(folder: URL, includeSubfolders: Bool) throws -> [ImageFile] {
        let fileManager = FileManager.default
        let urls: [URL]
        if includeSubfolders {
            guard let enumerator = fileManager.enumerator(
                at: folder,
                includingPropertiesForKeys: resourceKeys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { return [] }
            var collected: [URL] = []
            for case let url as URL in enumerator {
                if Task.isCancelled { break }
                collected.append(url)
            }
            urls = collected
        } else {
            urls = try fileManager.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: resourceKeys,
                options: [.skipsHiddenFiles]
            )
        }
        return urls.compactMap(imageFile(at:))
    }

    /// Trả về `ImageFile` nếu URL là ảnh được hỗ trợ.
    public static func imageFile(at url: URL) -> ImageFile? {
        guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)),
              values.isRegularFile == true,
              let type = values.contentType,
              isSupported(type)
        else { return nil }
        return ImageFile(
            url: url,
            name: url.lastPathComponent,
            fileSize: Int64(values.fileSize ?? 0),
            creationDate: values.creationDate,
            modificationDate: values.contentModificationDate,
            contentType: type
        )
    }

    public static func sorted(_ files: [ImageFile], by key: SortKey, ascending: Bool) -> [ImageFile] {
        files.sorted { a, b in
            let result: ComparisonResult
            switch key {
            case .name: result = a.name.localizedStandardCompare(b.name)
            case .dateModified: result = compare(a.modificationDate, b.modificationDate)
            case .dateCreated: result = compare(a.creationDate, b.creationDate)
            case .size: result = compare(a.fileSize, b.fileSize)
            case .kind: result = a.url.pathExtension.lowercased().compare(b.url.pathExtension.lowercased())
            }
            if result == .orderedSame {
                // Thứ tự phụ luôn theo tên/đường dẫn để kết quả ổn định.
                let byName = a.name.localizedStandardCompare(b.name)
                let tie = byName == .orderedSame ? a.url.path.localizedStandardCompare(b.url.path) : byName
                return tie == .orderedAscending
            }
            return ascending ? result == .orderedAscending : result == .orderedDescending
        }
    }

    private static func compare<T: Comparable>(_ a: T?, _ b: T?) -> ComparisonResult {
        switch (a, b) {
        case let (a?, b?): a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
        case (nil, nil): .orderedSame
        case (nil, _): .orderedAscending
        case (_, nil): .orderedDescending
        }
    }
}
