import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import ViePreviewCore

/// Cửa sổ Cài đặt (⌘,).
struct SettingsView: View {
    @Bindable var model: BrowserModel
    @Bindable var settings: AppSettings

    var body: some View {
        TabView {
            GeneralSettingsTab(model: model, settings: settings)
                .tabItem { Label("Chung", systemImage: "gearshape") }
            ViewerSettingsTab(model: model, settings: settings)
                .tabItem { Label("Xem ảnh", systemImage: "photo") }
            EditorSettingsTab(settings: settings)
                .tabItem { Label("Chỉnh sửa", systemImage: "pencil.tip.crop.circle") }
            ExportSettingsTab(settings: settings)
                .tabItem { Label("Xuất ảnh", systemImage: "square.stack.3d.down.right") }
            AdvancedSettingsTab(model: model, settings: settings)
                .tabItem { Label("Nâng cao", systemImage: "gearshape.2") }
        }
        .frame(width: 580)
    }
}

// MARK: - Chung

private struct GeneralSettingsTab: View {
    @Bindable var model: BrowserModel
    @Bindable var settings: AppSettings
    @State private var defaultAppName = ""
    @State private var defaultAppMessage: String?
    @State private var isSettingDefault = false

    private static let imageTypes: [UTType] = [.jpeg, .png, .heic, .heif, .tiff, .gif, .webP, .bmp]

    var body: some View {
        Form {
            Section("Mở ảnh") {
                Picker("Khi mở một ảnh từ Finder", selection: $settings.openFileMode) {
                    ForEach(OpenFileMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
            }

            Section("Thư mục") {
                Picker("Sắp xếp theo", selection: $model.sortKey) {
                    ForEach(SortKey.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Sắp xếp tăng dần", isOn: $model.sortAscending)
                Toggle("Hiện cả ảnh trong thư mục con", isOn: $model.includeSubfolders)
            }

            Section {
                LabeledContent("Đang mở ảnh JPEG bằng", value: defaultAppName)
                HStack {
                    Button("Đặt ViePreview làm trình xem ảnh mặc định") { setAsDefault() }
                        .disabled(isSettingDefault)
                    if isSettingDefault { ProgressView().controlSize(.small) }
                }
                if let defaultAppMessage {
                    Text(defaultAppMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Trình xem mặc định")
            } footer: {
                Text("Áp dụng cho JPEG, PNG, HEIC, TIFF, GIF, WebP, BMP. Có thể đổi lại bất cứ lúc nào trong Finder → Lấy thông tin → Mở bằng.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 530)
        .onAppear(perform: refreshDefaultApp)
    }

    private func refreshDefaultApp() {
        if let url = NSWorkspace.shared.urlForApplication(toOpen: .jpeg) {
            defaultAppName = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
        } else {
            defaultAppName = "Chưa có"
        }
    }

    private func setAsDefault() {
        isSettingDefault = true
        defaultAppMessage = nil
        let appURL = Bundle.main.bundleURL
        Task {
            var failed = 0
            for type in Self.imageTypes {
                do {
                    try await NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: type)
                } catch {
                    failed += 1
                }
            }
            isSettingDefault = false
            refreshDefaultApp()
            defaultAppMessage = failed == 0
                ? "Đã đặt ViePreview làm trình xem mặc định."
                : "Không đặt được cho \(failed) định dạng."
        }
    }
}

// MARK: - Xem ảnh

private struct ViewerSettingsTab: View {
    @Bindable var model: BrowserModel
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("Khung xem ảnh") {
                Picker("Màu nền", selection: $settings.viewerBackground) {
                    ForEach(ViewerBackground.allCases) { background in
                        Label {
                            Text(background.title)
                        } icon: {
                            Image(nsImage: Self.swatch(background.nsColor))
                        }
                        .tag(background)
                    }
                }
                Toggle("Phóng to ảnh nhỏ cho vừa cửa sổ", isOn: $settings.upscaleSmallImages)
                Toggle("Hiện điểm ảnh sắc nét khi phóng to từ 300%", isOn: $settings.sharpPixelsWhenZoomed)
                Toggle("Giữ mức zoom và vị trí khi chuyển ảnh", isOn: $model.keepZoomOnNavigate)
                Toggle("Hiện dải ảnh phía dưới", isOn: $model.showFilmstrip)
                Toggle("Bật Live Text (bôi đen chữ trên ảnh)", isOn: $model.liveTextEnabled)
            }

            Section("Lưới thumbnail") {
                LabeledContent("Cỡ thumbnail") {
                    HStack {
                        Image(systemName: "photo").imageScale(.small)
                        Slider(value: $model.gridItemSize, in: BrowserModel.gridSizeRange)
                        Image(systemName: "photo").imageScale(.large)
                    }
                    .frame(width: 240)
                }
                Toggle("Hiện tên tệp dưới thumbnail", isOn: $settings.showFileNames)
            }

            Section("So sánh") {
                Toggle("Đồng bộ zoom và vị trí giữa các khung", isOn: $model.syncCompareZoom)
            }
        }
        .formStyle(.grouped)
        .frame(height: 520)
    }

    /// Ô màu nhỏ cho menu chọn nền.
    private static func swatch(_ color: NSColor) -> NSImage {
        let size = NSSize(width: 14, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 3, yRadius: 3)
            color.setFill()
            path.fill()
            NSColor.separatorColor.setStroke()
            path.stroke()
            return true
        }
        return image
    }
}

// MARK: - Chỉnh sửa

private struct EditorSettingsTab: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("Khi mở trình chỉnh sửa (⌘E)") {
                Picker("Công cụ", selection: $settings.defaultEditTool) {
                    ForEach(EditTool.allCases) { tool in
                        Label(tool.title, systemImage: tool.systemImage).tag(tool)
                    }
                }
                LabeledContent("Màu") {
                    HStack(spacing: 6) {
                        ForEach(Array(RGBAColor.palette.enumerated()), id: \.offset) { index, color in
                            Button {
                                settings.defaultEditColorIndex = index
                            } label: {
                                Circle()
                                    .fill(Color(cgColor: color.cgColor))
                                    .frame(width: 18, height: 18)
                                    .overlay {
                                        Circle().strokeBorder(
                                            index == settings.defaultEditColorIndex ? Color.accentColor : Color.secondary.opacity(0.5),
                                            lineWidth: index == settings.defaultEditColorIndex ? 2.5 : 1
                                        )
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                Picker("Cỡ nét", selection: $settings.defaultStrokeSize) {
                    ForEach(StrokeSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Picker("Khi bấm Lưu (⌘S)", selection: $settings.saveBehavior) {
                    ForEach(SaveBehavior.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.radioGroup)
                LabeledContent("Chất lượng JPEG / HEIC") {
                    HStack {
                        Slider(value: $settings.saveQuality, in: 0.5...1)
                        Text("\(Int((settings.saveQuality * 100).rounded()))%")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                    .frame(width: 240)
                }
                Toggle("Giữ metadata gốc (EXIF, GPS…) khi lưu", isOn: $settings.keepMetadataOnSave)
            } header: {
                Text("Lưu ảnh")
            } footer: {
                Text("PNG và TIFF luôn lưu không mất chất lượng. Ảnh RAW, GIF, WebP không ghi lại được nên luôn lưu thành bản sao.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 470)
    }
}

// MARK: - Xuất ảnh

@Observable
private final class PresetManager {
    private(set) var presets: [ExportPreset] = ExportPresetLibrary.load()

    func reload() {
        presets = ExportPresetLibrary.load()
    }

    func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let index = presets.firstIndex(where: { $0.id == id && !$0.isBuiltIn }) else { return }
        presets[index].name = trimmed
        persist()
    }

    @discardableResult
    func duplicate(_ id: UUID) -> UUID? {
        guard let source = presets.first(where: { $0.id == id }) else { return nil }
        let copy = ExportPreset(name: "\(source.name) (bản sao)", options: source.options)
        presets.append(copy)
        persist()
        return copy.id
    }

    func delete(_ id: UUID) {
        presets.removeAll { $0.id == id && !$0.isBuiltIn }
        persist()
    }

    private func persist() {
        ExportPresetLibrary.saveUserPresets(presets)
    }
}

private struct ExportSettingsTab: View {
    @Bindable var settings: AppSettings
    @State private var manager = PresetManager()
    @State private var selection: UUID?
    @State private var isRenaming = false
    @State private var newName = ""

    private var selected: ExportPreset? {
        manager.presets.first { $0.id == selection }
    }

    var body: some View {
        Form {
            Section {
                List(manager.presets, selection: $selection) { preset in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.name)
                            Text(preset.options.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if isDefault(preset) {
                            Text("Mặc định")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.2), in: Capsule())
                        }
                        if preset.isBuiltIn {
                            Text("Có sẵn")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(preset.id)
                }
                .frame(height: 210)

                HStack {
                    Button("Đặt làm mặc định") { settings.defaultPresetID = selection }
                        .disabled(selected == nil || selected.map(isDefault) == true)
                    Button("Nhân bản") { selection = manager.duplicate(selection!) }
                        .disabled(selected == nil)
                    Button("Đổi tên…") {
                        newName = selected?.name ?? ""
                        isRenaming = true
                    }
                    .disabled(selected?.isBuiltIn != false)
                    Spacer()
                    Button("Xóa", role: .destructive) {
                        guard let id = selection else { return }
                        if settings.defaultPresetID == id { settings.defaultPresetID = nil }
                        manager.delete(id)
                        selection = nil
                    }
                    .disabled(selected?.isBuiltIn != false)
                }
            } header: {
                Text("Preset xuất ảnh")
            } footer: {
                Text("Tạo preset mới: chỉnh tùy chọn trong Công cụ → Xuất hàng loạt… rồi bấm “Lưu thành preset”. Preset cũng dùng được trong app Phím tắt (hành động “Xuất ảnh theo preset”).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                TextField("Tên thư mục xuất", text: $settings.exportFolderName)
            } header: {
                Text("Thư mục xuất")
            } footer: {
                Text("Được tạo bên trong thư mục đang xem. Có thể chọn nơi khác ngay trong màn Xuất hàng loạt.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 520)
        .onAppear { manager.reload() }
        .alert("Đổi tên preset", isPresented: $isRenaming) {
            TextField("Tên preset", text: $newName)
            Button("Lưu") { if let id = selection { manager.rename(id, to: newName) } }
            Button("Hủy", role: .cancel) {}
        }
    }

    private func isDefault(_ preset: ExportPreset) -> Bool {
        if let id = settings.defaultPresetID, manager.presets.contains(where: { $0.id == id }) {
            return preset.id == id
        }
        return preset.id == manager.presets.first?.id
    }
}

// MARK: - Nâng cao

private struct AdvancedSettingsTab: View {
    @Bindable var model: BrowserModel
    @Bindable var settings: AppSettings
    @State private var cacheMessage: String?
    @State private var isConfirmingReset = false

    var body: some View {
        Form {
            Section {
                Picker("Bộ nhớ đệm ảnh gốc", selection: $settings.cacheLimit) {
                    ForEach(CacheLimit.allCases) { Text($0.title).tag($0) }
                }
                HStack {
                    Button("Xóa bộ nhớ đệm ảnh") {
                        ThumbnailProvider.shared.removeAll()
                        Task { await FullImageLoader.shared.removeAll() }
                        cacheMessage = "Đã xóa. Thumbnail và ảnh sẽ được nạp lại khi cần."
                    }
                    if let cacheMessage {
                        Text(cacheMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Bộ nhớ")
            } footer: {
                Text("Máy có \(ByteCountFormatter.string(fromByteCount: Int64(ProcessInfo.processInfo.physicalMemory), countStyle: .memory)) RAM. Bộ nhớ đệm lớn giúp chuyển ảnh nhanh hơn khi xem ảnh độ phân giải cao.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("Khôi phục cài đặt mặc định…", role: .destructive) { isConfirmingReset = true }
            } header: {
                Text("Khôi phục")
            } footer: {
                Text("Đưa mọi tùy chọn về mặc định. Không xóa preset bạn đã tạo và không đụng tới ảnh.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(height: 330)
        .confirmationDialog("Khôi phục cài đặt mặc định?", isPresented: $isConfirmingReset) {
            Button("Khôi phục", role: .destructive) {
                settings.resetToDefaults()
                model.resetPreferences()
            }
            Button("Hủy", role: .cancel) {}
        }
    }
}
