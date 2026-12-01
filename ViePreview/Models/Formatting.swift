import Foundation
import ViePreviewCore

extension SortKey {
    var title: String {
        switch self {
        case .name: "Tên"
        case .dateModified: "Ngày sửa"
        case .dateCreated: "Ngày tạo"
        case .size: "Dung lượng"
        case .kind: "Định dạng"
        }
    }
}

extension ImageMetadata {
    var cameraText: String? {
        switch (cameraMake, cameraModel) {
        case let (make?, model?):
            // Tránh lặp kiểu "Canon Canon EOS R5".
            model.lowercased().hasPrefix(make.lowercased()) ? model : "\(make) \(model)"
        case let (make?, nil): make
        case let (nil, model?): model
        default: nil
        }
    }

    var exposureText: String? {
        guard let time = exposureTime, time > 0 else { return nil }
        if time >= 1 { return String(format: "%.1f s", time) }
        return "1/\(Int((1 / time).rounded())) s"
    }

    var apertureText: String? {
        fNumber.map { String(format: "ƒ/%.1f", $0) }
    }

    var focalLengthText: String? {
        guard let focal = focalLength else { return nil }
        var text = String(format: "%.0f mm", focal)
        if let equivalent = focalLength35mm, equivalent != Int(focal.rounded()) {
            text += " (≈ \(equivalent) mm full-frame)"
        }
        return text
    }

    var exposureBiasText: String? {
        guard let bias = exposureBias, bias != 0 else { return nil }
        return String(format: "%+.1f EV", bias)
    }
}

extension Int64 {
    var fileSizeText: String {
        ByteCountFormatter.string(fromByteCount: self, countStyle: .file)
    }
}
