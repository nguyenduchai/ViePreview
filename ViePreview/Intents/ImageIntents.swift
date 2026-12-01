import AppIntents
import Foundation
import UniformTypeIdentifiers
import ViePreviewCore

/// Preset xuất ảnh, chọn được trong Shortcuts.
struct ExportPresetEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Preset xuất ảnh"
    static let defaultQuery = ExportPresetQuery()

    let id: UUID
    let name: String

    init(_ preset: ExportPreset) {
        id = preset.id
        name = preset.name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }
}

struct ExportPresetQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [ExportPresetEntity] {
        ExportPresetLibrary.load().filter { identifiers.contains($0.id) }.map(ExportPresetEntity.init)
    }

    func suggestedEntities() async throws -> [ExportPresetEntity] {
        ExportPresetLibrary.load().map(ExportPresetEntity.init)
    }
}

enum ImageIntentError: Error, CustomLocalizedStringResourceConvertible {
    case presetNotFound
    case noImages

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .presetNotFound: "Không tìm thấy preset này trong ViePreview."
        case .noImages: "Chưa có ảnh nào để xuất."
        }
    }
}

/// "Xuất ảnh theo preset": đổi cỡ, đổi định dạng, nén, xóa metadata, watermark.
/// Dùng trong Shortcuts; bật "Dùng làm Thao tác nhanh" để có trong menu chuột phải của Finder.
struct ExportImagesIntent: AppIntent {
    static let title: LocalizedStringResource = "Xuất ảnh theo preset"
    static let description = IntentDescription(
        "Đổi cỡ, đổi định dạng, nén, xóa metadata và thêm watermark cho ảnh bằng một preset của ViePreview."
    )
    static let openAppWhenRun = false

    @Parameter(title: "Ảnh", supportedContentTypes: [.image])
    var images: [IntentFile]

    @Parameter(title: "Preset")
    var preset: ExportPresetEntity

    @Parameter(title: "Lưu cạnh ảnh gốc", default: true)
    var saveNextToOriginal: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Xuất \(\.$images) theo \(\.$preset)") {
            \.$saveNextToOriginal
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        guard !images.isEmpty else { throw ImageIntentError.noImages }
        guard let preset = ExportPresetLibrary.load().first(where: { $0.id == self.preset.id }) else {
            throw ImageIntentError.presetNotFound
        }
        let tempFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ViePreview-Shortcuts-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempFolder, withIntermediateDirectories: true)

        var outputs: [IntentFile] = []
        for (offset, image) in images.enumerated() {
            let source: URL
            let destination: URL
            if let url = image.fileURL {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                source = url
                destination = saveNextToOriginal ? url.deletingLastPathComponent() : tempFolder
                let output = try await BatchProcessor.exportOne(url: source, options: preset.options, index: offset + 1, to: destination)
                outputs.append(IntentFile(fileURL: output, filename: output.lastPathComponent, type: UTType(filenameExtension: output.pathExtension)))
            } else {
                // Ảnh truyền vào dưới dạng dữ liệu (ví dụ từ hành động khác): ghi tạm rồi xử lý.
                let name = image.filename.isEmpty ? "anh-\(offset + 1)" : image.filename
                source = tempFolder.appendingPathComponent("nguon-\(offset)-\(name)")
                try image.data.write(to: source)
                destination = tempFolder.appendingPathComponent("ket-qua", isDirectory: true)
                let output = try await BatchProcessor.exportOne(url: source, options: preset.options, index: offset + 1, to: destination)
                outputs.append(IntentFile(fileURL: output, filename: output.lastPathComponent, type: UTType(filenameExtension: output.pathExtension)))
            }
        }
        return .result(value: outputs)
    }
}

/// Hiện sẵn hành động trong app Phím tắt và Spotlight, không cần tự tạo.
struct ViePreviewShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ExportImagesIntent(),
            phrases: [
                "Xuất ảnh bằng \(.applicationName)",
                "Nén ảnh bằng \(.applicationName)",
            ],
            shortTitle: "Xuất ảnh theo preset",
            systemImageName: "photo.stack"
        )
    }
}
