import AppKit
import SwiftUI
import ViePreviewCore

/// Thanh menu và phím tắt.
/// Các phím tắt một phím (←→, Space, C…) bị tắt khi đang chỉnh sửa để không cướp ký tự khi gõ chữ.
struct AppCommands: Commands {
    @Bindable var model: BrowserModel

    private var browsing: Bool { !model.isEditing }
    private var editor: EditorModel? { model.editor }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Mở…") { model.presentOpenPanel() }
                .keyboardShortcut("o")
                .disabled(model.isEditing)
        }

        CommandGroup(replacing: .saveItem) {
            Button("Lưu") { model.saveEdits() }
                .keyboardShortcut("s")
                .disabled(!model.isEditing || model.isBusy)
            Button("Lưu bản sao…") { model.saveEditsAsCopy() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!model.isEditing || model.isBusy)
            Divider()
            Button("Chuyển vào Thùng rác") { model.trashSelection() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!browsing || model.currentFile == nil)
        }

        CommandGroup(replacing: .undoRedo) {
            Button(model.undoTitle) { model.undo() }
                .keyboardShortcut("z")
                .disabled(!model.canUndo || model.isTypingText)
            Button(model.redoTitle) { model.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo || model.isTypingText)
        }

        CommandGroup(replacing: .pasteboard) {
            Button("Cắt") { Self.send(#selector(NSText.cut(_:))) }
                .keyboardShortcut("x")
                .disabled(!model.isTypingText)
            Button("Sao chép") {
                if model.isTypingText { Self.send(#selector(NSText.copy(_:))) } else { model.copyImage() }
            }
            .keyboardShortcut("c")
            .disabled(model.currentFile == nil && !model.isTypingText)
            Button("Dán") { Self.send(#selector(NSText.paste(_:))) }
                .keyboardShortcut("v")
                .disabled(!model.isTypingText)
            Button("Chọn tất cả") {
                if model.isTypingText { Self.send(#selector(NSText.selectAll(_:))) } else { model.selectAll() }
            }
            .keyboardShortcut("a")
            .disabled(!model.isTypingText && model.viewMode != .grid)
            Divider()
            Button("Sao chép chữ trong ảnh (OCR)") { model.copyRecognizedText() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model.currentFile == nil || model.isBusy || model.isTypingText)
        }

        CommandGroup(before: .toolbar) {
            Button(model.viewMode == .grid ? "Xem từng ảnh" : "Xem dạng lưới") { model.toggleViewMode() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(!browsing || (model.files.isEmpty && model.viewMode != .compare))
            Button(model.viewMode == .compare ? "Thoát so sánh" : "So sánh ảnh") { model.toggleCompare() }
                .keyboardShortcut("c", modifiers: [])
                .disabled(!browsing || (model.files.count < 2 && model.viewMode != .compare))
            Toggle("Đồng bộ zoom khi so sánh", isOn: $model.syncCompareZoom)
            Toggle("Live Text", isOn: $model.liveTextEnabled)
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Divider()
            Button("Phóng to") { model.zoomIn() }
                .keyboardShortcut("=")
                .disabled(!browsing || model.files.isEmpty)
            Button("Thu nhỏ") { model.zoomOut() }
                .keyboardShortcut("-")
                .disabled(!browsing || model.files.isEmpty)
            Button("Kích thước thật") { model.activeViewer.actualSize() }
                .keyboardShortcut("0")
                .disabled(model.viewMode != .single && model.viewMode != .compare)
            Button("Vừa cửa sổ") { model.activeViewer.zoomToFit() }
                .keyboardShortcut("9")
                .disabled(model.viewMode != .single && model.viewMode != .compare)
            Toggle("Giữ mức zoom khi chuyển ảnh", isOn: $model.keepZoomOnNavigate)
            Divider()
            Picker("Sắp xếp theo", selection: $model.sortKey) {
                ForEach(SortKey.allCases) { Text($0.title).tag($0) }
            }
            Toggle("Sắp xếp tăng dần", isOn: $model.sortAscending)
            Toggle("Bao gồm thư mục con", isOn: $model.includeSubfolders)
                .disabled(!browsing)
            Divider()
            Toggle("Hiện dải ảnh", isOn: $model.showFilmstrip)
            Button(model.showInspector ? "Ẩn Inspector" : "Hiện Inspector") { model.showInspector.toggle() }
                .keyboardShortcut("i")
            Divider()
        }

        CommandMenu("Công cụ") {
            let typing = model.isTypingText
            Button("Chỉnh sửa ảnh") { model.startEditing() }
                .keyboardShortcut("e")
                .disabled(model.isEditing || model.currentFile == nil || model.isBusy)
            Divider()
            Button("Xuất hàng loạt…") { model.showBatchExport() }
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(model.isEditing || model.files.isEmpty)
            Button("Đổi tên hàng loạt…") { model.showBatchRename() }
                .keyboardShortcut("r", modifiers: [.command, .option])
                .disabled(model.isEditing || model.files.isEmpty || model.isBusy)
            Divider()
            if let editor {
                Picker("Công cụ", selection: Binding(get: { editor.tool }, set: { editor.tool = $0 })) {
                    ForEach(EditTool.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                }
                Divider()
                Button("Xoay trái") { editor.apply(.rotateLeft) }
                    .keyboardShortcut("l")
                    .disabled(typing)
                Button("Xoay phải") { editor.apply(.rotateRight) }
                    .keyboardShortcut("r")
                    .disabled(typing)
                Button("Lật ngang") { editor.apply(.flipHorizontal) }
                    .disabled(typing)
                Button("Lật dọc") { editor.apply(.flipVertical) }
                    .disabled(typing)
                Divider()
                Button("Áp dụng vùng cắt") { editor.tool = .select }
                    .keyboardShortcut(.return, modifiers: [])
                    .disabled(editor.tool != .crop)
                Button("Xóa chú thích") { editor.deleteSelected() }
                    .keyboardShortcut(.delete, modifiers: [])
                    .disabled(editor.selectedID == nil || typing)
            }
        }

        CommandMenu("Đi") {
            Button("Ảnh trước") { model.selectPrevious() }
                .keyboardShortcut(.leftArrow, modifiers: [])
                .disabled(!browsing || (model.files.isEmpty && model.viewMode != .compare))
            Button("Ảnh tiếp theo") { model.selectNext() }
                .keyboardShortcut(.rightArrow, modifiers: [])
                .disabled(!browsing || (model.files.isEmpty && model.viewMode != .compare))
            Button("Ảnh đầu tiên") { model.selectFirst() }
                .keyboardShortcut(.home, modifiers: [])
                .disabled(!browsing || model.files.isEmpty)
            Button("Ảnh cuối cùng") { model.selectLast() }
                .keyboardShortcut(.end, modifiers: [])
                .disabled(!browsing || model.files.isEmpty)
            Divider()
            Button("Xem ảnh đang chọn") { model.enterSingleView() }
                .keyboardShortcut(.return, modifiers: [])
                .disabled(model.viewMode != .grid || model.currentFile == nil)
            Button(model.isEditing ? "Thoát chỉnh sửa" : "Quay lại") { model.goBack() }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(model.viewMode == .grid)
            Divider()
            Button("Hiện trong Finder") { model.revealCurrentInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model.currentFile == nil)
        }
    }

    private static func send(_ action: Selector) {
        NSApp.sendAction(action, to: nil, from: nil)
    }
}
