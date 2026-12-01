import AppKit
@preconcurrency import VisionKit

/// Live Text: bôi đen/sao chép chữ, nhận dạng link, mã QR… ngay trên ảnh đang xem.
final class LiveTextOverlay: NSObject, ImageAnalysisOverlayViewDelegate {
    private let overlay = ImageAnalysisOverlayView()
    private weak var scrollView: ImageScrollView?
    private var task: Task<Void, Never>?
    private var analyzedImage: CGImage?

    init(scrollView: ImageScrollView) {
        self.scrollView = scrollView
        super.init()
        overlay.delegate = self
        overlay.preferredInteractionTypes = .automatic
        overlay.frame = scrollView.bounds
        overlay.autoresizingMask = [.width, .height]
        scrollView.addSubview(overlay)
    }

    func analyze(_ image: CGImage?) {
        guard image !== analyzedImage else { return }
        analyzedImage = image
        task?.cancel()
        overlay.analysis = nil
        guard let image, ImageAnalyzer.isSupported else { return }
        task = Task {
            let analyzer = ImageAnalyzer()
            let configuration = ImageAnalyzer.Configuration([.text, .machineReadableCode, .visualLookUp])
            let analysis = try? await analyzer.analyze(image, orientation: .up, configuration: configuration)
            guard !Task.isCancelled else { return }
            overlay.analysis = analysis
            overlay.selectableItemsHighlighted = true
            overlay.setContentsRectNeedsUpdate()
        }
    }

    func viewportChanged() {
        overlay.setContentsRectNeedsUpdate()
    }

    func remove() {
        task?.cancel()
        overlay.removeFromSuperview()
    }

    /// Vị trí ảnh trong overlay, theo tỉ lệ 0…1 với gốc ở góc trên-trái.
    func contentsRect(for overlayView: ImageAnalysisOverlayView) -> CGRect {
        guard let canvas = scrollView?.canvas, overlayView.bounds.width > 0, overlayView.bounds.height > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let rect = overlayView.convert(canvas.bounds, from: canvas)
        let bounds = overlayView.bounds
        let top = overlayView.isFlipped ? rect.minY : bounds.height - rect.maxY
        return CGRect(
            x: rect.minX / bounds.width,
            y: top / bounds.height,
            width: rect.width / bounds.width,
            height: rect.height / bounds.height
        )
    }
}
