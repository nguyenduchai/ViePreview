import AppKit

/// Khung xem ảnh: NSScrollView có sẵn pinch-zoom mượt, căn giữa ảnh, kéo để di chuyển.
final class ImageScrollView: NSScrollView {
    enum ZoomBehavior {
        /// Vừa cửa sổ.
        case fit
        /// Giữ mức zoom và vị trí tương đối hiện tại (nếu đang ở chế độ vừa cửa sổ thì vẫn vừa cửa sổ).
        case keep
    }

    /// Trạng thái khung nhìn, dùng để đồng bộ giữa các khung khi so sánh.
    struct Viewport {
        var isFit: Bool
        /// Mức zoom so với mức "vừa cửa sổ" của chính ảnh đó (ảnh khác kích thước vẫn đồng bộ đúng).
        var relativeZoom: CGFloat
        /// Tâm vùng đang nhìn, tính theo tỉ lệ 0…1 của ảnh.
        var center: CGPoint
    }

    let canvas = ImageCanvasView()
    private(set) var isFitMode = true
    private var allowsUpscale = false
    private var sharpPixels = true
    var onZoomChange: ((CGFloat, Bool) -> Void)?
    var onViewportChange: (() -> Void)?
    /// Dùng riêng cho lớp Live Text phủ trên ảnh.
    var onViewportChangeForOverlay: (() -> Void)?
    var onMouseDown: (() -> Void)?

    var hasImage: Bool { canvas.frame.width > 0 && canvas.frame.height > 0 }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        let clipView = CenteringClipView()
        clipView.drawsBackground = false
        clipView.postsBoundsChangedNotifications = true
        contentView = clipView
        documentView = canvas

        hasHorizontalScroller = true
        hasVerticalScroller = true
        autohidesScrollers = true
        borderType = .noBorder
        drawsBackground = true
        backgroundColor = .underPageBackgroundColor
        allowsMagnification = true
        minMagnification = 0.01
        maxMagnification = 32

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(liveMagnifyWillStart(_:)),
                           name: NSScrollView.willStartLiveMagnifyNotification, object: self)
        center.addObserver(self, selector: #selector(liveMagnifyDidEnd(_:)),
                           name: NSScrollView.didEndLiveMagnifyNotification, object: self)
        center.addObserver(self, selector: #selector(boundsDidChange(_:)),
                           name: NSView.boundsDidChangeNotification, object: clipView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: - Hiển thị ảnh

    /// - Parameters:
    ///   - image: ảnh cần vẽ (có thể là thumbnail tạm trong lúc chờ ảnh gốc).
    ///   - logicalSize: kích thước pixel thật của ảnh gốc; mặc định lấy từ `image`.
    func display(_ image: CGImage?, logicalSize: CGSize? = nil, zoom: ZoomBehavior) {
        let newSize = logicalSize ?? image.map { CGSize(width: $0.width, height: $0.height) } ?? .zero
        let oldSize = canvas.frame.size
        let relativeCenter = relativeVisibleCenter()
        let oldMagnification = magnification

        canvas.image = image
        if newSize != oldSize {
            canvas.frame = CGRect(origin: .zero, size: newSize)
        }

        switch zoom {
        case .fit:
            zoomToFit()
        case .keep:
            if isFitMode {
                zoomToFit()
            } else if newSize != oldSize {
                magnification = oldMagnification
                scroll(toRelativeCenter: relativeCenter)
            }
        }
        reportZoom()
    }

    // MARK: - Zoom

    /// Mức zoom để cả ảnh nằm vừa khung (ảnh nhỏ chỉ được phóng to khi bật trong Cài đặt).
    var fitMagnification: CGFloat {
        let size = canvas.frame.size
        guard size.width > 0, size.height > 0 else { return 1 }
        let available = contentSize
        let fit = min(available.width / size.width, available.height / size.height)
        return allowsUpscale ? min(fit, maxMagnification) : min(fit, 1)
    }

    /// Áp dụng cài đặt hiển thị (nền, phóng to ảnh nhỏ, điểm ảnh sắc nét).
    func apply(appearance: ViewerAppearance) {
        if backgroundColor != appearance.background { backgroundColor = appearance.background }
        let upscaleChanged = allowsUpscale != appearance.allowsUpscale
        allowsUpscale = appearance.allowsUpscale
        sharpPixels = appearance.sharpPixels
        if upscaleChanged && isFitMode { zoomToFit() } else { reportZoom() }
    }

    func zoomToFit() {
        isFitMode = true
        guard hasImage else { reportZoom(); return }
        let target = fitMagnification
        if abs(magnification - target) > 0.0001 {
            magnification = target
        }
        reportZoom()
    }

    func actualSize(centeredAt point: NSPoint? = nil) {
        setZoom(1, centeredAt: point)
    }

    func zoom(by factor: CGFloat) {
        setZoom(magnification * factor, centeredAt: nil)
    }

    /// Double-click: vừa cửa sổ ↔ 100% tại điểm bấm.
    func toggleZoom(at point: NSPoint) {
        if isFitMode {
            setZoom(magnification >= 0.999 ? 2 : 1, centeredAt: point)
        } else {
            zoomToFit()
        }
    }

    private func setZoom(_ value: CGFloat, centeredAt point: NSPoint?) {
        isFitMode = false
        let clamped = min(max(value, minMagnification), maxMagnification)
        let visible = documentVisibleRect
        let center = point ?? NSPoint(x: visible.midX, y: visible.midY)
        setMagnification(clamped, centeredAt: center)
        reportZoom()
    }

    @objc private func liveMagnifyWillStart(_ notification: Notification) {
        isFitMode = false
    }

    @objc private func liveMagnifyDidEnd(_ notification: Notification) {
        isFitMode = false
        reportZoom()
    }

    @objc private func boundsDidChange(_ notification: Notification) {
        onViewportChange?()
        onViewportChangeForOverlay?()
    }

    private func reportZoom() {
        // Phóng to nhiều thì hiện pixel sắc nét để soi chi tiết.
        canvas.layer?.magnificationFilter = sharpPixels && magnification >= 3 ? .nearest : .linear
        onZoomChange?(magnification, isFitMode)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if isFitMode { zoomToFit() }
        onViewportChangeForOverlay?()
    }

    // MARK: - Đồng bộ khung nhìn

    func viewport() -> Viewport {
        Viewport(isFit: isFitMode, relativeZoom: magnification / fitMagnification, center: relativeVisibleCenter())
    }

    func apply(_ viewport: Viewport) {
        guard hasImage else { return }
        if viewport.isFit {
            zoomToFit()
            return
        }
        isFitMode = false
        let target = min(max(fitMagnification * viewport.relativeZoom, minMagnification), maxMagnification)
        if abs(magnification - target) > 0.0001 {
            magnification = target
        }
        scroll(toRelativeCenter: viewport.center)
        reportZoom()
    }

    // MARK: - Chuột

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        super.mouseDown(with: event)
    }

    func pan(with event: NSEvent) {
        var origin = contentView.bounds.origin
        origin.x -= event.deltaX / magnification
        origin.y -= event.deltaY / magnification
        let constrained = contentView.constrainBoundsRect(NSRect(origin: origin, size: contentView.bounds.size))
        contentView.scroll(to: constrained.origin)
        reflectScrolledClipView(contentView)
    }

    func relativeVisibleCenter() -> CGPoint {
        let size = canvas.frame.size
        guard size.width > 0, size.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        let visible = documentVisibleRect
        return CGPoint(x: visible.midX / size.width, y: visible.midY / size.height)
    }

    private func scroll(toRelativeCenter center: CGPoint) {
        let size = canvas.frame.size
        let visible = documentVisibleRect.size
        let origin = NSPoint(
            x: center.x * size.width - visible.width / 2,
            y: center.y * size.height - visible.height / 2
        )
        let constrained = contentView.constrainBoundsRect(NSRect(origin: origin, size: contentView.bounds.size))
        contentView.scroll(to: constrained.origin)
        reflectScrolledClipView(contentView)
    }
}

/// Giữ ảnh ở giữa khi ảnh nhỏ hơn khung nhìn.
final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let documentView else { return rect }
        let documentFrame = documentView.frame
        if rect.width > documentFrame.width {
            rect.origin.x = (documentFrame.width - rect.width) / 2
        }
        if rect.height > documentFrame.height {
            rect.origin.y = (documentFrame.height - rect.height) / 2
        }
        return rect
    }
}

/// View vẽ ảnh bằng CALayer (GPU), kích thước = số pixel của ảnh.
final class ImageCanvasView: NSView {
    var image: CGImage? {
        didSet { layer?.contents = image }
    }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        layer?.contentsGravity = .resize
        layer?.minificationFilter = .trilinear
        layer?.magnificationFilter = .linear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var scrollView: ImageScrollView? { enclosingScrollView as? ImageScrollView }

    override func mouseDown(with event: NSEvent) {
        scrollView?.onMouseDown?()
        if event.clickCount == 2 {
            scrollView?.toggleZoom(at: convert(event.locationInWindow, from: nil))
        }
    }

    override func mouseDragged(with event: NSEvent) {
        NSCursor.closedHand.set()
        scrollView?.pan(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        NSCursor.arrow.set()
    }
}

/// Nhóm các khung ảnh đồng bộ zoom/vị trí (màn so sánh).
final class ZoomSyncGroup {
    var isEnabled = true

    private struct Member {
        weak var view: ImageScrollView?
    }

    private var members: [Member] = []
    private var isSyncing = false

    func register(_ view: ImageScrollView) {
        members.removeAll { $0.view == nil || $0.view === view }
        members.append(Member(view: view))
        view.onViewportChange = { [weak self, weak view] in
            guard let self, let view else { return }
            self.propagate(from: view)
        }
    }

    func unregister(_ view: ImageScrollView) {
        members.removeAll { $0.view == nil || $0.view === view }
        view.onViewportChange = nil
    }

    private func propagate(from source: ImageScrollView) {
        guard isEnabled, !isSyncing, source.hasImage else { return }
        isSyncing = true
        defer { isSyncing = false }
        let viewport = source.viewport()
        for member in members {
            guard let view = member.view, view !== source, view.hasImage else { continue }
            view.apply(viewport)
        }
    }
}
