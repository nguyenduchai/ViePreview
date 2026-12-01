import AppKit
import Foundation
import Observation
import ViePreviewCore

enum OpenFileMode: String, CaseIterable, Identifiable {
    case single, grid

    var id: String { rawValue }
    var title: String {
        switch self {
        case .single: "Xem ngay ảnh đó"
        case .grid: "Hiện lưới thư mục, chọn sẵn ảnh đó"
        }
    }
}

enum ViewerBackground: String, CaseIterable, Identifiable {
    case system, black, dark, light, white

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "Theo hệ thống"
        case .black: "Đen"
        case .dark: "Xám đậm"
        case .light: "Xám nhạt"
        case .white: "Trắng"
        }
    }

    var nsColor: NSColor {
        switch self {
        case .system: .underPageBackgroundColor
        case .black: .black
        case .dark: NSColor(white: 0.13, alpha: 1)
        case .light: NSColor(white: 0.88, alpha: 1)
        case .white: .white
        }
    }
}

enum SaveBehavior: String, CaseIterable, Identifiable {
    case overwrite, alwaysCopy

    var id: String { rawValue }
    var title: String {
        switch self {
        case .overwrite: "Ghi đè tệp gốc (bản gốc vào Thùng rác)"
        case .alwaysCopy: "Luôn lưu thành bản sao"
        }
    }
}

enum CacheLimit: Int, CaseIterable, Identifiable {
    case automatic = 0, oneGB = 1, twoGB = 2, fourGB = 4

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .automatic: "Tự động (¼ RAM, tối đa 3 GB)"
        default: "\(rawValue) GB"
        }
    }

    var bytes: Int? { self == .automatic ? nil : rawValue << 30 }
}

/// Cách khung xem ảnh hiển thị (nền, phóng to ảnh nhỏ, điểm ảnh sắc nét).
struct ViewerAppearance: Equatable {
    var background: NSColor
    var allowsUpscale: Bool
    var sharpPixels: Bool
}

/// Cài đặt của app (cửa sổ ⌘,), lưu trong UserDefaults.
/// Các tùy chọn duyệt ảnh có sẵn trong menu (sắp xếp, cỡ thumbnail…) vẫn nằm ở `BrowserModel`.
@Observable
final class AppSettings {
    static let shared = AppSettings()
    static let defaultExportFolderName = "ViePreview Export"

    // Chung
    var openFileMode: OpenFileMode = .single {
        didSet { store(openFileMode.rawValue, .openFileMode) }
    }

    // Xem ảnh
    var viewerBackground: ViewerBackground = .system {
        didSet { store(viewerBackground.rawValue, .viewerBackground) }
    }
    var upscaleSmallImages = false {
        didSet { store(upscaleSmallImages, .upscaleSmallImages) }
    }
    var sharpPixelsWhenZoomed = true {
        didSet { store(sharpPixelsWhenZoomed, .sharpPixels) }
    }
    var showFileNames = true {
        didSet { store(showFileNames, .showFileNames) }
    }

    // Chỉnh sửa
    var defaultEditTool: EditTool = .arrow {
        didSet { store(defaultEditTool.rawValue, .defaultEditTool) }
    }
    var defaultEditColorIndex = 0 {
        didSet { store(defaultEditColorIndex, .defaultEditColor) }
    }
    var defaultStrokeSize: StrokeSize = .medium {
        didSet { store(defaultStrokeSize.rawValue, .defaultStrokeSize) }
    }
    var saveBehavior: SaveBehavior = .overwrite {
        didSet { store(saveBehavior.rawValue, .saveBehavior) }
    }
    var saveQuality = 0.92 {
        didSet { store(saveQuality, .saveQuality) }
    }
    var keepMetadataOnSave = true {
        didSet { store(keepMetadataOnSave, .keepMetadataOnSave) }
    }

    // Xuất ảnh
    var defaultPresetID: UUID? {
        didSet { store(defaultPresetID?.uuidString, .defaultPresetID) }
    }
    var exportFolderName = AppSettings.defaultExportFolderName {
        didSet { store(exportFolderName, .exportFolderName) }
    }

    // Nâng cao
    var cacheLimit: CacheLimit = .automatic {
        didSet {
            store(cacheLimit.rawValue, .cacheLimit)
            applyCacheLimit()
        }
    }

    private enum Key: String, CaseIterable {
        case openFileMode, viewerBackground, upscaleSmallImages, sharpPixels, showFileNames
        case defaultEditTool, defaultEditColor, defaultStrokeSize, saveBehavior, saveQuality, keepMetadataOnSave
        case defaultPresetID, exportFolderName, cacheLimit

        var defaultsKey: String { "settings.\(rawValue)" }
    }

    init() {
        let d = UserDefaults.standard
        func value<T>(_ key: Key) -> T? { d.object(forKey: key.defaultsKey) as? T }
        openFileMode = value(.openFileMode).flatMap(OpenFileMode.init(rawValue:)) ?? .single
        viewerBackground = value(.viewerBackground).flatMap(ViewerBackground.init(rawValue:)) ?? .system
        upscaleSmallImages = value(.upscaleSmallImages) ?? false
        sharpPixelsWhenZoomed = value(.sharpPixels) ?? true
        showFileNames = value(.showFileNames) ?? true
        defaultEditTool = value(.defaultEditTool).flatMap(EditTool.init(rawValue:)) ?? .arrow
        defaultEditColorIndex = value(.defaultEditColor) ?? 0
        defaultStrokeSize = value(.defaultStrokeSize).flatMap(StrokeSize.init(rawValue:)) ?? .medium
        saveBehavior = value(.saveBehavior).flatMap(SaveBehavior.init(rawValue:)) ?? .overwrite
        saveQuality = value(.saveQuality) ?? 0.92
        keepMetadataOnSave = value(.keepMetadataOnSave) ?? true
        defaultPresetID = value(.defaultPresetID).flatMap { UUID(uuidString: $0) }
        exportFolderName = value(.exportFolderName) ?? Self.defaultExportFolderName
        cacheLimit = value(.cacheLimit).flatMap(CacheLimit.init(rawValue:)) ?? .automatic
        applyCacheLimit()
    }

    var viewerAppearance: ViewerAppearance {
        ViewerAppearance(
            background: viewerBackground.nsColor,
            allowsUpscale: upscaleSmallImages,
            sharpPixels: sharpPixelsWhenZoomed
        )
    }

    var defaultEditColor: RGBAColor {
        RGBAColor.palette.indices.contains(defaultEditColorIndex) ? RGBAColor.palette[defaultEditColorIndex] : .red
    }

    /// Tên thư mục con dùng khi xuất hàng loạt (không rỗng, không chứa "/").
    var resolvedExportFolderName: String {
        let trimmed = exportFolderName.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "/", with: "-")
        return trimmed.isEmpty ? Self.defaultExportFolderName : trimmed
    }

    func resetToDefaults() {
        openFileMode = .single
        viewerBackground = .system
        upscaleSmallImages = false
        sharpPixelsWhenZoomed = true
        showFileNames = true
        defaultEditTool = .arrow
        defaultEditColorIndex = 0
        defaultStrokeSize = .medium
        saveBehavior = .overwrite
        saveQuality = 0.92
        keepMetadataOnSave = true
        defaultPresetID = nil
        exportFolderName = Self.defaultExportFolderName
        cacheLimit = .automatic
    }

    private func applyCacheLimit() {
        let bytes = cacheLimit.bytes
        Task { await FullImageLoader.shared.setCostLimit(bytes) }
    }

    private func store(_ value: Any?, _ key: Key) {
        if let value {
            UserDefaults.standard.set(value, forKey: key.defaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: key.defaultsKey)
        }
    }
}

extension ExportOptions {
    /// Mô tả ngắn, ví dụ "Cạnh dài 1600px · JPEG 80% · Xóa GPS".
    var summary: String {
        var parts: [String] = []
        switch resize {
        case .none: parts.append("Giữ cỡ")
        case let .longEdge(n): parts.append("Cạnh dài \(n)px")
        case let .width(n): parts.append("Rộng \(n)px")
        case let .height(n): parts.append("Cao \(n)px")
        case let .percent(n): parts.append("\(n)%")
        }
        switch format {
        case .original: parts.append("Định dạng gốc")
        case let .format(f): parts.append(f.supportsQuality ? "\(f.title) \(Int((quality * 100).rounded()))%" : f.title)
        }
        switch metadata {
        case .keep: break
        case .removeLocation: parts.append("Xóa GPS")
        case .removeAll: parts.append("Xóa metadata")
        }
        if watermark != nil { parts.append("Watermark") }
        return parts.joined(separator: " · ")
    }
}
