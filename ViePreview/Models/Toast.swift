import Foundation

/// Thông báo ngắn hiện giữa màn hình rồi tự tắt.
struct Toast: Equatable, Identifiable {
    let id = UUID()
    let text: String
    let systemImage: String?

    init(_ text: String, systemImage: String? = nil) {
        self.text = text
        self.systemImage = systemImage
    }
}
