import CoreGraphics
import Foundation

private final class ImageBox {
    let image: CGImage
    init(_ image: CGImage) { self.image = image }
}

/// Cache thumbnail trong RAM. Giải mã chạy song song ở luồng nền.
public final class ThumbnailProvider: Sendable {
    public static let shared = ThumbnailProvider()

    // NSCache tự an toàn luồng, chỉ là chưa được đánh dấu Sendable.
    nonisolated(unsafe) private let cache: NSCache<NSString, ImageBox>

    public init(countLimit: Int = 4000) {
        cache = NSCache()
        cache.countLimit = countLimit
    }

    private static func key(_ file: ImageFile, _ size: Int) -> NSString {
        "\(size)|\(file.cacheKey)" as NSString
    }

    public func cached(for file: ImageFile, maxPixelSize: Int) -> CGImage? {
        cache.object(forKey: Self.key(file, maxPixelSize))?.image
    }

    @concurrent
    public func thumbnail(for file: ImageFile, maxPixelSize: Int) async -> CGImage? {
        let key = Self.key(file, maxPixelSize)
        if let hit = cache.object(forKey: key) { return hit.image }
        if Task.isCancelled { return nil }
        guard let image = ImageDecoder.thumbnail(at: file.url, maxPixelSize: maxPixelSize) else { return nil }
        cache.setObject(ImageBox(image), forKey: key)
        return image
    }

    public func removeAll() { cache.removeAllObjects() }
}

/// Cache ảnh đầy đủ độ phân giải, giới hạn theo dung lượng RAM, có prefetch.
public actor FullImageLoader {
    public static let shared = FullImageLoader()

    private let cache = NSCache<NSString, ImageBox>()
    private var inFlight: [String: Task<CGImage?, Never>] = [:]

    public init(costLimit: Int? = nil) {
        cache.totalCostLimit = costLimit ?? Self.automaticCostLimit
    }

    /// Mặc định: 1/4 RAM, tối đa 3 GB.
    public static var automaticCostLimit: Int {
        Int(min(ProcessInfo.processInfo.physicalMemory / 4, 3 << 30))
    }

    /// Đổi giới hạn bộ nhớ đệm (nil = tự động).
    public func setCostLimit(_ bytes: Int?) {
        cache.totalCostLimit = bytes ?? Self.automaticCostLimit
    }

    public func cachedImage(for file: ImageFile) -> CGImage? {
        cache.object(forKey: file.cacheKey as NSString)?.image
    }

    public func image(for file: ImageFile) async -> CGImage? {
        if let hit = cachedImage(for: file) { return hit }
        let task = inFlight[file.cacheKey] ?? start(file, priority: .userInitiated)
        return await task.value
    }

    /// Nạp trước ảnh lân cận để chuyển ảnh tức thì.
    public func prefetch(_ files: [ImageFile]) {
        for file in files where cachedImage(for: file) == nil && inFlight[file.cacheKey] == nil {
            _ = start(file, priority: .utility)
        }
    }

    private func start(_ file: ImageFile, priority: TaskPriority) -> Task<CGImage?, Never> {
        let key = file.cacheKey
        let url = file.url
        let task = Task<CGImage?, Never>(priority: priority) {
            let image = await Self.decode(url)
            self.store(image, key: key)
            return image
        }
        inFlight[key] = task
        return task
    }

    private func store(_ image: CGImage?, key: String) {
        inFlight[key] = nil
        if let image {
            cache.setObject(ImageBox(image), forKey: key as NSString, cost: image.bytesPerRow * image.height)
        }
    }

    @concurrent
    private static func decode(_ url: URL) async -> CGImage? {
        ImageDecoder.fullImage(at: url)
    }

    public func removeAll() { cache.removeAllObjects() }
}
