import AppKit
import Observation
import SwiftUI
import ViePreviewCore

struct SaveChoice {
    let url: URL
    let format: ExportFormat
    let quality: Double
}

@Observable
final class SaveOptions {
    var format: ExportFormat
    var quality: Double = 0.9

    init(format: ExportFormat) {
        self.format = format
    }
}

/// Hộp thoại "Lưu bản sao" có chọn định dạng và chất lượng.
enum SavePanel {
    static func run(for file: ImageFile) -> SaveChoice? {
        let options = SaveOptions(format: ExportFormat(contentType: file.contentType) ?? .png)
        options.quality = AppSettings.shared.saveQuality
        let panel = NSSavePanel()
        panel.title = "Lưu bản sao"
        panel.prompt = "Lưu"
        panel.directoryURL = file.url.deletingLastPathComponent()
        let stem = file.url.deletingPathExtension().lastPathComponent
        panel.nameFieldStringValue = "\(stem) (đã sửa).\(options.format.fileExtension)"
        panel.allowedContentTypes = [options.format.utType]

        let accessory = NSHostingView(rootView: SaveAccessoryView(options: options) { [weak panel] format in
            guard let panel else { return }
            panel.allowedContentTypes = [format.utType]
            let name = (panel.nameFieldStringValue as NSString).deletingPathExtension
            panel.nameFieldStringValue = "\(name).\(format.fileExtension)"
        })
        accessory.frame.size = accessory.fittingSize
        panel.accessoryView = accessory

        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return SaveChoice(url: url, format: options.format, quality: options.quality)
    }
}

private struct SaveAccessoryView: View {
    @Bindable var options: SaveOptions
    let onFormatChange: (ExportFormat) -> Void

    var body: some View {
        Form {
            Picker("Định dạng:", selection: $options.format) {
                ForEach(ExportFormat.allCases) { Text($0.title).tag($0) }
            }
            .onChange(of: options.format) { _, format in onFormatChange(format) }

            LabeledContent("Chất lượng:") {
                HStack {
                    Slider(value: $options.quality, in: 0.3...1)
                    Text("\(Int((options.quality * 100).rounded()))%")
                        .monospacedDigit()
                        .frame(width: 40, alignment: .trailing)
                }
            }
            .disabled(!options.format.supportsQuality)
        }
        .padding(12)
        .frame(width: 380)
    }
}
