import AppKit
import Observation

/// Cầu nối giữa SwiftUI (toolbar, menu) và khung xem ảnh AppKit.
@Observable
final class ViewerController {
    enum LoadState: Equatable {
        case idle, loading, loaded, failed
    }

    private(set) var magnification: CGFloat = 1
    private(set) var isFitMode = true
    var loadState: LoadState = .idle

    @ObservationIgnored weak var scrollView: ImageScrollView?

    var zoomPercentText: String {
        "\(Int((magnification * 100).rounded()))%"
    }

    func zoomIn() { scrollView?.zoom(by: 1.25) }
    func zoomOut() { scrollView?.zoom(by: 0.8) }
    func zoomToFit() { scrollView?.zoomToFit() }
    func actualSize() { scrollView?.actualSize() }

    func toggleFitOrActual() {
        if isFitMode { actualSize() } else { zoomToFit() }
    }

    func update(magnification: CGFloat, isFitMode: Bool) {
        if abs(self.magnification - magnification) > 0.0001 { self.magnification = magnification }
        if self.isFitMode != isFitMode { self.isFitMode = isFitMode }
    }
}
