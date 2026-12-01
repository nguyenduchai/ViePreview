import CoreGraphics
import Foundation
import Observation
import ViePreviewCore

enum EditTool: String, CaseIterable, Identifiable {
    case select, crop, arrow, rectangle, ellipse, highlight, text, step, blur, pixelate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: "Chọn / di chuyển"
        case .crop: "Cắt ảnh"
        case .arrow: "Mũi tên"
        case .rectangle: "Khung chữ nhật"
        case .ellipse: "Hình elip"
        case .highlight: "Bút đánh dấu"
        case .text: "Chữ"
        case .step: "Số thứ tự"
        case .blur: "Làm mờ"
        case .pixelate: "Che pixel"
        }
    }

    var systemImage: String {
        switch self {
        case .select: "cursorarrow"
        case .crop: "crop"
        case .arrow: "arrow.up.right"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .highlight: "highlighter"
        case .text: "textformat"
        case .step: "1.circle"
        case .blur: "drop.halffull"
        case .pixelate: "checkerboard.rectangle"
        }
    }
}

enum CropAspect: String, CaseIterable, Identifiable {
    case free, original, square, fourThree, sixteenNine, nineSixteen

    var id: String { rawValue }

    var title: String {
        switch self {
        case .free: "Tự do"
        case .original: "Theo ảnh gốc"
        case .square: "1:1"
        case .fourThree: "4:3"
        case .sixteenNine: "16:9"
        case .nineSixteen: "9:16"
        }
    }

    /// Tỉ lệ rộng/cao; nil = tự do.
    func ratio(for imageSize: CGSize) -> CGFloat? {
        switch self {
        case .free: nil
        case .original: imageSize.width / max(imageSize.height, 1)
        case .square: 1
        case .fourThree: 4 / 3
        case .sixteenNine: 16 / 9
        case .nineSixteen: 9 / 16
        }
    }
}

enum StrokeSize: String, CaseIterable, Identifiable {
    case small, medium, large

    var id: String { rawValue }
    var title: String {
        switch self {
        case .small: "Nhỏ"
        case .medium: "Vừa"
        case .large: "Lớn"
        }
    }

    var multiplier: CGFloat {
        switch self {
        case .small: 1
        case .medium: 1.8
        case .large: 3
        }
    }
}

/// Trạng thái chỉnh sửa một ảnh: ảnh nền (đã xoay/lật), chú thích, vùng cắt, công cụ, hoàn tác.
@Observable
final class EditorModel {
    let file: ImageFile
    private(set) var base: CGImage
    private(set) var document = EditDocument()
    private(set) var isDirty = false

    var tool: EditTool = .arrow {
        didSet {
            guard oldValue != tool else { return }
            commitText()
            if oldValue == .crop { applyCropDraft() }
            if tool == .crop { cropDraft = document.crop ?? fullRect }
            if tool != .select { selectedID = nil }
        }
    }

    var color: RGBAColor = .red {
        didSet { updateSelected { $0.color = color } }
    }

    var strokeSize: StrokeSize = .medium {
        didSet { updateSelected { $0.lineWidth = lineWidth } }
    }

    var cropAspect: CropAspect = .free {
        didSet {
            guard let draft = cropDraft, let ratio = cropAspect.ratio(for: imageSize) else { return }
            cropDraft = Self.fit(ratio: ratio, in: draft)
        }
    }

    var selectedID: UUID?
    private(set) var editingTextID: UUID?
    var editingText = ""
    /// Chú thích đang được kéo để vẽ (chưa thêm vào tài liệu).
    var draft: Annotation?
    /// Vùng cắt đang chỉnh trong công cụ Cắt.
    var cropDraft: CGRect?

    private struct Snapshot {
        let base: CGImage
        let document: EditDocument
    }

    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    init(file: ImageFile, base: CGImage) {
        self.file = file
        self.base = base
        let settings = AppSettings.shared
        tool = settings.defaultEditTool
        color = settings.defaultEditColor
        strokeSize = settings.defaultStrokeSize
        if tool == .crop { cropDraft = CGRect(x: 0, y: 0, width: base.width, height: base.height) }
    }

    // MARK: - Kích thước

    var imageSize: CGSize { CGSize(width: base.width, height: base.height) }
    var fullRect: CGRect { CGRect(origin: .zero, size: imageSize) }

    /// Vùng ảnh đang hiển thị: cả ảnh khi đang cắt, còn lại là vùng đã cắt.
    var visibleRegion: CGRect {
        tool == .crop ? fullRect : (document.crop ?? fullRect)
    }

    /// Đơn vị kích thước tương đối với ảnh: nét vẽ trông giống nhau trên ảnh nhỏ lẫn ảnh 6K.
    private var unit: CGFloat { max(1, max(imageSize.width, imageSize.height) / 1000) }
    var lineWidth: CGFloat { 3 * unit * strokeSize.multiplier }
    var fontSize: CGFloat { 16 * unit * strokeSize.multiplier }
    var stepRadius: CGFloat { 11 * unit * strokeSize.multiplier }

    var nextStepNumber: Int {
        let numbers = document.annotations.compactMap { annotation -> Int? in
            if case let .step(_, number, _) = annotation.kind { return number }
            return nil
        }
        return (numbers.max() ?? 0) + 1
    }

    /// Chú thích cần vẽ: tất cả trừ ô chữ đang gõ, cộng bản nháp (trừ vùng làm mờ, vẽ bằng khung tạm).
    var displayAnnotations: [Annotation] {
        var list = document.annotations.filter { $0.id != editingTextID }
        if let draft, !draft.isRedaction { list.append(draft) }
        return list
    }

    var selectedAnnotation: Annotation? {
        document.annotations.first { $0.id == selectedID }
    }

    var editingAnnotation: Annotation? {
        document.annotations.first { $0.id == editingTextID }
    }

    // MARK: - Hoàn tác

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    private func pushUndo() {
        undoStack.append(Snapshot(base: base, document: document))
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
        isDirty = true
    }

    func undo() {
        commitText()
        guard let snapshot = undoStack.popLast() else { return }
        redoStack.append(Snapshot(base: base, document: document))
        restore(snapshot)
    }

    func redo() {
        guard let snapshot = redoStack.popLast() else { return }
        undoStack.append(Snapshot(base: base, document: document))
        restore(snapshot)
    }

    private func restore(_ snapshot: Snapshot) {
        base = snapshot.base
        document = snapshot.document
        selectedID = nil
        if tool == .crop { cropDraft = document.crop ?? fullRect }
        isDirty = true
    }

    // MARK: - Chú thích

    func add(_ annotation: Annotation) {
        pushUndo()
        document.annotations.append(annotation)
        selectedID = annotation.id
    }

    func deleteSelected() {
        guard let id = selectedID else { return }
        pushUndo()
        document.annotations.removeAll { $0.id == id }
        selectedID = nil
    }

    /// Chú thích trên cùng tại một điểm.
    func annotation(at point: CGPoint, tolerance: CGFloat) -> Annotation? {
        document.annotations.last { $0.contains(point, tolerance: tolerance) }
    }

    func beginMove() {
        pushUndo()
    }

    func moveSelected(by delta: CGSize) {
        guard let id = selectedID, let index = document.annotations.firstIndex(where: { $0.id == id }) else { return }
        document.annotations[index] = document.annotations[index].offsetBy(dx: delta.width, dy: delta.height)
    }

    private func updateSelected(_ change: (inout Annotation) -> Void) {
        guard let id = selectedID, let index = document.annotations.firstIndex(where: { $0.id == id }) else { return }
        var annotation = document.annotations[index]
        change(&annotation)
        guard annotation != document.annotations[index] else { return }
        pushUndo()
        document.annotations[index] = annotation
    }

    /// Tạo chú thích theo công cụ hiện tại từ hai điểm kéo.
    func makeShape(from start: CGPoint, to end: CGPoint) -> Annotation? {
        let rect = Annotation.rect(start, end)
        let kind: Annotation.Kind
        switch tool {
        case .arrow: kind = .arrow(from: start, to: end)
        case .rectangle: kind = .rectangle(rect)
        case .ellipse: kind = .ellipse(rect)
        case .highlight: kind = .highlight(rect)
        case .blur: kind = .blur(rect)
        case .pixelate: kind = .pixelate(rect)
        default: return nil
        }
        let shapeColor = tool == .highlight && color == .red ? RGBAColor.yellow : color
        return Annotation(kind: kind, color: shapeColor, lineWidth: lineWidth)
    }

    func addStep(at point: CGPoint) {
        add(Annotation(kind: .step(center: point, number: nextStepNumber, radius: stepRadius), color: color, lineWidth: lineWidth))
    }

    // MARK: - Chữ

    func beginText(at point: CGPoint) {
        commitText()
        pushUndo()
        let annotation = Annotation(kind: .text(origin: point, string: "", fontSize: fontSize), color: color, lineWidth: lineWidth)
        document.annotations.append(annotation)
        editingTextID = annotation.id
        editingText = ""
        selectedID = annotation.id
    }

    func editText(_ annotation: Annotation) {
        guard case let .text(_, string, _) = annotation.kind else { return }
        commitText()
        pushUndo()
        editingTextID = annotation.id
        editingText = string
        selectedID = annotation.id
    }

    /// Kết thúc gõ chữ: ô trống thì bỏ đi (và bỏ luôn bước hoàn tác vừa tạo).
    func commitText() {
        guard let id = editingTextID, let index = document.annotations.firstIndex(where: { $0.id == id }) else {
            editingTextID = nil
            return
        }
        editingTextID = nil
        let trimmed = editingText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            document.annotations.remove(at: index)
            if let snapshot = undoStack.popLast() { document = snapshot.document }
            selectedID = nil
        } else if case let .text(origin, _, size) = document.annotations[index].kind {
            document.annotations[index].kind = .text(origin: origin, string: editingText, fontSize: size)
        }
    }

    // MARK: - Cắt

    func applyCropDraft() {
        guard let draft = cropDraft?.integral.intersection(fullRect), !draft.isNull, draft.width >= 4, draft.height >= 4 else {
            return
        }
        let newCrop: CGRect? = draft == fullRect ? nil : draft
        guard newCrop != document.crop else { return }
        pushUndo()
        document.crop = newCrop
    }

    func resetCrop() {
        cropDraft = fullRect
        if document.crop != nil {
            pushUndo()
            document.crop = nil
        }
    }

    /// Hình chữ nhật lớn nhất theo tỉ lệ, đặt giữa khung cho trước.
    static func fit(ratio: CGFloat, in rect: CGRect) -> CGRect {
        var size = rect.size
        if size.width / max(size.height, 1) > ratio {
            size.width = size.height * ratio
        } else {
            size.height = size.width / ratio
        }
        return CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: - Xoay / lật

    func apply(_ operation: OrientationOperation) {
        commitText()
        if tool == .crop { applyCropDraft() }
        guard let newBase = AnnotationRenderer.shared.apply(operation, to: base) else { return }
        pushUndo()
        document = document.applying(operation, imageSize: imageSize)
        base = newBase
        selectedID = nil
        if tool == .crop { cropDraft = document.crop ?? fullRect }
    }

    // MARK: - Xuất

    /// Ảnh kết quả (đã áp dụng mọi chỉnh sửa).
    func renderResult() async -> CGImage? {
        commitText()
        if tool == .crop { applyCropDraft() }
        return await AnnotationRenderer.shared.renderAsync(base: base, document: document)
    }
}
