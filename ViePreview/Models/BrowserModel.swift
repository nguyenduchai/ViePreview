import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import ViePreviewCore

enum ViewMode {
    case grid, single, compare, edit
}

/// Trạng thái của cửa sổ duyệt ảnh: thư mục, danh sách ảnh, lựa chọn, chế độ xem.
@Observable
final class BrowserModel {
    static let shared = BrowserModel()

    private(set) var folderURL: URL?
    private(set) var files: [ImageFile] = []
    private(set) var isScanning = false
    private(set) var toast: Toast?
    var errorMessage: String?
    var isConfirmingDiscardEdits = false
    private(set) var editor: EditorModel?
    private(set) var isBusy = false
    var batchExport: BatchExportModel?
    var batchRename: BatchRenameModel?
    var liveTextEnabled = false {
        didSet { Defaults.set(liveTextEnabled, .liveText) }
    }

    /// Ảnh chính đang chọn trong danh sách.
    var selectedIndex: Int? {
        didSet {
            guard oldValue != selectedIndex else { return }
            if !isApplyingMultiSelection {
                selectedURLs = currentListFile.map { [$0.url] } ?? []
            }
            prefetchNeighbors()
        }
    }

    /// Các ảnh đang chọn trong lưới (⌘-click / ⇧-click), luôn gồm ảnh chính.
    private(set) var selectedURLs: Set<URL> = []

    var viewMode: ViewMode = .grid {
        didSet { if viewMode == .single { prefetchNeighbors() } }
    }

    // So sánh
    private(set) var compareURLs: [URL] = []
    var compareActiveIndex = 0 {
        didSet { syncListSelectionToCompare() }
    }
    let zoomSync = ZoomSyncGroup()

    // Tùy chọn được ghi nhớ giữa các lần mở app.
    var sortKey: SortKey = .name {
        didSet { Defaults.set(sortKey.rawValue, .sortKey); applySort() }
    }
    var sortAscending = true {
        didSet { Defaults.set(sortAscending, .sortAscending); applySort() }
    }
    var includeSubfolders = false {
        didSet {
            Defaults.set(includeSubfolders, .includeSubfolders)
            if oldValue != includeSubfolders { rescan() }
        }
    }
    var keepZoomOnNavigate = false {
        didSet { Defaults.set(keepZoomOnNavigate, .keepZoom) }
    }
    var showFilmstrip = true {
        didSet { Defaults.set(showFilmstrip, .showFilmstrip) }
    }
    var showInspector = false {
        didSet { Defaults.set(showInspector, .showInspector) }
    }
    var gridItemSize: CGFloat = 160 {
        didSet { Defaults.set(Double(gridItemSize), .gridItemSize) }
    }
    var syncCompareZoom = true {
        didSet { Defaults.set(syncCompareZoom, .syncCompareZoom); zoomSync.isEnabled = syncCompareZoom }
    }

    let viewer = ViewerController()
    private(set) var undoVersion = 0

    @ObservationIgnored private var allFiles: [ImageFile] = []
    @ObservationIgnored private var fileByURL: [URL: ImageFile] = [:]
    @ObservationIgnored private var compareControllers: [URL: ViewerController] = [:]
    @ObservationIgnored private var modeBeforeCompare: ViewMode = .grid
    @ObservationIgnored private var modeBeforeEdit: ViewMode = .single
    @ObservationIgnored private var isApplyingMultiSelection = false
    @ObservationIgnored private var watcher: DirectoryWatcher?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var rescanTask: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private let undoManager: UndoManager = {
        let manager = UndoManager()
        manager.groupsByEvent = false
        manager.levelsOfUndo = 200
        return manager
    }()

    init() {
        let d = UserDefaults.standard
        sortKey = d.string(forKey: Defaults.Key.sortKey.rawValue).flatMap(SortKey.init(rawValue:)) ?? .name
        sortAscending = d.object(forKey: Defaults.Key.sortAscending.rawValue) as? Bool ?? true
        includeSubfolders = d.bool(forKey: Defaults.Key.includeSubfolders.rawValue)
        keepZoomOnNavigate = d.bool(forKey: Defaults.Key.keepZoom.rawValue)
        showFilmstrip = d.object(forKey: Defaults.Key.showFilmstrip.rawValue) as? Bool ?? true
        showInspector = d.bool(forKey: Defaults.Key.showInspector.rawValue)
        syncCompareZoom = d.object(forKey: Defaults.Key.syncCompareZoom.rawValue) as? Bool ?? true
        liveTextEnabled = d.bool(forKey: Defaults.Key.liveText.rawValue)
        zoomSync.isEnabled = syncCompareZoom
        let size = d.double(forKey: Defaults.Key.gridItemSize.rawValue)
        gridItemSize = size > 0 ? size : 160
    }

    /// Đưa các tùy chọn duyệt ảnh về mặc định (Cài đặt → Nâng cao).
    func resetPreferences() {
        sortKey = .name
        sortAscending = true
        includeSubfolders = false
        keepZoomOnNavigate = false
        showFilmstrip = true
        showInspector = false
        gridItemSize = 160
        syncCompareZoom = true
        liveTextEnabled = false
    }

    // MARK: - Ảnh hiện tại

    /// Ảnh chính trong danh sách.
    var currentListFile: ImageFile? {
        guard let index = selectedIndex, files.indices.contains(index) else { return nil }
        return files[index]
    }

    /// Ảnh đang được thao tác: ở chế độ so sánh là khung đang chọn.
    var currentFile: ImageFile? {
        switch viewMode {
        case .compare: compareActiveFile
        case .edit: editor?.file ?? currentListFile
        case .grid, .single: currentListFile
        }
    }

    var isEditing: Bool { viewMode == .edit }
    /// Đang gõ chữ trong trình chỉnh sửa: tắt các phím tắt một phím để không cướp ký tự.
    var isTypingText: Bool { editor?.editingTextID != nil }

    /// Bộ điều khiển zoom đang nhận lệnh từ menu/toolbar.
    var activeViewer: ViewerController {
        if viewMode == .compare, let file = compareActiveFile { return compareController(for: file.url) }
        return viewer
    }

    // MARK: - Mở tệp / thư mục

    func open(_ urls: [URL]) {
        if let first = urls.first { open(first) }
    }

    func open(_ url: URL) {
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
        compareURLs = []
        if isDirectory {
            load(folder: url, selecting: nil)
        } else {
            load(folder: url.deletingLastPathComponent(), selecting: url)
        }
    }

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .folder]
        panel.message = "Chọn một ảnh hoặc một thư mục ảnh"
        panel.prompt = "Mở"
        if panel.runModal() == .OK, let url = panel.url {
            open(url)
        }
    }

    private func load(folder: URL, selecting target: URL?) {
        folderURL = folder
        errorMessage = nil
        startWatching(folder)

        if let target, let file = FolderScanner.imageFile(at: target) {
            // Hiện ngay ảnh được mở, không đợi quét xong cả thư mục.
            setAllFiles([file])
            files = [file]
            selectedIndex = 0
            viewMode = AppSettings.shared.openFileMode == .single ? .single : .grid
        } else {
            setAllFiles([])
            files = []
            selectedIndex = nil
            viewMode = .grid
        }
        scan(selecting: target)
    }

    private func rescan(selecting target: URL? = nil) {
        guard folderURL != nil else { return }
        scan(selecting: target ?? currentListFile?.url)
    }

    private func scan(selecting target: URL?) {
        guard let folder = folderURL else { return }
        scanTask?.cancel()
        isScanning = true
        let includeSubfolders = includeSubfolders
        scanTask = Task {
            do {
                let scanned = try await FolderScanner.scan(folder: folder, includeSubfolders: includeSubfolders)
                guard !Task.isCancelled else { return }
                setAllFiles(scanned)
                applySort(keeping: target)
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = "Không đọc được thư mục “\(folder.lastPathComponent)”: \(error.localizedDescription)"
            }
            isScanning = false
        }
    }

    private func setAllFiles(_ newFiles: [ImageFile]) {
        allFiles = newFiles
        fileByURL = Dictionary(newFiles.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
        // Bỏ khỏi so sánh những ảnh không còn tồn tại.
        if !compareURLs.isEmpty {
            let remaining = compareURLs.filter { fileByURL[$0] != nil }
            if remaining != compareURLs { updateCompareURLs(remaining) }
        }
    }

    private func applySort(keeping target: URL? = nil) {
        let keep = target ?? currentListFile?.url
        files = FolderScanner.sorted(allFiles, by: sortKey, ascending: sortAscending)

        let visible = Set(files.map(\.url))
        let previousMulti = selectedURLs.intersection(visible)
        isApplyingMultiSelection = true
        if let keep, let index = files.firstIndex(where: { $0.url == keep }) {
            selectedIndex = index
        } else if files.isEmpty {
            selectedIndex = nil
        } else {
            // Ảnh đang xem bị xóa: chọn ảnh ở cùng vị trí (tức ảnh kế tiếp).
            selectedIndex = min(selectedIndex ?? 0, files.count - 1)
        }
        isApplyingMultiSelection = false
        var selection = previousMulti.count > 1 ? previousMulti : []
        if let current = currentListFile { selection.insert(current.url) }
        selectedURLs = selection

        if files.isEmpty && viewMode == .single { viewMode = .grid }
        prefetchNeighbors()
    }

    private func startWatching(_ folder: URL) {
        watcher = DirectoryWatcher(url: folder) { [weak self] in
            Task { @MainActor in self?.scheduleRescan() }
        }
    }

    private func scheduleRescan() {
        rescanTask?.cancel()
        rescanTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            rescan()
        }
    }

    // MARK: - Lựa chọn & điều hướng

    /// Lưới báo lựa chọn mới (một hoặc nhiều ảnh).
    func updateGridSelection(primary: Int, all: Set<Int>) {
        isApplyingMultiSelection = true
        selectedIndex = primary
        isApplyingMultiSelection = false
        var urls = Set(all.compactMap { files.indices.contains($0) ? files[$0].url : nil })
        if let current = currentListFile { urls.insert(current.url) }
        selectedURLs = urls
    }

    func select(index: Int) {
        guard files.indices.contains(index) else { return }
        if selectedIndex == index {
            selectedURLs = [files[index].url]
        } else {
            selectedIndex = index
        }
    }

    func selectNext() {
        viewMode == .compare ? moveCompareActive(by: 1) : move(by: 1)
    }

    func selectPrevious() {
        viewMode == .compare ? moveCompareActive(by: -1) : move(by: -1)
    }

    func selectFirst() {
        if viewMode == .compare { compareActiveIndex = 0 } else if !files.isEmpty { selectedIndex = 0 }
    }

    func selectLast() {
        if viewMode == .compare {
            compareActiveIndex = max(compareURLs.count - 1, 0)
        } else if !files.isEmpty {
            selectedIndex = files.count - 1
        }
    }

    private func move(by delta: Int) {
        guard !files.isEmpty else { return }
        let target = (selectedIndex ?? (delta > 0 ? -1 : files.count)) + delta
        let clamped = min(max(target, 0), files.count - 1)
        if clamped == selectedIndex {
            selectedURLs = [files[clamped].url] // bỏ chọn nhiều khi dùng phím mũi tên
        } else {
            selectedIndex = clamped
        }
    }

    func toggleViewMode() {
        switch viewMode {
        case .grid: enterSingleView()
        case .single: viewMode = .grid
        case .compare:
            syncListSelectionToCompare()
            viewMode = currentListFile == nil ? .grid : .single
        case .edit:
            break
        }
    }

    /// ⌘A trong lưới: chọn mọi ảnh.
    func selectAll() {
        guard viewMode == .grid, !files.isEmpty else { return }
        if selectedIndex == nil { selectedIndex = 0 }
        selectedURLs = Set(files.map(\.url))
    }

    func enterSingleView() {
        guard !files.isEmpty else { return }
        if selectedIndex == nil { selectedIndex = 0 }
        viewMode = .single
    }

    /// Esc: thoát so sánh hoặc quay lại lưới.
    func goBack() {
        switch viewMode {
        case .compare: exitCompare()
        case .single: viewMode = .grid
        case .grid: break
        case .edit:
            if let editor, editor.editingTextID != nil {
                editor.commitText()
            } else if let editor, editor.tool == .crop {
                editor.tool = .select
            } else {
                cancelEditing()
            }
        }
    }

    func revealCurrentInFinder() {
        guard let url = currentFile?.url else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - So sánh

    var compareFiles: [ImageFile] {
        compareURLs.compactMap { fileByURL[$0] }
    }

    var compareActiveFile: ImageFile? {
        guard compareURLs.indices.contains(compareActiveIndex) else { return nil }
        return fileByURL[compareURLs[compareActiveIndex]]
    }

    func compareController(for url: URL) -> ViewerController {
        if let controller = compareControllers[url] { return controller }
        let controller = ViewerController()
        compareControllers[url] = controller
        return controller
    }

    /// C: so sánh các ảnh đang chọn (2–4), hoặc ảnh hiện tại với ảnh kế tiếp.
    func toggleCompare() {
        if viewMode == .compare { exitCompare() } else { enterCompare() }
    }

    func enterCompare() {
        var urls: [URL] = []
        if viewMode == .grid, selectedURLs.count >= 2 {
            urls = Array(files.filter { selectedURLs.contains($0.url) }.prefix(4).map(\.url))
        } else if let index = selectedIndex, files.count >= 2 {
            let start = index + 1 < files.count ? index : index - 1
            urls = files[start...(start + 1)].map(\.url)
        }
        guard urls.count >= 2 else {
            show(Toast("Cần ít nhất 2 ảnh để so sánh", systemImage: "rectangle.split.2x1"))
            return
        }
        modeBeforeCompare = viewMode
        compareControllers = compareControllers.filter { urls.contains($0.key) }
        compareURLs = urls
        compareActiveIndex = currentListFile.flatMap { urls.firstIndex(of: $0.url) } ?? 0
        viewMode = .compare
    }

    func exitCompare() {
        guard viewMode == .compare else { return }
        syncListSelectionToCompare()
        viewMode = modeBeforeCompare == .single && currentListFile != nil ? .single : .grid
    }

    private func moveCompareActive(by delta: Int) {
        guard !compareURLs.isEmpty else { return }
        compareActiveIndex = (compareActiveIndex + delta + compareURLs.count) % compareURLs.count
    }

    private func updateCompareURLs(_ urls: [URL]) {
        compareURLs = urls
        compareActiveIndex = min(compareActiveIndex, max(urls.count - 1, 0))
        if urls.count < 2 && viewMode == .compare {
            viewMode = currentListFile == nil ? .grid : modeBeforeCompare == .single ? .single : .grid
        }
    }

    private func syncListSelectionToCompare() {
        guard viewMode == .compare, let file = compareActiveFile,
              let index = files.firstIndex(where: { $0.url == file.url }) else { return }
        selectedIndex = index
    }

    // MARK: - Thùng rác

    /// Ảnh nhận lệnh ⌘⌫: khung đang chọn (so sánh), ảnh đang xem, hoặc mọi ảnh đang chọn trong lưới.
    private var actionTargets: [ImageFile] {
        switch viewMode {
        case .compare:
            return compareActiveFile.map { [$0] } ?? []
        case .single:
            return currentListFile.map { [$0] } ?? []
        case .grid:
            if selectedURLs.count > 1 { return files.filter { selectedURLs.contains($0.url) } }
            return currentListFile.map { [$0] } ?? []
        case .edit:
            return []
        }
    }

    func trashSelection() {
        let urls = actionTargets.map(\.url)
        guard !urls.isEmpty else { return }
        Task { await trash(urls, actionName: "chuyển vào Thùng rác") }
    }

    private func trash(_ urls: [URL], actionName: String) async {
        let result = await FileTrash.trash(urls)
        handleTrashResult(result, actionName: actionName)
        if !result.moved.isEmpty {
            let count = result.moved.count
            show(Toast(
                count == 1 ? "Đã chuyển vào Thùng rác · ⌘Z để hoàn tác" : "Đã chuyển \(count) ảnh vào Thùng rác · ⌘Z để hoàn tác",
                systemImage: "trash"
            ))
        }
    }

    private func handleTrashResult(_ result: TrashResult, actionName: String) {
        if !result.moved.isEmpty {
            removeFromList(Set(result.moved.map(\.original)))
            let moved = result.moved
            registerUndo(actionName) { model in
                model.restoreTrashed(moved, actionName: actionName)
            }
        }
        if !result.failed.isEmpty {
            errorMessage = "Không chuyển được \(result.failed.count) ảnh vào Thùng rác."
        }
    }

    /// Chạy trong lúc hoàn tác: đưa tệp về chỗ cũ (đồng bộ để đăng ký "làm lại" đúng chỗ).
    private func restoreTrashed(_ items: [TrashedItem], actionName: String) {
        let result = FileTrash.restoreSync(items)
        let restored = result.restored
        registerUndo(actionName) { model in
            model.handleTrashResult(FileTrash.trashSync(restored), actionName: actionName)
        }
        if !result.failed.isEmpty {
            errorMessage = "Không khôi phục được \(result.failed.count) ảnh (tệp đã bị xóa khỏi Thùng rác hoặc trùng tên)."
        }
        if !restored.isEmpty {
            show(Toast(restored.count == 1 ? "Đã khôi phục ảnh" : "Đã khôi phục \(restored.count) ảnh", systemImage: "arrow.uturn.backward"))
            rescan(selecting: restored.first)
        }
    }

    private func removeFromList(_ urls: Set<URL>) {
        setAllFiles(allFiles.filter { !urls.contains($0.url) })
        applySort()
    }

    // MARK: - Hoàn tác

    var canUndo: Bool {
        if let editor { return editor.canUndo }
        _ = undoVersion
        return undoManager.canUndo
    }

    var canRedo: Bool {
        if let editor { return editor.canRedo }
        _ = undoVersion
        return undoManager.canRedo
    }

    var undoTitle: String {
        if editor != nil { return "Hoàn tác chỉnh sửa" }
        _ = undoVersion
        return undoManager.canUndo ? "Hoàn tác \(undoManager.undoActionName)" : "Hoàn tác"
    }

    var redoTitle: String {
        if editor != nil { return "Làm lại chỉnh sửa" }
        _ = undoVersion
        return undoManager.canRedo ? "Làm lại \(undoManager.redoActionName)" : "Làm lại"
    }

    func undo() {
        if let editor { editor.undo(); return }
        guard undoManager.canUndo else { return }
        undoManager.undo()
        undoVersion += 1
    }

    func redo() {
        if let editor { editor.redo(); return }
        guard undoManager.canRedo else { return }
        undoManager.redo()
        undoVersion += 1
    }

    private func registerUndo(_ actionName: String, _ handler: @escaping @MainActor @Sendable (BrowserModel) -> Void) {
        undoManager.beginUndoGrouping()
        undoManager.registerUndo(withTarget: self) { model in
            MainActor.assumeIsolated { handler(model) }
        }
        undoManager.setActionName(actionName)
        undoManager.endUndoGrouping()
        undoVersion += 1
    }

    // MARK: - Thông báo

    func show(_ toast: Toast) {
        self.toast = toast
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(toast.text.count > 24 ? 2.5 : 1.2))
            guard !Task.isCancelled else { return }
            self.toast = nil
        }
    }

    // MARK: - Zoom (lưới: đổi cỡ thumbnail, xem ảnh/so sánh: phóng to/thu nhỏ)

    static let gridSizeRange: ClosedRange<CGFloat> = 80...400

    func zoomIn() {
        switch viewMode {
        case .grid: gridItemSize = min(gridItemSize * 1.25, Self.gridSizeRange.upperBound)
        case .single, .compare: activeViewer.zoomIn()
        case .edit: break
        }
    }

    func zoomOut() {
        switch viewMode {
        case .grid: gridItemSize = max(gridItemSize / 1.25, Self.gridSizeRange.lowerBound)
        case .single, .compare: activeViewer.zoomOut()
        case .edit: break
        }
    }

    // MARK: - Chỉnh sửa ảnh

    /// ⌘E: mở trình chỉnh sửa cho ảnh hiện tại.
    func startEditing() {
        guard !isEditing, let file = currentFile else { return }
        if let index = files.firstIndex(where: { $0.url == file.url }) { selectedIndex = index }
        isBusy = true
        Task {
            let image = await FullImageLoader.shared.image(for: file)
            isBusy = false
            guard let image else {
                errorMessage = "Không mở được “\(file.name)” để chỉnh sửa."
                return
            }
            modeBeforeEdit = viewMode == .grid ? .grid : .single
            editor = EditorModel(file: file, base: image)
            viewMode = .edit
        }
    }

    func cancelEditing() {
        guard let editor else { return }
        editor.commitText()
        if editor.isDirty {
            isConfirmingDiscardEdits = true
        } else {
            finishEditing()
        }
    }

    func finishEditing() {
        editor = nil
        viewMode = modeBeforeEdit == .grid || currentListFile == nil ? .grid : .single
    }

    /// ⌘S: ghi đè tệp gốc; bản gốc vào Thùng rác. Định dạng không ghi lại được thì chuyển sang "Lưu bản sao".
    func saveEdits() {
        guard let editor else { return }
        let settings = AppSettings.shared
        guard settings.saveBehavior == .overwrite, let format = ExportFormat(contentType: editor.file.contentType) else {
            saveEditsAsCopy()
            return
        }
        let file = editor.file
        let quality = settings.saveQuality
        let keepMetadata = settings.keepMetadataOnSave
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                guard let image = await editor.renderResult() else { throw ImageExportError.encodingFailed }
                let metadata = keepMetadata ? SourceMetadata.read(from: file.url) : nil
                let data = try await ImageExporter.encode(image, format: format, quality: quality, metadata: metadata)
                _ = try await SafeReplace.replace(file.url, with: data)
                show(Toast("Đã lưu · bản gốc nằm trong Thùng rác", systemImage: "checkmark.circle"))
                finishEditing()
                rescan(selecting: file.url)
            } catch {
                errorMessage = "Không lưu được ảnh: \(error.localizedDescription)"
            }
        }
    }

    /// ⇧⌘S: lưu thành tệp mới, chọn định dạng và chất lượng.
    func saveEditsAsCopy() {
        guard let editor else { return }
        let file = editor.file
        guard let choice = SavePanel.run(for: file) else { return }
        let keepMetadata = AppSettings.shared.keepMetadataOnSave
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                guard let image = await editor.renderResult() else { throw ImageExportError.encodingFailed }
                let metadata = keepMetadata ? SourceMetadata.read(from: file.url) : nil
                let data = try await ImageExporter.encode(image, format: choice.format, quality: choice.quality, metadata: metadata)
                try await SafeReplace.write(data, to: choice.url)
                show(Toast("Đã lưu “\(choice.url.lastPathComponent)”", systemImage: "checkmark.circle"))
                finishEditing()
                if choice.url.deletingLastPathComponent() == folderURL { rescan(selecting: choice.url) }
            } catch {
                errorMessage = "Không lưu được ảnh: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Hàng loạt

    /// Ảnh cho thao tác hàng loạt: các ảnh đang chọn trong lưới (nếu chọn từ 2 ảnh), không thì mọi ảnh đang hiện.
    var batchTargets: [ImageFile] {
        if viewMode == .grid, selectedURLs.count > 1 {
            return files.filter { selectedURLs.contains($0.url) }
        }
        return files
    }

    func showBatchExport() {
        guard let folder = folderURL, !batchTargets.isEmpty, !isEditing else { return }
        batchExport = BatchExportModel(files: batchTargets, sourceFolder: folder)
    }

    func closeBatchExport() {
        batchExport?.stopAll()
        batchExport = nil
    }

    func showBatchRename() {
        guard !batchTargets.isEmpty, !isEditing else { return }
        batchRename = BatchRenameModel(files: batchTargets)
    }

    func applyRename(_ plan: [RenamePlanItem]) {
        batchRename = nil
        let count = plan.filter(\.isChanged).count
        guard count > 0 else { return }
        isBusy = true
        Task {
            let outcome = await BatchRenamer.applyAsync(plan)
            isBusy = false
            handleRename(outcome, actionName: "đổi tên \(count) ảnh")
        }
    }

    /// Đăng ký hoàn tác (đổi lại tên cũ) và cập nhật danh sách.
    private func handleRename(_ outcome: RenameOutcome, actionName: String) {
        if !outcome.renamed.isEmpty {
            let renamed = outcome.renamed
            registerUndo(actionName) { model in
                model.handleRename(BatchRenamer.apply(BatchRenamer.reversed(renamed)), actionName: actionName)
            }
            show(Toast("Đã đổi tên \(renamed.count) ảnh · ⌘Z để hoàn tác", systemImage: "character.cursor.ibeam"))
            let mapping = Dictionary(renamed.map { ($0.source, $0.destination) }, uniquingKeysWith: { a, _ in a })
            let current = currentListFile?.url
            rescan(selecting: current.flatMap { mapping[$0] } ?? current)
        }
        if !outcome.failed.isEmpty {
            errorMessage = "Không đổi tên được \(outcome.failed.count) ảnh."
        }
    }

    // MARK: - Sao chép

    /// ⌘C: trong trình chỉnh sửa sao chép ảnh đã sửa; ngoài ra sao chép tệp ảnh đang chọn.
    func copyImage() {
        if let editor {
            Task {
                guard let image = await editor.renderResult(),
                      let png = try? await ImageExporter.encode(image, format: .png, quality: 1, metadata: nil)
                else { return }
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setData(png, forType: .png)
                show(Toast("Đã sao chép ảnh đã chỉnh sửa", systemImage: "doc.on.doc"))
            }
            return
        }
        let targets = viewMode == .grid && selectedURLs.count > 1
            ? files.filter { selectedURLs.contains($0.url) }
            : (currentFile.map { [$0] } ?? [])
        guard !targets.isEmpty else { return }
        let items: [NSPasteboardItem] = targets.map { file in
            let item = NSPasteboardItem()
            item.setString(file.url.absoluteString, forType: .fileURL)
            if targets.count == 1, let type = file.contentType, let data = try? Data(contentsOf: file.url) {
                item.setData(data, forType: NSPasteboard.PasteboardType(type.identifier))
            }
            return item
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        show(Toast(targets.count == 1 ? "Đã sao chép ảnh" : "Đã sao chép \(targets.count) ảnh", systemImage: "doc.on.doc"))
    }

    /// ⇧⌘C: nhận dạng chữ trong ảnh (OCR) và sao chép.
    func copyRecognizedText() {
        guard let file = currentFile, !isBusy else { return }
        let editor = editor
        isBusy = true
        show(Toast("Đang nhận dạng chữ…", systemImage: "text.viewfinder"))
        Task {
            defer { isBusy = false }
            let image: CGImage? = if let editor {
                await editor.renderResult()
            } else {
                await FullImageLoader.shared.image(for: file)
            }
            guard let image else { return }
            do {
                let lines = try await TextRecognizer.recognizeText(in: image)
                guard !lines.isEmpty else {
                    show(Toast("Không tìm thấy chữ trong ảnh", systemImage: "text.badge.xmark"))
                    return
                }
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
                show(Toast("Đã sao chép \(lines.count) dòng chữ", systemImage: "doc.on.clipboard"))
            } catch {
                errorMessage = "Không nhận dạng được chữ: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Prefetch

    private func prefetchNeighbors() {
        guard viewMode == .single, let index = selectedIndex else { return }
        let neighbors = [index + 1, index - 1, index + 2, index - 2]
            .filter(files.indices.contains)
            .map { files[$0] }
        Task { await FullImageLoader.shared.prefetch(neighbors) }
    }
}

// MARK: - UserDefaults

private enum Defaults {
    enum Key: String {
        case sortKey, sortAscending, includeSubfolders, keepZoom, showFilmstrip, showInspector, gridItemSize
        case syncCompareZoom, liveText
    }

    static func set(_ value: Any, _ key: Key) {
        UserDefaults.standard.set(value, forKey: key.rawValue)
    }
}
