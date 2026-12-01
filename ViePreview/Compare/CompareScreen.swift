import SwiftUI
import ViePreviewCore

/// So sánh 2–4 ảnh cạnh nhau, zoom và vị trí đồng bộ.
/// Bấm vào một khung (hoặc ←/→) để chọn khung; ⌘⌫ / ⌘E áp dụng cho khung đang chọn.
struct CompareScreen: View {
    @Bindable var model: BrowserModel

    var body: some View {
        let files = model.compareFiles
        let rows: [[Int]] = files.count == 4 ? [[0, 1], [2, 3]] : [Array(files.indices)]

        VStack(spacing: 2) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 2) {
                    ForEach(row, id: \.self) { index in
                        pane(index: index, file: files[index])
                    }
                }
            }
        }
        .background(Color(nsColor: .separatorColor))
    }

    private func pane(index: Int, file: ImageFile) -> some View {
        ComparePane(
            file: file,
            isActive: index == model.compareActiveIndex,
            controller: model.compareController(for: file.url),
            sync: model.zoomSync,
            onActivate: { model.compareActiveIndex = index }
        )
        .id(file.url)
    }
}

private struct ComparePane: View {
    let file: ImageFile
    let isActive: Bool
    let controller: ViewerController
    let sync: ZoomSyncGroup
    let onActivate: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ImageViewerView(
                file: file, keepZoom: false, controller: controller, sync: sync, onClick: onActivate,
                appearance: AppSettings.shared.viewerAppearance
            )
                .overlay(alignment: .topTrailing) {
                    if controller.loadState == .loading {
                        ProgressView().controlSize(.small).padding(8)
                    }
                }
                .overlay {
                    if controller.loadState == .failed {
                        ContentUnavailableView("Không mở được ảnh", systemImage: "exclamationmark.triangle")
                    }
                }

            HStack(spacing: 8) {
                Text(file.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .fontWeight(isActive ? .semibold : .regular)
                Spacer(minLength: 4)
                Text(controller.zoomPercentText)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isActive ? Color.accentColor.opacity(0.22) : Color(nsColor: .windowBackgroundColor))
            .contentShape(Rectangle())
            .onTapGesture(perform: onActivate)
        }
        .overlay {
            Rectangle()
                .strokeBorder(isActive ? Color.accentColor : .clear, lineWidth: 2)
                .allowsHitTesting(false)
        }
    }
}
