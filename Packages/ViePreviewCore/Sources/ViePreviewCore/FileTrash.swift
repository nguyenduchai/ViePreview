import Foundation

public struct TrashedItem: Sendable, Equatable {
    public let original: URL
    /// Vị trí trong Thùng rác (nil nếu hệ thống không báo lại, khi đó không hoàn tác được).
    public let trashed: URL?

    public init(original: URL, trashed: URL?) {
        self.original = original
        self.trashed = trashed
    }
}

public struct TrashResult: Sendable {
    public var moved: [TrashedItem] = []
    public var failed: [URL] = []
}

public struct RestoreResult: Sendable {
    public var restored: [URL] = []
    public var failed: [TrashedItem] = []
}

/// Chuyển tệp vào Thùng rác (khôi phục được), và đưa tệp về chỗ cũ khi hoàn tác.
public enum FileTrash {
    public static func trashSync(_ urls: [URL]) -> TrashResult {
        var result = TrashResult()
        for url in urls {
            var resulting: NSURL?
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
                result.moved.append(TrashedItem(original: url, trashed: resulting as URL?))
            } catch {
                result.failed.append(url)
            }
        }
        return result
    }

    @concurrent
    public static func trash(_ urls: [URL]) async -> TrashResult {
        trashSync(urls)
    }

    public static func restoreSync(_ items: [TrashedItem]) -> RestoreResult {
        var result = RestoreResult()
        for item in items {
            guard let trashed = item.trashed else {
                result.failed.append(item)
                continue
            }
            do {
                try FileManager.default.moveItem(at: trashed, to: item.original)
                result.restored.append(item.original)
            } catch {
                result.failed.append(item)
            }
        }
        return result
    }
}
