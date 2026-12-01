import AppKit
import Observation
import ViePreviewCore

enum ResizeKind: String, CaseIterable, Identifiable {
    case none, longEdge, width, height, percent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: "Giữ nguyên"
        case .longEdge: "Cạnh dài tối đa"
        case .width: "Chiều rộng"
        case .height: "Chiều cao"
        case .percent: "Theo phần trăm"
        }
    }

    var unit: String { self == .percent ? "%" : "px" }
}

extension MetadataPolicy {
    var title: String {
        switch self {
        case .keep: "Giữ nguyên"
        case .removeLocation: "Xóa vị trí GPS"
        case .removeAll: "Xóa toàn bộ (EXIF, GPS…)"
        }
    }
}

extension WatermarkPosition {
    var title: String {
        switch self {
        case .bottomRight: "Dưới phải"
        case .bottomLeft: "Dưới trái"
        case .topRight: "Trên phải"
        case .topLeft: "Trên trái"
        case .center: "Giữa"
        }
    }
}

/// Trạng thái màn "Xuất hàng loạt".
@Observable
final class BatchExportModel: Identifiable {
    let id = UUID()
    let files: [ImageFile]

    var options: ExportOptions {
        didSet {
            guard oldValue != options else { return }
            if !isApplyingPreset { selectedPresetID = nil }
            scheduleEstimate()
        }
    }

    private(set) var presets: [ExportPreset]
    var selectedPresetID: UUID?
    var outputFolder: URL
    private(set) var estimate: SizeEstimate?
    private(set) var isEstimating = false
    private(set) var isRunning = false
    private(set) var completed = 0
    private(set) var summary: BatchSummary?

    @ObservationIgnored private var isApplyingPreset = false
    @ObservationIgnored private var lastResizeValue = 1600
    @ObservationIgnored private var lastWatermark = Watermark(text: "© ViePreview")
    @ObservationIgnored private var estimateTask: Task<Void, Never>?
    @ObservationIgnored private var runTask: Task<Void, Never>?

    init(files: [ImageFile], sourceFolder: URL) {
        self.files = files
        let presets = ExportPresetLibrary.load()
        let settings = AppSettings.shared
        let preferred = presets.first { $0.id == settings.defaultPresetID } ?? presets.first
        self.presets = presets
        self.options = preferred?.options ?? ExportOptions()
        self.selectedPresetID = preferred?.id
        self.outputFolder = sourceFolder.appendingPathComponent(settings.resolvedExportFolderName, isDirectory: true)
        scheduleEstimate()
    }

    // MARK: Preset

    var selectedPreset: ExportPreset? {
        presets.first { $0.id == selectedPresetID }
    }

    func applyPreset(_ id: UUID) {
        guard let preset = presets.first(where: { $0.id == id }) else { return }
        isApplyingPreset = true
        options = preset.options
        isApplyingPreset = false
        selectedPresetID = id
    }

    func saveAsPreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let preset = ExportPreset(name: trimmed, options: options)
        presets.append(preset)
        ExportPresetLibrary.saveUserPresets(presets)
        selectedPresetID = preset.id
    }

    func deleteSelectedPreset() {
        guard let preset = selectedPreset, !preset.isBuiltIn else { return }
        presets.removeAll { $0.id == preset.id }
        ExportPresetLibrary.saveUserPresets(presets)
        selectedPresetID = nil
    }

    // MARK: Ánh xạ cho giao diện

    var resizeKind: ResizeKind {
        get {
            switch options.resize {
            case .none: .none
            case .longEdge: .longEdge
            case .width: .width
            case .height: .height
            case .percent: .percent
            }
        }
        set { options.resize = Self.resize(newValue, value: newValue == .percent ? 50 : lastResizeValue) }
    }

    var resizeValue: Int {
        get {
            switch options.resize {
            case .none: lastResizeValue
            case let .longEdge(v), let .width(v), let .height(v), let .percent(v): v
            }
        }
        set {
            let value = max(newValue, 1)
            if resizeKind != .percent { lastResizeValue = value }
            options.resize = Self.resize(resizeKind, value: value)
        }
    }

    private static func resize(_ kind: ResizeKind, value: Int) -> ResizeMode {
        switch kind {
        case .none: .none
        case .longEdge: .longEdge(value)
        case .width: .width(value)
        case .height: .height(value)
        case .percent: .percent(min(value, 100))
        }
    }

    var watermarkEnabled: Bool {
        get { options.watermark != nil }
        set {
            if newValue {
                options.watermark = options.watermark ?? lastWatermark
            } else {
                if let current = options.watermark { lastWatermark = current }
                options.watermark = nil
            }
        }
    }

    /// Có bước nén mất dữ liệu (JPEG/HEIC) để hiện thanh chất lượng.
    var usesLossyFormat: Bool {
        switch options.format {
        case let .format(format): return format.supportsQuality
        case .original: return files.contains { options.format.resolve(for: $0.contentType).supportsQuality }
        }
    }

    var previewName: String {
        guard let first = files.first else { return "" }
        let context = NameContext(
            originalName: first.url.deletingPathExtension().lastPathComponent,
            index: 1,
            date: first.modificationDate,
            pixelSize: estimate?.samplePixelSize
        )
        return RenameTemplate.render(options.nameTemplate, context: context)
            + "." + options.format.resolve(for: first.contentType).fileExtension
    }

    // MARK: Thư mục xuất

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = outputFolder.deletingLastPathComponent()
        panel.prompt = "Chọn"
        panel.message = "Chọn thư mục lưu ảnh xuất ra"
        if panel.runModal() == .OK, let url = panel.url {
            outputFolder = url
        }
    }

    // MARK: Ước tính & chạy

    private func scheduleEstimate() {
        estimateTask?.cancel()
        isEstimating = true
        let files = files
        let options = options
        estimateTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            let result = await BatchProcessor.estimate(files: files, options: options)
            guard !Task.isCancelled else { return }
            estimate = result
            isEstimating = false
        }
    }

    func start() {
        guard !isRunning else { return }
        estimateTask?.cancel()
        isEstimating = false
        isRunning = true
        completed = 0
        summary = nil
        let files = files
        let options = options
        let folder = outputFolder
        runTask = Task {
            let result = await BatchProcessor.export(files: files, options: options, to: folder) { count in
                Task { @MainActor in
                    self.completed = max(self.completed, count)
                }
            }
            summary = result
            completed = result.results.count
            isRunning = false
        }
    }

    func cancel() {
        runTask?.cancel()
    }

    func stopAll() {
        estimateTask?.cancel()
        runTask?.cancel()
    }
}

/// Trạng thái màn "Đổi tên hàng loạt".
@Observable
final class BatchRenameModel: Identifiable {
    let id = UUID()
    let files: [ImageFile]

    var template = "Ảnh {so:3}" {
        didSet { if oldValue != template { schedulePlan() } }
    }
    var startNumber = 1 {
        didSet { if oldValue != startNumber { schedulePlan() } }
    }

    private(set) var plan: [RenamePlanItem] = []
    private(set) var isPlanning = false
    @ObservationIgnored private var planTask: Task<Void, Never>?

    init(files: [ImageFile]) {
        self.files = files
        schedulePlan()
    }

    var changedCount: Int { plan.filter(\.isChanged).count }

    private func schedulePlan() {
        planTask?.cancel()
        isPlanning = true
        let files = files
        let template = template
        let start = startNumber
        planTask = Task {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            let result = await BatchRenamer.plan(files: files, template: template, startNumber: start)
            guard !Task.isCancelled else { return }
            plan = result
            isPlanning = false
        }
    }
}
