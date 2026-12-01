import AppKit
import SwiftUI
import ViePreviewCore

// MARK: - Xuất hàng loạt

struct BatchExportSheet: View {
    @Bindable var model: BatchExportModel
    let onClose: () -> Void

    @State private var isNamingPreset = false
    @State private var newPresetName = ""

    var body: some View {
        VStack(spacing: 0) {
            Form {
                presetSection
                sizeSection
                formatSection
                Section("Metadata") {
                    Picker("Thông tin trong ảnh", selection: $model.options.metadata) {
                        ForEach(MetadataPolicy.allCases) { Text($0.title).tag($0) }
                    }
                }
                watermarkSection
                nameSection
                Section("Lưu vào") {
                    LabeledContent {
                        Button("Chọn…") { model.chooseOutputFolder() }
                    } label: {
                        Text(model.outputFolder.path)
                            .lineLimit(2)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Text("Không bao giờ ghi đè tệp có sẵn: tên trùng sẽ được thêm “(2)”, “(3)”…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .disabled(model.isRunning || model.summary != nil)

            Divider()
            footer
                .padding(16)
        }
        .frame(width: 580, height: 720)
        .alert("Lưu thành preset", isPresented: $isNamingPreset) {
            TextField("Tên preset", text: $newPresetName)
            Button("Lưu") { model.saveAsPreset(named: newPresetName) }
            Button("Hủy", role: .cancel) {}
        } message: {
            Text("Preset dùng lại được ở đây và trong Shortcuts (“Xuất ảnh theo preset”).")
        }
    }

    private var presetSection: some View {
        Section {
            Picker("Preset", selection: Binding(
                get: { model.selectedPresetID },
                set: { if let id = $0 { model.applyPreset(id) } }
            )) {
                Text("Tùy chỉnh").tag(UUID?.none)
                Divider()
                ForEach(model.presets) { preset in
                    Text(preset.name).tag(Optional(preset.id))
                }
            }
            HStack {
                Button("Lưu thành preset…") {
                    newPresetName = ""
                    isNamingPreset = true
                }
                if let preset = model.selectedPreset, !preset.isBuiltIn {
                    Button("Xóa preset", role: .destructive) { model.deleteSelectedPreset() }
                }
            }
        } header: {
            Text("Xuất \(model.files.count) ảnh")
                .font(.headline)
        }
    }

    private var sizeSection: some View {
        Section("Kích thước") {
            Picker("Đổi cỡ", selection: $model.resizeKind) {
                ForEach(ResizeKind.allCases) { Text($0.title).tag($0) }
            }
            if model.resizeKind != .none {
                LabeledContent(model.resizeKind.title) {
                    HStack(spacing: 6) {
                        TextField("", value: $model.resizeValue, format: .number)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                        Text(model.resizeKind.unit).foregroundStyle(.secondary)
                    }
                }
                Text("Ảnh nhỏ hơn kích thước này được giữ nguyên, không phóng to.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var formatSection: some View {
        Section("Định dạng") {
            Picker("Định dạng", selection: $model.options.format) {
                Text("Giữ định dạng gốc").tag(OutputFormat.original)
                ForEach(ExportFormat.allCases) { Text($0.title).tag(OutputFormat.format($0)) }
            }
            if model.usesLossyFormat {
                LabeledContent("Chất lượng") {
                    HStack {
                        Slider(value: $model.options.quality, in: 0.3...1)
                        Text("\(Int((model.options.quality * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }
    }

    private var watermarkSection: some View {
        Section("Watermark") {
            Toggle("Thêm chữ watermark", isOn: $model.watermarkEnabled)
            if model.watermarkEnabled {
                TextField("Nội dung", text: Binding(
                    get: { model.options.watermark?.text ?? "" },
                    set: { model.options.watermark?.text = $0 }
                ))
                Picker("Vị trí", selection: Binding(
                    get: { model.options.watermark?.position ?? .bottomRight },
                    set: { model.options.watermark?.position = $0 }
                )) {
                    ForEach(WatermarkPosition.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Độ đậm") {
                    Slider(value: Binding(
                        get: { model.options.watermark?.opacity ?? 0.6 },
                        set: { model.options.watermark?.opacity = $0 }
                    ), in: 0.1...1)
                }
                LabeledContent("Cỡ chữ") {
                    Slider(value: Binding(
                        get: { model.options.watermark?.relativeSize ?? 0.035 },
                        set: { model.options.watermark?.relativeSize = $0 }
                    ), in: 0.015...0.12)
                }
            }
        }
    }

    private var nameSection: some View {
        Section("Tên tệp") {
            TextField("Mẫu tên", text: $model.options.nameTemplate)
            Text(RenameTemplate.help)
                .font(.caption)
                .foregroundStyle(.secondary)
            LabeledContent("Ví dụ", value: model.previewName)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let summary = model.summary {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.wasCancelled
                         ? "Đã dừng · xuất được \(summary.succeeded)/\(model.files.count) ảnh"
                         : "Đã xuất \(summary.succeeded)/\(model.files.count) ảnh")
                        .font(.headline)
                    Text(Self.sizeChange(summary.totalInput, summary.totalOutput))
                        .foregroundStyle(.secondary)
                    if summary.failed > 0 {
                        Text("\(summary.failed) ảnh lỗi: \(summary.results.first { $0.errorMessage != nil }?.errorMessage ?? "")")
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    }
                }
                Spacer()
                Button("Hiện trong Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(summary.results.compactMap(\.output))
                }
                .disabled(summary.succeeded == 0)
                Button("Xong", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
        } else if model.isRunning {
            HStack(spacing: 12) {
                ProgressView(value: Double(model.completed), total: Double(max(model.files.count, 1)))
                Text("\(model.completed)/\(model.files.count)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button("Dừng") { model.cancel() }
            }
        } else {
            HStack(spacing: 12) {
                Group {
                    if model.isEstimating {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Đang ước tính dung lượng…")
                        }
                    } else if let estimate = model.estimate {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ước tính: " + Self.sizeChange(estimate.totalInput, estimate.estimatedOutput))
                            if let size = estimate.samplePixelSize {
                                Text("Ví dụ ảnh đầu ra: \(Int(size.width)) × \(Int(size.height)) px")
                                    .font(.caption)
                            }
                        }
                    } else {
                        Text("Chưa ước tính được dung lượng")
                    }
                }
                .foregroundStyle(.secondary)
                Spacer()
                Button("Hủy", action: onClose)
                    .keyboardShortcut(.cancelAction)
                Button("Xuất \(model.files.count) ảnh") { model.start() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.files.isEmpty)
            }
        }
    }

    static func sizeChange(_ input: Int64, _ output: Int64) -> String {
        let change = input > 0 ? Int((Double(output) / Double(input) - 1) * 100) : 0
        let sign = change > 0 ? "+" : ""
        return "\(input.fileSizeText) → \(output.fileSizeText) (\(sign)\(change)%)"
    }
}

// MARK: - Đổi tên hàng loạt

struct BatchRenameSheet: View {
    @Bindable var model: BatchRenameModel
    let onCancel: () -> Void
    let onApply: ([RenamePlanItem]) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Mẫu tên", text: $model.template)
                    Text(RenameTemplate.help)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Stepper("Bắt đầu đánh số từ \(model.startNumber)", value: $model.startNumber, in: 0...1_000_000)
                } header: {
                    Text("Đổi tên \(model.files.count) ảnh").font(.headline)
                }
            }
            .formStyle(.grouped)
            .frame(height: 190)

            Table(Array(model.plan.prefix(1000))) {
                TableColumn("Tên hiện tại") { item in
                    Text(item.source.lastPathComponent)
                        .foregroundStyle(.secondary)
                }
                TableColumn("Tên mới") { item in
                    Text(item.destination.lastPathComponent)
                        .fontWeight(item.isChanged ? .medium : .regular)
                        .foregroundStyle(item.isChanged ? .primary : .secondary)
                }
            }
            .overlay {
                if model.isPlanning && model.plan.isEmpty { ProgressView() }
            }

            Divider()
            HStack {
                Text(model.changedCount == 0 ? "Không có tên nào thay đổi" : "\(model.changedCount) tệp sẽ được đổi tên · ⌘Z để hoàn tác")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Hủy", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Đổi tên") { onApply(model.plan) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.changedCount == 0 || model.isPlanning)
            }
            .padding(16)
        }
        .frame(width: 620, height: 560)
    }
}
