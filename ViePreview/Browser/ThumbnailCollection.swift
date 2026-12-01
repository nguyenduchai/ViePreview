import AppKit
import SwiftUI
import ViePreviewCore

/// Lưới thumbnail (dọc, chọn được nhiều ảnh) hoặc dải ảnh (ngang) dựng bằng NSCollectionView.
struct ThumbnailCollection: NSViewRepresentable {
    enum Style {
        case grid, filmstrip
    }

    var files: [ImageFile]
    var selectedIndex: Int?
    var selectedURLs: Set<URL>
    var itemSize: CGFloat
    var style: Style
    var showsNames = true
    var onSelectionChange: (_ primary: Int, _ all: Set<Int>) -> Void
    var onActivate: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator

        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = style == .grid ? .vertical : .horizontal
        layout.minimumInteritemSpacing = style == .grid ? 12 : 6
        layout.minimumLineSpacing = style == .grid ? 14 : 6
        layout.sectionInset = style == .grid
            ? NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
            : NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        layout.itemSize = Coordinator.itemSize(for: itemSize, style: style, showsNames: showsNames)

        let collectionView = ActivatingCollectionView()
        collectionView.collectionViewLayout = layout
        collectionView.isSelectable = true
        collectionView.allowsEmptySelection = false
        collectionView.allowsMultipleSelection = style == .grid
        collectionView.backgroundColors = [.clear]
        collectionView.register(ThumbnailItem.self, forItemWithIdentifier: ThumbnailItem.identifier)
        collectionView.delegate = coordinator
        collectionView.onActivate = { [weak coordinator] index in
            coordinator?.parent.onActivate(index)
        }

        coordinator.collectionView = collectionView
        coordinator.dataSource = NSCollectionViewDiffableDataSource<Int, ImageFile>(
            collectionView: collectionView
        ) { [weak coordinator] collectionView, indexPath, file in
            let item = collectionView.makeItem(withIdentifier: ThumbnailItem.identifier, for: indexPath)
            if let item = item as? ThumbnailItem, let coordinator {
                item.configure(
                    file: file,
                    pixelSize: coordinator.pixelBucket,
                    showsName: coordinator.parent.style == .grid && coordinator.parent.showsNames
                )
            }
            return item
        }

        let scrollView = NSScrollView()
        scrollView.documentView = collectionView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = style == .grid
        scrollView.hasHorizontalScroller = style == .filmstrip
        scrollView.autohidesScrollers = true

        coordinator.apply(files: files)
        coordinator.syncSelection()
        // Sau khi đã có layout: cuộn tới ảnh đang chọn và nhận bàn phím (↑↓ trong lưới).
        DispatchQueue.main.async { [weak coordinator] in
            guard let coordinator, let collectionView = coordinator.collectionView else { return }
            collectionView.layoutSubtreeIfNeeded()
            coordinator.syncSelection(forceScroll: true)
            if coordinator.parent.style == .grid {
                collectionView.window?.makeFirstResponder(collectionView)
            }
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if let layout = coordinator.collectionView?.collectionViewLayout as? NSCollectionViewFlowLayout {
            let size = Coordinator.itemSize(for: itemSize, style: style, showsNames: showsNames)
            if layout.itemSize != size { layout.itemSize = size }
        }
        coordinator.apply(files: files)
        coordinator.syncSelection()
    }

    final class Coordinator: NSObject, NSCollectionViewDelegate {
        var parent: ThumbnailCollection
        weak var collectionView: ActivatingCollectionView?
        var dataSource: NSCollectionViewDiffableDataSource<Int, ImageFile>?
        private var appliedFiles: [ImageFile] = []
        private var indexByURL: [URL: Int] = [:]
        private var appliedBucket = 0
        private var appliedShowsNames = true
        private var lastScrolledURL: URL?

        init(parent: ThumbnailCollection) {
            self.parent = parent
        }

        static func itemSize(for side: CGFloat, style: Style, showsNames: Bool) -> NSSize {
            switch style {
            case .grid: NSSize(width: side, height: side + (showsNames ? 20 : 0))
            case .filmstrip: NSSize(width: side, height: side)
            }
        }

        /// Cỡ thumbnail cần giải mã, làm tròn theo bậc để dùng chung cache.
        var pixelBucket: Int {
            let scale = collectionView?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
            let pixels = parent.itemSize * scale
            return pixels <= 256 ? 256 : (pixels <= 512 ? 512 : 1024)
        }

        func apply(files: [ImageFile]) {
            guard let dataSource else { return }
            let bucket = pixelBucket
            let showsNames = parent.showsNames
            guard files != appliedFiles || bucket != appliedBucket || showsNames != appliedShowsNames else { return }
            let needsReload = (bucket != appliedBucket || showsNames != appliedShowsNames) && !appliedFiles.isEmpty
            appliedFiles = files
            appliedBucket = bucket
            appliedShowsNames = showsNames
            indexByURL = Dictionary(files.enumerated().map { ($1.url, $0) }, uniquingKeysWith: { a, _ in a })

            var snapshot = NSDiffableDataSourceSnapshot<Int, ImageFile>()
            snapshot.appendSections([0])
            snapshot.appendItems(files)
            if needsReload { snapshot.reloadItems(files) }
            dataSource.apply(snapshot, animatingDifferences: false)
        }

        func syncSelection(forceScroll: Bool = false) {
            guard let collectionView else { return }
            let primary = parent.selectedIndex.flatMap { appliedFiles.indices.contains($0) ? $0 : nil }
            var indices = Set<Int>()
            if parent.style == .grid {
                indices = Set(parent.selectedURLs.compactMap { indexByURL[$0] })
            }
            if let primary { indices.insert(primary) }
            let desired = Set(indices.map { IndexPath(item: $0, section: 0) })
            if collectionView.selectionIndexPaths != desired {
                collectionView.selectionIndexPaths = desired
            }

            guard let primary else { return }
            let url = appliedFiles[primary].url
            if url != lastScrolledURL || forceScroll {
                lastScrolledURL = url
                let position: NSCollectionView.ScrollPosition =
                    parent.style == .grid ? .nearestHorizontalEdge : .centeredHorizontally
                collectionView.scrollToItems(at: [IndexPath(item: primary, section: 0)], scrollPosition: position)
            }
        }

        func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
            report(preferred: indexPaths.map(\.item).max())
        }

        func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
            report(preferred: nil)
        }

        private func report(preferred: Int?) {
            guard let collectionView else { return }
            let all = Set(collectionView.selectionIndexPaths.map(\.item))
            guard let fallback = all.min() else { return }
            let current = parent.selectedIndex.flatMap { all.contains($0) ? $0 : nil }
            let primary = preferred.flatMap { all.contains($0) ? $0 : nil } ?? current ?? fallback
            if appliedFiles.indices.contains(primary) {
                lastScrolledURL = appliedFiles[primary].url // ô vừa bấm đã nằm trong tầm nhìn, không cần cuộn
            }
            parent.onSelectionChange(primary, all)
        }
    }
}

/// NSCollectionView báo double-click để mở ảnh.
final class ActivatingCollectionView: NSCollectionView {
    var onActivate: ((Int) -> Void)?

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2,
           let path = indexPathForItem(at: convert(event.locationInWindow, from: nil)) {
            onActivate?(path.item)
        }
    }
}

/// Một ô thumbnail: ảnh và tên tệp.
final class ThumbnailItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("ThumbnailItem")

    private let background = NSView()
    private let thumbnailView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private var loadTask: Task<Void, Never>?
    private var showsName = true

    override func loadView() {
        let root = ThumbnailCellView()
        root.onLayout = { [weak self] in self?.layoutContents() }
        root.onAppearanceChange = { [weak self] in self?.updateAppearance() }

        background.wantsLayer = true
        background.layer?.cornerRadius = 8
        background.layer?.cornerCurve = .continuous

        thumbnailView.imageScaling = .scaleProportionallyUpOrDown
        thumbnailView.imageAlignment = .alignCenter

        titleLabel.font = .systemFont(ofSize: 11)
        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.textColor = .secondaryLabelColor

        for subview in [background, thumbnailView, titleLabel] {
            root.addSubview(subview)
        }
        view = root
    }

    func configure(file: ImageFile, pixelSize: Int, showsName: Bool) {
        loadTask?.cancel()
        self.showsName = showsName
        titleLabel.isHidden = !showsName
        titleLabel.stringValue = file.name
        view.toolTip = file.name
        view.needsLayout = true

        let provider = ThumbnailProvider.shared
        if let cached = provider.cached(for: file, maxPixelSize: pixelSize) {
            thumbnailView.image = NSImage(cgImage: cached, size: .zero)
            return
        }
        thumbnailView.image = nil
        loadTask = Task { [weak self] in
            let image = await provider.thumbnail(for: file, maxPixelSize: pixelSize)
            guard let self, !Task.isCancelled else { return }
            if let image {
                self.thumbnailView.image = NSImage(cgImage: image, size: .zero)
            } else {
                self.thumbnailView.image = NSImage(systemSymbolName: "photo", accessibilityDescription: file.name)
            }
        }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadTask?.cancel()
        thumbnailView.image = nil
    }

    override var isSelected: Bool {
        didSet { updateAppearance() }
    }

    override var highlightState: NSCollectionViewItem.HighlightState {
        didSet { updateAppearance() }
    }

    private func layoutContents() {
        let bounds = view.bounds
        let labelHeight: CGFloat = showsName ? 18 : 0
        let imageArea = NSRect(x: 0, y: labelHeight, width: bounds.width, height: bounds.height - labelHeight)
        background.frame = imageArea
        thumbnailView.frame = imageArea.insetBy(dx: 5, dy: 5)
        titleLabel.frame = NSRect(x: 2, y: 0, width: bounds.width - 4, height: 16)
    }

    private func updateAppearance() {
        let selected = isSelected || highlightState == .forSelection
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            background.layer?.backgroundColor = selected
                ? NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
                : NSColor.clear.cgColor
            background.layer?.borderColor = NSColor.controlAccentColor.cgColor
            background.layer?.borderWidth = selected ? 2 : 0
        }
        titleLabel.textColor = selected ? .labelColor : .secondaryLabelColor
    }
}

private final class ThumbnailCellView: NSView {
    var onLayout: (() -> Void)?
    var onAppearanceChange: (() -> Void)?

    override func layout() {
        super.layout()
        onLayout?()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }
}
