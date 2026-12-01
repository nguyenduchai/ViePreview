import AppKit
import SwiftUI
import ViePreviewCore

/// Bảng thông tin bên phải: histogram, thông tin tệp, kích thước, EXIF, GPS.
struct InspectorView: View {
    let file: ImageFile?
    @State private var metadata: ImageMetadata?
    @State private var histogram: Histogram?

    var body: some View {
        if let file {
            Form {
                Section("Histogram") {
                    HistogramView(histogram: histogram)
                        .frame(height: 90)
                }

                Section("Tệp") {
                    row("Tên", file.name)
                    row("Định dạng", file.contentType?.localizedDescription ?? file.url.pathExtension.uppercased())
                    row("Dung lượng", file.fileSize.fileSizeText)
                    if let date = file.modificationDate {
                        row("Ngày sửa", date.formatted(date: .abbreviated, time: .shortened))
                    }
                    LabeledContent("Thư mục") {
                        Button(file.url.deletingLastPathComponent().lastPathComponent) {
                            NSWorkspace.shared.activateFileViewerSelecting([file.url])
                        }
                        .buttonStyle(.link)
                        .help(file.url.path)
                    }
                }

                if let metadata {
                    Section("Ảnh") {
                        if let size = metadata.orientedSize {
                            row("Kích thước", "\(Int(size.width)) × \(Int(size.height)) px")
                            row("Megapixel", String(format: "%.1f MP", size.width * size.height / 1_000_000))
                        }
                        if let dpi = metadata.dpi { row("Độ phân giải", "\(Int(dpi)) dpi") }
                        if let model = metadata.colorModel {
                            row("Màu", [model, metadata.bitDepth.map { "\($0)-bit" }].compactMap { $0 }.joined(separator: " · "))
                        }
                        if let profile = metadata.colorProfile { row("Hồ sơ màu", profile) }
                        if metadata.hasAlpha { row("Kênh alpha", "Có") }
                    }

                    if metadata.hasCameraInfo || metadata.dateTaken != nil {
                        Section("Máy ảnh") {
                            if let date = metadata.dateTaken {
                                row("Ngày chụp", date.formatted(date: .abbreviated, time: .standard))
                            }
                            if let camera = metadata.cameraText { row("Máy", camera) }
                            if let lens = metadata.lensModel { row("Ống kính", lens) }
                            if let focal = metadata.focalLengthText { row("Tiêu cự", focal) }
                            if let aperture = metadata.apertureText { row("Khẩu độ", aperture) }
                            if let exposure = metadata.exposureText { row("Tốc độ", exposure) }
                            if let iso = metadata.iso { row("ISO", "\(iso)") }
                            if let bias = metadata.exposureBiasText { row("Bù sáng", bias) }
                            if let flash = metadata.flashFired { row("Đèn flash", flash ? "Có" : "Không") }
                            if let software = metadata.software { row("Phần mềm", software) }
                        }
                    }

                    if let latitude = metadata.latitude, let longitude = metadata.longitude {
                        Section("Vị trí") {
                            row("Tọa độ", String(format: "%.5f, %.5f", latitude, longitude))
                            if let altitude = metadata.altitude {
                                row("Độ cao", String(format: "%.0f m", altitude))
                            }
                            Button("Mở trong Bản đồ") {
                                if let url = URL(string: "maps://?ll=\(latitude),\(longitude)&q=\(latitude),\(longitude)") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .task(id: file) {
                async let loadedMetadata = ImageMetadata.load(from: file.url)
                async let loadedHistogram = Histogram.make(for: file)
                metadata = await loadedMetadata
                histogram = await loadedHistogram
            }
        } else {
            ContentUnavailableView("Chưa chọn ảnh", systemImage: "info.circle")
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
    }
}

struct HistogramView: View {
    let histogram: Histogram?

    var body: some View {
        Canvas { context, size in
            guard let histogram else { return }
            let channels: [([Int], Color)] = [
                (histogram.red, .red), (histogram.green, .green), (histogram.blue, .blue),
            ]
            // Bỏ 2 cột tận cùng (đen/trắng tuyệt đối) khi tìm đỉnh để biểu đồ không bị dẹt.
            let peak = max(1, channels.map { $0.0[1..<255].max() ?? 0 }.max() ?? 1)
            context.blendMode = .plusLighter
            for (bins, color) in channels {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (index, count) in bins.enumerated() {
                    let x = CGFloat(index) / 255 * size.width
                    let y = size.height - min(1, CGFloat(count) / CGFloat(peak)) * size.height
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(color.opacity(0.75)))
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.black.opacity(0.85)))
        .overlay {
            if histogram == nil { ProgressView().controlSize(.small) }
        }
    }
}
