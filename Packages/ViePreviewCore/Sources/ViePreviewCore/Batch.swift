import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Tùy chọn xuất

public enum ResizeMode: Codable, Sendable, Hashable {
    case none
    case longEdge(Int)
    case width(Int)
    case height(Int)
    case percent(Int)

    /// Cạnh dài mục tiêu (pixel) cho ảnh có kích thước `size`; nil = giữ nguyên. Không bao giờ phóng to.
    public func targetLongEdge(for size: CGSize) -> Int? {
        let long = max(size.width, size.height)
        guard long > 0 else { return nil }
        let target: CGFloat
        switch self {
        case .none: return nil
        case let .longEdge(n): target = CGFloat(n)
        case let .width(w): target = long * CGFloat(w) / max(size.width, 1)
        case let .height(h): target = long * CGFloat(h) / max(size.height, 1)
        case let .percent(p): target = long * CGFloat(p) / 100
        }
        let rounded = max(Int(target.rounded()), 1)
        return rounded >= Int(long) ? nil : rounded
    }
}

public enum OutputFormat: Codable, Sendable, Hashable {
    case original
    case format(ExportFormat)

    /// Định dạng thực tế: "giữ gốc" với RAW thì ra JPEG, với GIF/WebP… thì ra PNG.
    public func resolve(for type: UTType?) -> ExportFormat {
        switch self {
        case let .format(format): return format
        case .original:
            if let format = ExportFormat(contentType: type) { return format }
            return type?.conforms(to: .rawImage) == true ? .jpeg : .png
        }
    }
}

public enum MetadataPolicy: String, Codable, Sendable, CaseIterable, Identifiable {
    case keep, removeLocation, removeAll
    public var id: String { rawValue }
}

public enum WatermarkPosition: String, Codable, Sendable, CaseIterable, Identifiable {
    case bottomRight, bottomLeft, topRight, topLeft, center
    public var id: String { rawValue }
}

public struct Watermark: Codable, Sendable, Hashable {
    public var text: String
    public var position: WatermarkPosition
    public var opacity: Double
    /// Cỡ chữ theo tỉ lệ cạnh ngắn của ảnh.
    public var relativeSize: Double

    public init(text: String, position: WatermarkPosition = .bottomRight, opacity: Double = 0.6, relativeSize: Double = 0.035) {
        self.text = text
        self.position = position
        self.opacity = opacity
        self.relativeSize = relativeSize
    }
}

public struct ExportOptions: Codable, Sendable, Hashable {
    public var resize: ResizeMode
    public var format: OutputFormat
    public var quality: Double
    public var metadata: MetadataPolicy
    public var watermark: Watermark?
    /// Mẫu tên tệp xuất (không gồm phần mở rộng), xem `RenameTemplate`.
    public var nameTemplate: String

    public init(
        resize: ResizeMode = .none,
        format: OutputFormat = .original,
        quality: Double = 0.85,
        metadata: MetadataPolicy = .keep,
        watermark: Watermark? = nil,
        nameTemplate: String = "{ten}"
    ) {
        self.resize = resize
        self.format = format
        self.quality = quality
        self.metadata = metadata
        self.watermark = watermark
        self.nameTemplate = nameTemplate
    }
}

public struct ExportPreset: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var options: ExportOptions
    public var isBuiltIn: Bool

    public init(id: UUID = UUID(), name: String, options: ExportOptions, isBuiltIn: Bool = false) {
        self.id = id
        self.name = name
        self.options = options
        self.isBuiltIn = isBuiltIn
    }

    public static let builtIns: [ExportPreset] = [
        ExportPreset(
            id: UUID(uuidString: "6F1D2A10-0000-4000-8000-000000000001")!,
            name: "Web · cạnh dài 1600px · JPEG 80%",
            options: ExportOptions(resize: .longEdge(1600), format: .format(.jpeg), quality: 0.8, metadata: .removeLocation),
            isBuiltIn: true
        ),
        ExportPreset(
            id: UUID(uuidString: "6F1D2A10-0000-4000-8000-000000000002")!,
            name: "Gửi nhanh · 1080px · JPEG 75%",
            options: ExportOptions(resize: .longEdge(1080), format: .format(.jpeg), quality: 0.75, metadata: .removeAll),
            isBuiltIn: true
        ),
        ExportPreset(
            id: UUID(uuidString: "6F1D2A10-0000-4000-8000-000000000003")!,
            name: "Giữ cỡ · HEIC 85% (tiết kiệm dung lượng)",
            options: ExportOptions(format: .format(.heic), quality: 0.85),
            isBuiltIn: true
        ),
        ExportPreset(
            id: UUID(uuidString: "6F1D2A10-0000-4000-8000-000000000004")!,
            name: "PNG · xóa toàn bộ metadata",
            options: ExportOptions(format: .format(.png), metadata: .removeAll),
            isBuiltIn: true
        ),
    ]
}

/// Lưu preset của người dùng trong UserDefaults (preset có sẵn luôn đứng đầu).
public enum ExportPresetLibrary {
    static let key = "exportPresets.user"

    public static func load(defaults: UserDefaults = .standard) -> [ExportPreset] {
        ExportPreset.builtIns + userPresets(defaults: defaults)
    }

    public static func userPresets(defaults: UserDefaults = .standard) -> [ExportPreset] {
        guard let data = defaults.data(forKey: key),
              let presets = try? JSONDecoder().decode([ExportPreset].self, from: data)
        else { return [] }
        return presets
    }

    public static func saveUserPresets(_ presets: [ExportPreset], defaults: UserDefaults = .standard) {
        let custom = presets.filter { !$0.isBuiltIn }
        if let data = try? JSONEncoder().encode(custom) {
            defaults.set(data, forKey: key)
        }
    }
}

// MARK: - Mẫu tên tệp

public struct NameContext: Sendable {
    public var originalName: String
    public var index: Int
    public var date: Date?
    public var pixelSize: CGSize?

    public init(originalName: String, index: Int, date: Date? = nil, pixelSize: CGSize? = nil) {
        self.originalName = originalName
        self.index = index
        self.date = date
        self.pixelSize = pixelSize
    }
}

/// Mẫu tên: {ten} tên gốc · {so} số thứ tự · {so:3} số đệm 3 chữ số · {ngay} ngày chụp · {gio} giờ chụp · {rong} {cao} kích thước.
public enum RenameTemplate {
    public static let help = "{ten} tên gốc · {so} số thứ tự · {so:3} số có 3 chữ số · {ngay} ngày chụp · {gio} giờ chụp · {rong}, {cao} kích thước (px)"

    public static func render(_ template: String, context: NameContext) -> String {
        let regex = /\{(ten|so|ngay|gio|rong|cao)(?::(\d+))?\}/
        let result = template.replacing(regex) { match -> String in
            let padding = match.2.flatMap { Int($0) } ?? 0
            switch match.1 {
            case "ten":
                return context.originalName
            case "so":
                let digits = String(context.index)
                return digits.count < padding ? String(repeating: "0", count: padding - digits.count) + digits : digits
            case "ngay":
                return context.date.map { format($0, "yyyy-MM-dd") } ?? "khong-ngay"
            case "gio":
                return context.date.map { format($0, "HH-mm-ss") } ?? "khong-gio"
            case "rong":
                return context.pixelSize.map { String(Int($0.width)) } ?? ""
            case "cao":
                return context.pixelSize.map { String(Int($0.height)) } ?? ""
            default:
                return String(match.0)
            }
        }
        return sanitize(result)
    }

    /// Mẫu có cần đọc metadata (ngày chụp, kích thước) không.
    public static func needsMetadata(_ template: String) -> Bool {
        ["{ngay", "{gio", "{rong", "{cao"].contains { template.contains($0) }
    }

    /// Bỏ ký tự không hợp lệ trong tên tệp macOS.
    public static func sanitize(_ name: String) -> String {
        var result = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while result.hasPrefix(".") { result.removeFirst() }
        return result.isEmpty ? "anh" : String(result.prefix(200))
    }

    /// Tên chưa bị dùng trong thư mục (so sánh không phân biệt hoa thường), thêm " (2)", " (3)"… khi trùng.
    static func uniqueURL(in folder: URL, stem: String, ext: String, taken: inout Set<String>, checkDisk: Bool = true) -> URL {
        func name(_ n: Int) -> String {
            let base = n == 1 ? stem : "\(stem) (\(n))"
            return ext.isEmpty ? base : "\(base).\(ext)"
        }
        var n = 1
        while taken.contains(name(n).lowercased())
            || (checkDisk && FileManager.default.fileExists(atPath: folder.appendingPathComponent(name(n)).path)) {
            n += 1
        }
        taken.insert(name(n).lowercased())
        return folder.appendingPathComponent(name(n))
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

// MARK: - Xử lý ảnh

public struct ProcessedImage: Sendable {
    public let data: Data
    public let format: ExportFormat
    public let pixelSize: CGSize
    public let dateTaken: Date?
}

public struct BatchItemResult: Sendable, Identifiable {
    public var id: URL { source }
    public let source: URL
    public let output: URL?
    public let errorMessage: String?
    public let inputBytes: Int64
    public let outputBytes: Int64
}

public struct BatchSummary: Sendable {
    public var results: [BatchItemResult] = []
    public var succeeded: Int { results.filter { $0.output != nil }.count }
    public var failed: Int { results.filter { $0.output == nil }.count }
    public var totalInput: Int64 { results.filter { $0.output != nil }.reduce(0) { $0 + $1.inputBytes } }
    public var totalOutput: Int64 { results.reduce(0) { $0 + $1.outputBytes } }
    public var wasCancelled = false
}

public struct SizeEstimate: Sendable, Equatable {
    public let totalInput: Int64
    public let estimatedOutput: Int64
    public let samplePixelSize: CGSize?
}

public enum BatchError: Error, LocalizedError {
    case unreadable
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .unreadable: "Không đọc được ảnh"
        case .encodingFailed: "Không mã hóa được ảnh"
        }
    }
}

public enum BatchProcessor {
    public static let maxConcurrency = 4

    /// Đọc, đổi cỡ, thêm watermark và mã hóa một ảnh theo tùy chọn (chưa ghi ra đĩa).
    public static func process(url: URL, contentType: UTType?, options: ExportOptions) throws -> ProcessedImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(
                  source, CGImageSourceGetPrimaryImageIndex(source), nil
              ) as? [CFString: Any]
        else { throw BatchError.unreadable }
        let info = ImageMetadata(properties: properties)
        let size = info.orientedSize ?? .zero

        let decoded: CGImage? = if let target = options.resize.targetLongEdge(for: size) {
            ImageDecoder.resizedImage(at: url, maxPixelSize: target)
        } else {
            ImageDecoder.fullImage(at: url)
        }
        guard var image = decoded else { throw BatchError.unreadable }

        let format = options.format.resolve(for: contentType)
        let hasWatermark = !(options.watermark?.text.trimmingCharacters(in: .whitespaces).isEmpty ?? true)
        let needsFlatten = format == .jpeg && image.hasAlpha
        if hasWatermark || needsFlatten,
           let composed = compose(image, watermark: hasWatermark ? options.watermark : nil, flatten: needsFlatten) {
            image = composed
        }

        let sourceMetadata = SourceMetadata(properties: properties)
        let metadata: SourceMetadata? = switch options.metadata {
        case .keep: sourceMetadata
        case .removeLocation: sourceMetadata.removingLocation()
        case .removeAll: nil
        }
        guard let data = ImageExporter.data(for: image, format: format, quality: options.quality, metadata: metadata) else {
            throw BatchError.encodingFailed
        }
        return ProcessedImage(
            data: data,
            format: format,
            pixelSize: CGSize(width: image.width, height: image.height),
            dateTaken: info.dateTaken
        )
    }

    /// Vẽ lại ảnh: nền trắng (khi xuất JPEG từ ảnh trong suốt) và watermark chữ.
    static func compose(_ image: CGImage, watermark: Watermark?, flatten: Bool) -> CGImage? {
        let width = image.width, height = image.height
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        if flatten {
            context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            context.fill(bounds)
        }
        AnnotationRenderer.drawUpright(image, in: bounds, context: context)

        if let watermark {
            let fontSize = max(10, CGFloat(min(width, height)) * watermark.relativeSize)
            let textSize = TextLayout.size(of: watermark.text, fontSize: fontSize)
            let margin = fontSize * 0.8
            let w = CGFloat(width), h = CGFloat(height)
            let origin: CGPoint = switch watermark.position {
            case .bottomRight: CGPoint(x: w - margin - textSize.width, y: h - margin - textSize.height)
            case .bottomLeft: CGPoint(x: margin, y: h - margin - textSize.height)
            case .topRight: CGPoint(x: w - margin - textSize.width, y: margin)
            case .topLeft: CGPoint(x: margin, y: margin)
            case .center: CGPoint(x: (w - textSize.width) / 2, y: (h - textSize.height) / 2)
            }
            context.setAlpha(min(max(watermark.opacity, 0.05), 1))
            AnnotationRenderer.drawText(watermark.text, origin: origin, fontSize: fontSize, color: .white, in: context)
        }
        return context.makeImage()
    }

    /// Xuất danh sách ảnh vào một thư mục (tối đa 4 ảnh song song). Không ghi đè tệp có sẵn.
    @concurrent
    public static func export(
        files: [ImageFile],
        options: ExportOptions,
        to folder: URL,
        progress: @escaping @Sendable (Int) -> Void
    ) async -> BatchSummary {
        var summary = BatchSummary()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            summary.results = files.map {
                BatchItemResult(source: $0.url, output: nil, errorMessage: error.localizedDescription, inputBytes: $0.fileSize, outputBytes: 0)
            }
            return summary
        }

        var results = [BatchItemResult?](repeating: nil, count: files.count)
        var taken = Set<String>()
        var completed = 0
        var cancelled = false

        await withTaskGroup(of: (Int, Result<ProcessedImage, any Error>).self) { group in
            var next = 0
            func addNext() {
                guard next < files.count else { return }
                let index = next
                let file = files[index]
                next += 1
                group.addTask {
                    (index, Result { try process(url: file.url, contentType: file.contentType, options: options) })
                }
            }
            for _ in 0..<min(maxConcurrency, files.count) { addNext() }

            while let (index, result) = await group.next() {
                let file = files[index]
                switch result {
                case let .success(processed):
                    let context = NameContext(
                        originalName: file.url.deletingPathExtension().lastPathComponent,
                        index: index + 1,
                        date: processed.dateTaken ?? file.modificationDate,
                        pixelSize: processed.pixelSize
                    )
                    let stem = RenameTemplate.render(options.nameTemplate, context: context)
                    let url = RenameTemplate.uniqueURL(in: folder, stem: stem, ext: processed.format.fileExtension, taken: &taken)
                    do {
                        try processed.data.write(to: url, options: .withoutOverwriting)
                        results[index] = BatchItemResult(
                            source: file.url, output: url, errorMessage: nil,
                            inputBytes: file.fileSize, outputBytes: Int64(processed.data.count)
                        )
                    } catch {
                        results[index] = BatchItemResult(
                            source: file.url, output: nil, errorMessage: error.localizedDescription,
                            inputBytes: file.fileSize, outputBytes: 0
                        )
                    }
                case let .failure(error):
                    results[index] = BatchItemResult(
                        source: file.url, output: nil, errorMessage: error.localizedDescription,
                        inputBytes: file.fileSize, outputBytes: 0
                    )
                }
                completed += 1
                progress(completed)
                if Task.isCancelled {
                    cancelled = true
                    group.cancelAll()
                    break
                }
                addNext()
            }
        }
        summary.results = results.compactMap { $0 }
        summary.wasCancelled = cancelled
        return summary
    }

    /// Xuất một ảnh (dùng cho Shortcuts). Trả về đường dẫn tệp mới.
    @concurrent
    public static func exportOne(url: URL, options: ExportOptions, index: Int, to folder: URL) async throws -> URL {
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
        let processed = try process(url: url, contentType: type, options: options)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let context = NameContext(
            originalName: url.deletingPathExtension().lastPathComponent,
            index: index,
            date: processed.dateTaken ?? modified,
            pixelSize: processed.pixelSize
        )
        var taken = Set<String>()
        let output = RenameTemplate.uniqueURL(
            in: folder,
            stem: RenameTemplate.render(options.nameTemplate, context: context),
            ext: processed.format.fileExtension,
            taken: &taken
        )
        try processed.data.write(to: output, options: .withoutOverwriting)
        return output
    }

    /// Ước tính dung lượng sau khi xuất bằng cách xử lý thử vài ảnh mẫu.
    @concurrent
    public static func estimate(files: [ImageFile], options: ExportOptions, sampleCount: Int = 3) async -> SizeEstimate? {
        guard !files.isEmpty else { return nil }
        let total = files.reduce(Int64(0)) { $0 + $1.fileSize }
        let step = max(1, files.count / max(sampleCount, 1))
        let samples = stride(from: 0, to: files.count, by: step).prefix(sampleCount).map { files[$0] }
        var sampleInput: Int64 = 0
        var sampleOutput: Int64 = 0
        var pixelSize: CGSize?
        for file in samples {
            if Task.isCancelled { return nil }
            guard let processed = try? process(url: file.url, contentType: file.contentType, options: options) else { continue }
            sampleInput += file.fileSize
            sampleOutput += Int64(processed.data.count)
            pixelSize = pixelSize ?? processed.pixelSize
        }
        guard sampleInput > 0 else { return nil }
        let ratio = Double(sampleOutput) / Double(sampleInput)
        return SizeEstimate(totalInput: total, estimatedOutput: Int64(Double(total) * ratio), samplePixelSize: pixelSize)
    }
}

extension CGImage {
    var hasAlpha: Bool {
        switch alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }
}

// MARK: - Đổi tên hàng loạt

public struct RenamePlanItem: Sendable, Hashable, Identifiable {
    public var id: URL { source }
    public let source: URL
    public let destination: URL

    public init(source: URL, destination: URL) {
        self.source = source
        self.destination = destination
    }

    public var isChanged: Bool { source.lastPathComponent != destination.lastPathComponent }
}

public struct RenameOutcome: Sendable {
    public var renamed: [RenamePlanItem] = []
    public var failed: [RenamePlanItem] = []
}

public enum BatchRenamer {
    @concurrent
    public static func plan(files: [ImageFile], template: String, startNumber: Int) async -> [RenamePlanItem] {
        planSync(files: files, template: template, startNumber: startNumber)
    }

    /// Lập danh sách tên mới; tên trùng nhau hoặc trùng tệp khác trong thư mục được thêm " (2)"…
    public static func planSync(files: [ImageFile], template: String, startNumber: Int) -> [RenamePlanItem] {
        let needsMetadata = RenameTemplate.needsMetadata(template)
        let renaming = Dictionary(grouping: files.map(\.url), by: { $0.deletingLastPathComponent().standardizedFileURL })

        // Tên đã có trong mỗi thư mục, trừ các tệp sắp được đổi tên.
        var taken: [URL: Set<String>] = [:]
        for (folder, urls) in renaming {
            let existing = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            let moving = Set(urls.map { $0.lastPathComponent.lowercased() })
            taken[folder] = Set(existing.map { $0.lowercased() }).subtracting(moving)
        }

        var plan: [RenamePlanItem] = []
        for (offset, file) in files.enumerated() {
            let folder = file.url.deletingLastPathComponent().standardizedFileURL
            let metadata = needsMetadata ? ImageMetadata.read(from: file.url) : nil
            let context = NameContext(
                originalName: file.url.deletingPathExtension().lastPathComponent,
                index: startNumber + offset,
                date: metadata?.dateTaken ?? file.modificationDate,
                pixelSize: metadata?.orientedSize
            )
            let stem = RenameTemplate.render(template, context: context)
            var names = taken[folder] ?? []
            let destination = RenameTemplate.uniqueURL(
                in: folder, stem: stem, ext: file.url.pathExtension, taken: &names, checkDisk: false
            )
            taken[folder] = names
            plan.append(RenamePlanItem(source: file.url, destination: destination))
        }
        return plan
    }

    /// Đổi tên hai bước (qua tên tạm) để hoán đổi tên a↔b không đè lên nhau.
    public static func apply(_ plan: [RenamePlanItem]) -> RenameOutcome {
        let fileManager = FileManager.default
        var outcome = RenameOutcome()
        var staged: [(RenamePlanItem, URL)] = []
        for item in plan where item.isChanged {
            let temp = item.source.deletingLastPathComponent()
                .appendingPathComponent(".viepreview-rename-\(UUID().uuidString)")
            do {
                try fileManager.moveItem(at: item.source, to: temp)
                staged.append((item, temp))
            } catch {
                outcome.failed.append(item)
            }
        }
        for (item, temp) in staged {
            do {
                try fileManager.moveItem(at: temp, to: item.destination)
                outcome.renamed.append(item)
            } catch {
                try? fileManager.moveItem(at: temp, to: item.source)
                outcome.failed.append(item)
            }
        }
        return outcome
    }

    @concurrent
    public static func applyAsync(_ plan: [RenamePlanItem]) async -> RenameOutcome {
        apply(plan)
    }

    public static func reversed(_ items: [RenamePlanItem]) -> [RenamePlanItem] {
        items.map { RenamePlanItem(source: $0.destination, destination: $0.source) }
    }
}
