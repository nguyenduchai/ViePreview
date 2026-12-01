import SwiftUI

/// Thông báo ngắn sau mỗi thao tác (xóa, lưu, sao chép…).
struct ToastView: View {
    let toast: Toast

    var body: some View {
        HStack(spacing: 8) {
            if let symbol = toast.systemImage {
                Image(systemName: symbol)
            }
            Text(toast.text)
        }
        .font(.title3.weight(.medium))
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .shadow(radius: 8, y: 2)
        .allowsHitTesting(false)
    }
}
