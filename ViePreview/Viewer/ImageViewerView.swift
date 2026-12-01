import AppKit
import SwiftUI
import ViePreviewCore

/// Bọc `ImageScrollView` cho SwiftUI và nạp ảnh: hiện thumbnail ngay, thay bằng ảnh gốc khi giải mã xong.
struct ImageViewerView: NSViewRepresentable {
    let file: ImageFile?
    let keepZoom: Bool
    let controller: ViewerController
    var sync: ZoomSyncGroup? = nil
    var onClick: (() -> Void)? = nil
    var liveText = false
    var appearance: ViewerAppearance? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeNSView(context: Context) -> ImageScrollView {
        let view = ImageScrollView()
        view.onZoomChange = { [weak controller] magnification, isFit in
            controller?.update(magnification: magnification, isFitMode: isFit)
        }
        controller.scrollView = view
        context.coordinator.scrollView = view
        context.coordinator.sync = sync
        sync?.register(view)
        return view
    }

    func updateNSView(_ view: ImageScrollView, context: Context) {
        view.onMouseDown = onClick
        if let appearance { view.apply(appearance: appearance) }
        context.coordinator.show(file, keepZoom: keepZoom)
        context.coordinator.setLiveText(liveText)
    }

    static func dismantleNSView(_ view: ImageScrollView, coordinator: Coordinator) {
        coordinator.cancel()
        coordinator.setLiveText(false)
        coordinator.sync?.unregister(view)
    }

    final class Coordinator {
        let controller: ViewerController
        weak var scrollView: ImageScrollView?
        var sync: ZoomSyncGroup?
        private var currentKey: String?
        private var task: Task<Void, Never>?
        private var liveText: LiveTextOverlay?
        /// Ảnh gốc đang hiển thị (nil khi còn là thumbnail tạm).
        private var currentImage: CGImage? {
            didSet { liveText?.analyze(currentImage) }
        }

        init(controller: ViewerController) {
            self.controller = controller
        }

        func cancel() {
            task?.cancel()
        }

        func setLiveText(_ enabled: Bool) {
            if enabled, liveText == nil, let scrollView {
                let overlay = LiveTextOverlay(scrollView: scrollView)
                scrollView.onViewportChangeForOverlay = { [weak overlay] in overlay?.viewportChanged() }
                overlay.analyze(currentImage)
                liveText = overlay
            } else if !enabled, let overlay = liveText {
                overlay.remove()
                scrollView?.onViewportChangeForOverlay = nil
                liveText = nil
            }
        }

        func show(_ file: ImageFile?, keepZoom: Bool) {
            guard file?.cacheKey != currentKey else { return }
            currentKey = file?.cacheKey
            task?.cancel()
            currentImage = nil

            guard let scrollView else { return }
            guard let file else {
                scrollView.display(nil, zoom: .fit)
                controller.loadState = .idle
                return
            }
            let zoom: ImageScrollView.ZoomBehavior = keepZoom ? .keep : .fit
            let controller = controller

            task = Task {
                let loader = FullImageLoader.shared
                if let cached = await loader.cachedImage(for: file) {
                    guard !Task.isCancelled else { return }
                    scrollView.display(cached, zoom: zoom)
                    controller.loadState = .loaded
                    self.currentImage = cached
                    return
                }

                // Hiện tạm thumbnail (đã có trong cache từ lưới/dải ảnh) với đúng kích thước ảnh gốc.
                let thumbnails = ThumbnailProvider.shared
                let placeholder = thumbnails.cached(for: file, maxPixelSize: 512)
                    ?? thumbnails.cached(for: file, maxPixelSize: 256)
                    ?? thumbnails.cached(for: file, maxPixelSize: 1024)
                let size = await ImageDecoder.orientedPixelSize(of: file.url)
                guard !Task.isCancelled else { return }
                scrollView.display(placeholder, logicalSize: size, zoom: zoom)
                controller.loadState = .loading

                let image = await loader.image(for: file)
                guard !Task.isCancelled else { return }
                if let image {
                    scrollView.display(image, zoom: .keep)
                    controller.loadState = .loaded
                    self.currentImage = image
                } else {
                    scrollView.display(nil, zoom: .fit)
                    controller.loadState = .failed
                }
            }
        }
    }
}

/// Màn hình xem từng ảnh: khung ảnh + dải thumbnail phía dưới.
struct ViewerScreen: View {
    @Bindable var model: BrowserModel

    var body: some View {
        VStack(spacing: 0) {
            ImageViewerView(
                file: model.currentListFile,
                keepZoom: model.keepZoomOnNavigate,
                controller: model.viewer,
                liveText: model.liveTextEnabled,
                appearance: AppSettings.shared.viewerAppearance
            )
            .overlay {
                if model.viewer.loadState == .failed {
                    ContentUnavailableView(
                        "Không mở được ảnh",
                        systemImage: "exclamationmark.triangle",
                        description: Text(model.currentListFile?.name ?? "")
                    )
                }
            }
            .overlay(alignment: .topTrailing) {
                if model.viewer.loadState == .loading {
                    ProgressView()
                        .controlSize(.small)
                        .padding(10)
                }
            }

            if model.showFilmstrip {
                Divider()
                ThumbnailCollection(
                    files: model.files,
                    selectedIndex: model.selectedIndex,
                    selectedURLs: [],
                    itemSize: 64,
                    style: .filmstrip,
                    onSelectionChange: { primary, _ in model.select(index: primary) },
                    onActivate: { _ in }
                )
                .frame(height: 82)
                .background(.bar)
            }
        }
    }
}
