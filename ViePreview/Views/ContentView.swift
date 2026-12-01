import SwiftUI
import ViePreviewCore

struct ContentView: View {
    @Bindable var model: BrowserModel

    var body: some View {
        content
            .frame(minWidth: 640, minHeight: 420)
            .inspector(isPresented: $model.showInspector) {
                InspectorView(file: model.currentFile)
                    .inspectorColumnWidth(min: 240, ideal: 290, max: 420)
            }
            .toolbar { toolbarContent }
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
            .dropDestination(for: URL.self) { urls, _ in
                guard !urls.isEmpty else { return false }
                model.open(urls)
                return true
            }
            .overlay(alignment: .bottom) {
                if let toast = model.toast {
                    ToastView(toast: toast)
                        .padding(.bottom, 110)
                        .transition(.opacity)
                        .id(toast.id)
                }
            }
            .animation(.easeOut(duration: 0.15), value: model.toast)
            .overlay(alignment: .topTrailing) {
                if model.isBusy {
                    ProgressView().controlSize(.small).padding(12)
                }
            }
            .sheet(item: $model.batchExport) { batch in
                BatchExportSheet(model: batch) { model.closeBatchExport() }
            }
            .sheet(item: $model.batchRename) { rename in
                BatchRenameSheet(
                    model: rename,
                    onCancel: { model.batchRename = nil },
                    onApply: { model.applyRename($0) }
                )
            }
            .confirmationDialog("Bỏ các thay đổi chưa lưu?", isPresented: $model.isConfirmingDiscardEdits) {
                Button("Bỏ thay đổi", role: .destructive) { model.finishEditing() }
                Button("Tiếp tục sửa", role: .cancel) {}
            } message: {
                Text("Các chú thích, vùng cắt và phép xoay chưa lưu sẽ mất.")
            }
            .alert(
                "Có lỗi",
                isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.folderURL == nil {
            EmptyStateView { model.presentOpenPanel() }
        } else if model.viewMode == .edit, let editor = model.editor {
            EditorScreen(editor: editor)
        } else if model.viewMode == .compare {
            CompareScreen(model: model)
        } else if model.files.isEmpty {
            if model.isScanning {
                ProgressView("Đang đọc thư mục…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(
                    "Không có ảnh",
                    systemImage: "photo.on.rectangle",
                    description: Text("Thư mục này không chứa ảnh nào được hỗ trợ.")
                )
            }
        } else {
            switch model.viewMode {
            case .grid, .compare, .edit:
                ThumbnailCollection(
                    files: model.files,
                    selectedIndex: model.selectedIndex,
                    selectedURLs: model.selectedURLs,
                    itemSize: model.gridItemSize,
                    style: .grid,
                    showsNames: AppSettings.shared.showFileNames,
                    onSelectionChange: { primary, all in model.updateGridSelection(primary: primary, all: all) },
                    onActivate: { index in
                        model.select(index: index)
                        model.enterSingleView()
                    }
                )
            case .single:
                ViewerScreen(model: model)
            }
        }
    }

    private var title: String {
        switch model.viewMode {
        case .single: model.currentFile?.name ?? "ViePreview"
        case .grid: model.folderURL?.lastPathComponent ?? "ViePreview"
        case .compare: "So sánh \(model.compareURLs.count) ảnh"
        case .edit: model.editor.map { "Chỉnh sửa · \($0.file.name)" } ?? "Chỉnh sửa"
        }
    }

    private var subtitle: String {
        guard model.folderURL != nil, !model.files.isEmpty else { return "" }
        switch model.viewMode {
        case .single:
            guard let index = model.selectedIndex else { return "" }
            return "\(index + 1) / \(model.files.count)"
        case .grid:
            let selected = model.selectedURLs.count
            return selected > 1 ? "\(model.files.count) ảnh · đã chọn \(selected)" : "\(model.files.count) ảnh"
        case .compare:
            return model.currentFile?.name ?? ""
        case .edit:
            guard let editor = model.editor else { return "" }
            let size = editor.visibleRegion.size
            return "\(Int(size.width)) × \(Int(size.height)) px" + (editor.isDirty ? " · đã sửa" : "")
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if model.isEditing {
            editingToolbar
        } else {
            browsingToolbar
        }
    }

    @ToolbarContentBuilder
    private var editingToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Hủy") { model.cancelEditing() }
                .help("Thoát mà không lưu (Esc)")
            Button { model.copyImage() } label: { Label("Sao chép", systemImage: "doc.on.doc") }
                .help("Sao chép ảnh đã sửa (⌘C)")
            Button("Lưu bản sao…") { model.saveEditsAsCopy() }
                .help("Lưu thành tệp mới (⇧⌘S)")
            Button("Lưu") { model.saveEdits() }
                .buttonStyle(.borderedProminent)
                .help("Ghi đè tệp gốc; bản gốc được chuyển vào Thùng rác (⌘S)")
                .disabled(model.isBusy)
            Button {
                model.showInspector.toggle()
            } label: {
                Label("Inspector", systemImage: "info.circle")
            }
            .help("Thông tin ảnh (⌘I)")
        }
    }

    @ToolbarContentBuilder
    private var browsingToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                model.toggleViewMode()
            } label: {
                Label(
                    model.viewMode == .grid ? "Xem từng ảnh" : "Xem dạng lưới",
                    systemImage: model.viewMode == .grid ? "photo" : "square.grid.2x2"
                )
            }
            .help(model.viewMode == .grid ? "Xem từng ảnh (Space)" : "Xem dạng lưới (Space)")
            .disabled(model.files.isEmpty)
        }

        ToolbarItemGroup(placement: .primaryAction) {
            if model.viewMode == .grid {
                Slider(value: $model.gridItemSize, in: BrowserModel.gridSizeRange) {
                    Label("Cỡ thumbnail", systemImage: "square.resize")
                }
                .frame(width: 120)
                .help("Cỡ thumbnail (⌘= / ⌘−)")
                .disabled(model.files.isEmpty)
            } else {
                ControlGroup {
                    Button { model.zoomOut() } label: { Label("Thu nhỏ", systemImage: "minus.magnifyingglass") }
                        .help("Thu nhỏ (⌘−)")
                    Button { model.activeViewer.toggleFitOrActual() } label: {
                        Text(model.activeViewer.zoomPercentText).monospacedDigit().frame(minWidth: 44)
                    }
                    .help("Bấm để chuyển Vừa cửa sổ ↔ 100% (⌘9 / ⌘0)")
                    Button { model.zoomIn() } label: { Label("Phóng to", systemImage: "plus.magnifyingglass") }
                        .help("Phóng to (⌘=)")
                }
            }

            if model.viewMode == .single {
                Toggle(isOn: $model.liveTextEnabled) {
                    Label("Live Text", systemImage: "text.viewfinder")
                }
                .toggleStyle(.button)
                .help("Live Text: bôi đen và sao chép chữ trên ảnh (⇧⌘T)")
            }

            Button { model.startEditing() } label: {
                Label("Chỉnh sửa", systemImage: "pencil.tip.crop.circle")
            }
            .help("Cắt, vẽ chú thích, làm mờ (⌘E)")
            .disabled(model.currentFile == nil || model.isBusy)

            Menu {
                Button("Xuất hàng loạt… (\(model.batchTargets.count) ảnh)") { model.showBatchExport() }
                Button("Đổi tên hàng loạt… (\(model.batchTargets.count) ảnh)") { model.showBatchRename() }
            } label: {
                Label("Hàng loạt", systemImage: "square.stack.3d.down.right")
            }
            .help("Xuất / đổi tên nhiều ảnh: các ảnh đang chọn, hoặc tất cả ảnh đang hiện")
            .disabled(model.files.isEmpty)

            Button { model.toggleCompare() } label: {
                Label("So sánh", systemImage: "rectangle.split.2x1")
            }
            .help("So sánh 2–4 ảnh (C)")
            .disabled(model.files.count < 2 && model.viewMode != .compare)


            Menu {
                Picker("Sắp xếp theo", selection: $model.sortKey) {
                    ForEach(SortKey.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                Divider()
                Toggle("Tăng dần", isOn: $model.sortAscending)
            } label: {
                Label("Sắp xếp", systemImage: "arrow.up.arrow.down")
            }
            .help("Sắp xếp")

            Button {
                model.showInspector.toggle()
            } label: {
                Label("Inspector", systemImage: "info.circle")
            }
            .help("Thông tin ảnh (⌘I)")
        }
    }
}

struct EmptyStateView: View {
    var onOpen: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(.secondary)
            Text("Kéo thả ảnh hoặc thư mục vào đây")
                .font(.title3)
            Text("hoặc mở bằng ⌘O")
                .foregroundStyle(.secondary)
            Button("Mở…", action: onOpen)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
