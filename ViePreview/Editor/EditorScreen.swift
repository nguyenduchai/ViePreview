import SwiftUI
import ViePreviewCore

/// Màn hình chỉnh sửa: thanh công cụ + vùng vẽ.
struct EditorScreen: View {
    @Bindable var editor: EditorModel

    var body: some View {
        VStack(spacing: 0) {
            EditorToolbar(editor: editor)
            Divider()
            EditorCanvas(editor: editor)
        }
    }
}

// MARK: - Thanh công cụ

private struct EditorToolbar: View {
    @Bindable var editor: EditorModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                Picker("Công cụ", selection: $editor.tool) {
                    ForEach(EditTool.allCases) { tool in
                        Image(systemName: tool.systemImage)
                            .help(tool.title)
                            .tag(tool)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                divider

                if editor.tool == .crop {
                    Picker("Tỉ lệ", selection: $editor.cropAspect) {
                        ForEach(CropAspect.allCases) { Text($0.title).tag($0) }
                    }
                    .fixedSize()
                    Button("Bỏ cắt") { editor.resetCrop() }
                    Button("Áp dụng") { editor.tool = .select }
                        .buttonStyle(.borderedProminent)
                        .help("Áp dụng vùng cắt (↩)")
                } else {
                    HStack(spacing: 4) {
                        ForEach(RGBAColor.palette, id: \.self) { color in
                            ColorSwatch(color: color, isSelected: color == editor.color) {
                                editor.color = color
                            }
                        }
                    }
                    Picker("Cỡ nét", selection: $editor.strokeSize) {
                        ForEach(StrokeSize.allCases) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .help("Cỡ nét và cỡ chữ")
                    if editor.selectedID != nil {
                        Button { editor.deleteSelected() } label: { Image(systemName: "trash") }
                            .help("Xóa chú thích đang chọn (⌫)")
                    }
                }

                divider

                ControlGroup {
                    Button { editor.apply(.rotateLeft) } label: { Image(systemName: "rotate.left") }
                        .help("Xoay trái (⌘L)")
                    Button { editor.apply(.rotateRight) } label: { Image(systemName: "rotate.right") }
                        .help("Xoay phải (⌘R)")
                    Button { editor.apply(.flipHorizontal) } label: { Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right") }
                        .help("Lật ngang")
                    Button { editor.apply(.flipVertical) } label: { Image(systemName: "arrow.up.and.down.righttriangle.up.righttriangle.down") }
                        .help("Lật dọc")
                }
                .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }

    private var divider: some View {
        Divider().frame(height: 20)
    }
}

private struct ColorSwatch: View {
    let color: RGBAColor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(cgColor: color.cgColor))
                .frame(width: 16, height: 16)
                .overlay {
                    Circle().strokeBorder(
                        isSelected ? Color.accentColor : Color.secondary.opacity(0.5),
                        lineWidth: isSelected ? 2.5 : 1
                    )
                }
                .padding(2)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Vùng vẽ

/// Quy đổi giữa toạ độ view và toạ độ pixel của ảnh.
struct CanvasLayout {
    let scale: CGFloat
    /// Vị trí (trong view) của pixel (0, 0) của ảnh.
    let imageOrigin: CGPoint
    /// Vùng ảnh đang hiển thị, tính trong view.
    let regionRect: CGRect

    init(viewSize: CGSize, imageSize: CGSize, region: CGRect, padding: CGFloat = 24) {
        let available = CGSize(width: max(viewSize.width - padding * 2, 10), height: max(viewSize.height - padding * 2, 10))
        let fit = min(available.width / max(region.width, 1), available.height / max(region.height, 1))
        scale = min(fit, 1)
        let regionSize = CGSize(width: region.width * scale, height: region.height * scale)
        let regionOrigin = CGPoint(x: (viewSize.width - regionSize.width) / 2, y: (viewSize.height - regionSize.height) / 2)
        imageOrigin = CGPoint(x: regionOrigin.x - region.minX * scale, y: regionOrigin.y - region.minY * scale)
        regionRect = CGRect(origin: regionOrigin, size: regionSize)
    }

    func toImage(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - imageOrigin.x) / scale, y: (point.y - imageOrigin.y) / scale)
    }

    func toView(_ point: CGPoint) -> CGPoint {
        CGPoint(x: imageOrigin.x + point.x * scale, y: imageOrigin.y + point.y * scale)
    }

    func toView(_ rect: CGRect) -> CGRect {
        CGRect(origin: toView(rect.origin), size: CGSize(width: rect.width * scale, height: rect.height * scale))
    }
}

private struct EditorCanvas: View {
    @Bindable var editor: EditorModel
    @State private var drag: DragInfo?
    @FocusState private var textFocused: Bool

    private enum Mode {
        case none, shape, move
        case cropNew(previous: CGRect?)
        case cropMove(original: CGRect)
        case cropResize(anchor: CGPoint)
    }

    private struct DragInfo {
        var start: CGPoint
        var last: CGPoint
        var mode: Mode
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = CanvasLayout(viewSize: geometry.size, imageSize: editor.imageSize, region: editor.visibleRegion)
            ZStack(alignment: .topLeading) {
                drawingLayer(layout: layout, size: geometry.size)
                    .contentShape(Rectangle())
                    .gesture(dragGesture(layout: layout))

                if let annotation = editor.editingAnnotation, case let .text(origin, _, fontSize) = annotation.kind {
                    textEditor(color: annotation.color, fontSize: fontSize * layout.scale, at: layout.toView(origin))
                }
            }
        }
        .background(Color(nsColor: AppSettings.shared.viewerBackground.nsColor))
        .clipped()
    }

    // MARK: Vẽ

    private func drawingLayer(layout: CanvasLayout, size: CGSize) -> some View {
        let imageSize = editor.imageSize
        let annotations = editor.displayAnnotations
        let base = editor.base
        return ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Image(decorative: base, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: imageSize.width * layout.scale, height: imageSize.height * layout.scale)
                    .offset(x: layout.imageOrigin.x, y: layout.imageOrigin.y)
                Canvas { context, _ in
                    context.withCGContext { cg in
                        cg.translateBy(x: layout.imageOrigin.x, y: layout.imageOrigin.y)
                        cg.scaleBy(x: layout.scale, y: layout.scale)
                        AnnotationRenderer.shared.draw(annotations, base: base, in: cg)
                    }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .mask(alignment: .topLeading) {
                Rectangle()
                    .frame(width: layout.regionRect.width, height: layout.regionRect.height)
                    .offset(x: layout.regionRect.minX, y: layout.regionRect.minY)
            }

            Canvas { context, _ in
                drawOverlays(in: &context, layout: layout)
            }
            .allowsHitTesting(false)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func drawOverlays(in context: inout GraphicsContext, layout: CanvasLayout) {
        // Khung chọn
        if let selected = editor.selectedAnnotation, editor.editingTextID == nil {
            let rect = layout.toView(selected.bounds).insetBy(dx: -4, dy: -4)
            context.stroke(Path(rect), with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
        }
        // Bản nháp vùng làm mờ: khung tạm (làm mờ thật được vẽ khi thả chuột).
        if let draft = editor.draft, draft.isRedaction {
            let rect = layout.toView(draft.bounds)
            context.fill(Path(rect), with: .color(.gray.opacity(0.35)))
            context.stroke(Path(rect), with: .color(.white), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        }
        // Công cụ cắt
        if editor.tool == .crop, let crop = editor.cropDraft {
            let full = layout.toView(editor.fullRect)
            let rect = layout.toView(crop)
            var dim = Path(full)
            dim.addRect(rect)
            context.fill(dim, with: .color(.black.opacity(0.5)), style: FillStyle(eoFill: true))
            context.stroke(Path(rect), with: .color(.white), lineWidth: 1.5)
            var thirds = Path()
            for i in 1...2 {
                let x = rect.minX + rect.width * CGFloat(i) / 3
                let y = rect.minY + rect.height * CGFloat(i) / 3
                thirds.move(to: CGPoint(x: x, y: rect.minY)); thirds.addLine(to: CGPoint(x: x, y: rect.maxY))
                thirds.move(to: CGPoint(x: rect.minX, y: y)); thirds.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            context.stroke(thirds, with: .color(.white.opacity(0.45)), lineWidth: 0.75)
            for corner in Self.corners(of: rect) {
                let handle = CGRect(x: corner.x - 5, y: corner.y - 5, width: 10, height: 10)
                context.fill(Path(handle), with: .color(.white))
                context.stroke(Path(handle), with: .color(.black.opacity(0.6)), lineWidth: 1)
            }
            // Kích thước vùng cắt
            let label = Text("\(Int(crop.width)) × \(Int(crop.height))")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
            context.draw(label, at: CGPoint(x: rect.midX, y: max(rect.minY - 12, 10)))
        }
    }

    private static func corners(of rect: CGRect) -> [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)]
    }

    // MARK: Gõ chữ

    private func textEditor(color: RGBAColor, fontSize: CGFloat, at origin: CGPoint) -> some View {
        TextField("Nhập chữ…", text: $editor.editingText, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: max(fontSize, 11), weight: .bold))
            .foregroundStyle(Color(cgColor: color.cgColor))
            .lineLimit(1...10)
            .padding(4)
            .frame(minWidth: 160, alignment: .leading)
            .fixedSize()
            .background(Color.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor, lineWidth: 1))
            .offset(x: origin.x - 4, y: origin.y - 4)
            .focused($textFocused)
            .onAppear { textFocused = true }
            .onSubmit { editor.commitText() }
            .onChange(of: textFocused) { _, focused in
                if !focused { editor.commitText() }
            }
    }

    // MARK: Thao tác chuột

    private func dragGesture(layout: CanvasLayout) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let point = layout.toImage(value.location)
                if drag == nil {
                    let start = layout.toImage(value.startLocation)
                    drag = DragInfo(start: start, last: start, mode: beginMode(at: start, layout: layout))
                }
                update(to: point)
            }
            .onEnded { value in
                let isClick = hypot(value.translation.width, value.translation.height) < 4
                finish(at: layout.toImage(value.location), isClick: isClick, layout: layout)
                drag = nil
            }
    }

    private func beginMode(at point: CGPoint, layout: CanvasLayout) -> Mode {
        if editor.editingTextID != nil {
            editor.commitText()
        }
        switch editor.tool {
        case .select:
            if let hit = editor.annotation(at: point, tolerance: 6 / layout.scale) {
                editor.selectedID = hit.id
                editor.beginMove()
                return .move
            }
            editor.selectedID = nil
            return .none
        case .crop:
            guard let crop = editor.cropDraft else { return .cropNew(previous: nil) }
            let tolerance = 12 / layout.scale
            let corners = Self.corners(of: crop)
            if let index = corners.firstIndex(where: { hypot($0.x - point.x, $0.y - point.y) <= tolerance }) {
                return .cropResize(anchor: corners[3 - index]) // góc đối diện
            }
            if crop.contains(point) { return .cropMove(original: crop) }
            return .cropNew(previous: crop)
        case .text, .step:
            return .none
        default:
            return .shape
        }
    }

    private func update(to point: CGPoint) {
        guard var info = drag else { return }
        switch info.mode {
        case .move:
            editor.moveSelected(by: CGSize(width: point.x - info.last.x, height: point.y - info.last.y))
        case .shape:
            editor.draft = editor.makeShape(from: info.start, to: point)
        case .cropNew:
            editor.cropDraft = constrainedCrop(anchor: clamp(info.start), to: point)
        case let .cropResize(anchor):
            editor.cropDraft = constrainedCrop(anchor: anchor, to: point)
        case let .cropMove(original):
            let full = editor.fullRect
            var rect = original.offsetBy(dx: point.x - info.start.x, dy: point.y - info.start.y)
            rect.origin.x = min(max(rect.origin.x, 0), full.width - rect.width)
            rect.origin.y = min(max(rect.origin.y, 0), full.height - rect.height)
            editor.cropDraft = rect
        case .none:
            break
        }
        info.last = point
        drag = info
    }

    private func finish(at point: CGPoint, isClick: Bool, layout: CanvasLayout) {
        guard let info = drag else { return }
        switch info.mode {
        case .shape:
            if !isClick, let draft = editor.draft {
                editor.add(draft)
            } else if let hit = editor.annotation(at: info.start, tolerance: 6 / layout.scale) {
                editor.selectedID = hit.id
            }
            editor.draft = nil
        case .none:
            guard isClick else { break }
            if editor.tool == .text {
                if let hit = editor.annotation(at: info.start, tolerance: 4 / layout.scale), case .text = hit.kind {
                    editor.editText(hit)
                } else {
                    editor.beginText(at: info.start)
                }
            } else if editor.tool == .step {
                editor.addStep(at: info.start)
            }
        case let .cropNew(previous):
            if isClick || (editor.cropDraft.map { $0.width < 4 || $0.height < 4 } ?? true) {
                editor.cropDraft = previous
            }
        case .move, .cropMove, .cropResize:
            break
        }
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        let full = editor.fullRect
        return CGPoint(x: min(max(point.x, 0), full.width), y: min(max(point.y, 0), full.height))
    }

    /// Khung cắt từ điểm neo tới điểm kéo, giữ trong ảnh và theo tỉ lệ đã chọn.
    private func constrainedCrop(anchor: CGPoint, to point: CGPoint) -> CGRect {
        let p = clamp(point)
        var width = abs(p.x - anchor.x)
        var height = abs(p.y - anchor.y)
        if let ratio = editor.cropAspect.ratio(for: editor.imageSize), width > 0, height > 0 {
            if width / height > ratio { width = height * ratio } else { height = width / ratio }
        }
        let x = p.x >= anchor.x ? anchor.x : anchor.x - width
        let y = p.y >= anchor.y ? anchor.y : anchor.y - height
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
