import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ViePreviewCore

// MARK: - Helpers

private func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ViePreviewBatch-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func makeImage(_ width: Int, _ height: Int, alpha: Bool = false) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: (alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue
    )!
    if alpha {
        context.clear(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    } else {
        context.setFillColor(red: 0.2, green: 0.4, blue: 0.6, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    return context.makeImage()!
}

@discardableResult
private func write(_ image: CGImage, _ url: URL, type: UTType = .jpeg, properties: [CFString: Any] = [:]) throws -> URL {
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return url
}

private func properties(of data: Data) -> [CFString: Any] {
    let source = CGImageSourceCreateWithData(data as CFData, nil)!
    return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
}

private func decode(_ data: Data) -> CGImage {
    CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(data as CFData, nil)!, 0, nil)!
}

private func rgb(_ image: CGImage, x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
    var buffer = [UInt8](repeating: 0, count: image.width * image.height * 4)
    buffer.withUnsafeMutableBytes { raw in
        let context = CGContext(
            data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    let i = (y * image.width + x) * 4
    return (buffer[i], buffer[i + 1], buffer[i + 2])
}

// MARK: - Mẫu tên

@Test func renameTemplateTokens() {
    let date = DateComponents(calendar: .current, year: 2026, month: 3, day: 9, hour: 14, minute: 5, second: 7).date!
    let context = NameContext(originalName: "IMG_0001", index: 7, date: date, pixelSize: CGSize(width: 1600, height: 900))
    #expect(RenameTemplate.render("{ten}", context: context) == "IMG_0001")
    #expect(RenameTemplate.render("Du lịch {so:3}", context: context) == "Du lịch 007")
    #expect(RenameTemplate.render("{ngay}_{gio}_{so}", context: context) == "2026-03-09_14-05-07_7")
    #expect(RenameTemplate.render("{ten}-{rong}x{cao}", context: context) == "IMG_0001-1600x900")
    #expect(RenameTemplate.render("a/b:c", context: context) == "a-b-c")
    #expect(RenameTemplate.render("   ", context: context) == "anh")
    #expect(RenameTemplate.render("{khongco}", context: context) == "{khongco}")
    #expect(RenameTemplate.needsMetadata("{ngay}") && !RenameTemplate.needsMetadata("{ten} {so}"))
}

@Test func resizeTargets() {
    let size = CGSize(width: 4000, height: 3000)
    #expect(ResizeMode.longEdge(1600).targetLongEdge(for: size) == 1600)
    #expect(ResizeMode.width(2000).targetLongEdge(for: size) == 2000)
    #expect(ResizeMode.height(1500).targetLongEdge(for: size) == 2000)
    #expect(ResizeMode.percent(25).targetLongEdge(for: size) == 1000)
    #expect(ResizeMode.longEdge(8000).targetLongEdge(for: size) == nil) // không phóng to
    #expect(ResizeMode.none.targetLongEdge(for: size) == nil)
}

@Test func presetsRoundTrip() throws {
    let defaults = try #require(UserDefaults(suiteName: "ViePreviewTests-\(UUID().uuidString)"))
    #expect(ExportPresetLibrary.load(defaults: defaults).count == ExportPreset.builtIns.count)
    var custom = ExportPreset(name: "Của tôi", options: ExportOptions(
        resize: .percent(50), format: .format(.png), metadata: .removeAll,
        watermark: Watermark(text: "© Tôi"), nameTemplate: "{so:2}"
    ))
    custom.isBuiltIn = false
    ExportPresetLibrary.saveUserPresets(ExportPreset.builtIns + [custom], defaults: defaults)
    let loaded = ExportPresetLibrary.load(defaults: defaults)
    #expect(loaded.count == ExportPreset.builtIns.count + 1)
    #expect(loaded.last == custom)
}

// MARK: - Xử lý

@Test func processResizesAndConverts() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = try write(makeImage(400, 200), folder.appendingPathComponent("a.jpg"))

    let resized = try BatchProcessor.process(url: url, contentType: .jpeg, options: ExportOptions(resize: .longEdge(100)))
    #expect(resized.pixelSize == CGSize(width: 100, height: 50))
    #expect(resized.format == .jpeg)

    let png = try BatchProcessor.process(url: url, contentType: .jpeg, options: ExportOptions(resize: .percent(50), format: .format(.png)))
    #expect(png.format == .png)
    #expect(decode(png.data).width == 200)

    let same = try BatchProcessor.process(url: url, contentType: .jpeg, options: ExportOptions(resize: .longEdge(5000)))
    #expect(same.pixelSize == CGSize(width: 400, height: 200))
}

@Test func metadataPolicies() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = try write(makeImage(64, 64), folder.appendingPathComponent("gps.jpg"), properties: [
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 21.03, kCGImagePropertyGPSLatitudeRef: "N",
                                        kCGImagePropertyGPSLongitude: 105.85, kCGImagePropertyGPSLongitudeRef: "E"] as [CFString: Any],
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifLensModel: "Ống kính thử"] as [CFString: Any],
    ])
    let sourceExif = try properties(of: Data(contentsOf: url))[kCGImagePropertyExifDictionary] as? [CFString: Any]
    #expect(sourceExif?[kCGImagePropertyExifLensModel] as? String == "Ống kính thử")

    let kept = try BatchProcessor.process(url: url, contentType: .jpeg, options: ExportOptions(metadata: .keep))
    #expect(properties(of: kept.data)[kCGImagePropertyGPSDictionary] != nil)

    let noGPS = try BatchProcessor.process(url: url, contentType: .jpeg, options: ExportOptions(metadata: .removeLocation))
    let noGPSProps = properties(of: noGPS.data)
    #expect(noGPSProps[kCGImagePropertyGPSDictionary] == nil)
    let exif = noGPSProps[kCGImagePropertyExifDictionary] as? [CFString: Any]
    #expect(exif?[kCGImagePropertyExifLensModel] as? String == "Ống kính thử")

    let clean = try BatchProcessor.process(url: url, contentType: .jpeg, options: ExportOptions(metadata: .removeAll))
    let cleanProps = properties(of: clean.data)
    #expect(cleanProps[kCGImagePropertyGPSDictionary] == nil)
    #expect((cleanProps[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifLensModel] == nil)
}

@Test func jpegFromTransparentPNGHasWhiteBackground() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = try write(makeImage(40, 20, alpha: true), folder.appendingPathComponent("t.png"), type: .png)
    let result = try BatchProcessor.process(url: url, contentType: .png, options: ExportOptions(format: .format(.jpeg), quality: 1))
    let pixel = rgb(decode(result.data), x: 35, y: 10) // nửa phải trong suốt
    #expect(pixel.0 > 240 && pixel.1 > 240 && pixel.2 > 240)
}

@Test func watermarkChangesCorner() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = try write(makeImage(600, 400), folder.appendingPathComponent("w.png"), type: .png)
    let plain = try BatchProcessor.process(url: url, contentType: .png, options: ExportOptions())
    let marked = try BatchProcessor.process(url: url, contentType: .png, options: ExportOptions(
        watermark: Watermark(text: "VIEPREVIEW", position: .bottomRight, opacity: 1, relativeSize: 0.1)
    ))
    #expect(plain.data != marked.data)
    // Góc trên-trái không đổi.
    let a = rgb(decode(plain.data), x: 10, y: 10), b = rgb(decode(marked.data), x: 10, y: 10)
    #expect(a == b)
}

@Test func exportWritesUniqueFiles() async throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let input = folder.appendingPathComponent("in", isDirectory: true)
    try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
    for name in ["b", "a", "c"] {
        try write(makeImage(300, 200), input.appendingPathComponent("\(name).jpg"))
    }
    let files = try FolderScanner.sorted(FolderScanner.scanSync(folder: input, includeSubfolders: false), by: .name, ascending: true)
    let output = folder.appendingPathComponent("out", isDirectory: true)

    let counter = Counter()
    let summary = await BatchProcessor.export(
        files: files,
        options: ExportOptions(resize: .longEdge(150), format: .format(.png), nameTemplate: "anh"),
        to: output,
        progress: { counter.set($0) }
    )
    #expect(summary.succeeded == 3)
    #expect(summary.failed == 0)
    #expect(counter.value == 3)
    let names = try FileManager.default.contentsOfDirectory(atPath: output.path).sorted()
    #expect(names == ["anh (2).png", "anh (3).png", "anh.png"])

    // Chạy lại: không ghi đè, tạo tên mới.
    let again = await BatchProcessor.export(files: Array(files.prefix(1)), options: ExportOptions(nameTemplate: "anh", ), to: output, progress: { _ in })
    #expect(again.results.first?.output?.lastPathComponent == "anh.jpg")

    let estimate = await BatchProcessor.estimate(files: files, options: ExportOptions(resize: .longEdge(50)))
    #expect(estimate != nil)
    #expect((estimate?.estimatedOutput ?? .max) < (estimate?.totalInput ?? 0))
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = 0
    var value: Int { lock.withLock { stored } }
    func set(_ v: Int) { lock.withLock { stored = max(stored, v) } }
}

// MARK: - Đổi tên

@Test func batchRenameHandlesCollisionsAndSwaps() throws {
    let folder = try tempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    for name in ["x.jpg", "y.jpg", "keep.jpg"] {
        try write(makeImage(8, 8), folder.appendingPathComponent(name))
    }
    let all = try FolderScanner.sorted(FolderScanner.scanSync(folder: folder, includeSubfolders: false), by: .name, ascending: true)
    let targets = all.filter { $0.name != "keep.jpg" } // x, y

    // Cùng một tên cho 2 tệp + tránh trùng "keep.jpg" có sẵn.
    let plan = BatchRenamer.planSync(files: targets, template: "keep", startNumber: 1)
    #expect(plan.map(\.destination.lastPathComponent) == ["keep (2).jpg", "keep (3).jpg"])

    // Hoán đổi tên x ↔ y.
    let swap = [
        RenamePlanItem(source: folder.appendingPathComponent("x.jpg"), destination: folder.appendingPathComponent("y.jpg")),
        RenamePlanItem(source: folder.appendingPathComponent("y.jpg"), destination: folder.appendingPathComponent("x.jpg")),
    ]
    let xBefore = try Data(contentsOf: folder.appendingPathComponent("x.jpg"))
    let outcome = BatchRenamer.apply(swap)
    #expect(outcome.renamed.count == 2 && outcome.failed.isEmpty)
    #expect(try Data(contentsOf: folder.appendingPathComponent("y.jpg")) == xBefore)

    // Đánh số rồi hoàn tác.
    let numbered = BatchRenamer.planSync(files: targets, template: "Anh {so:2}", startNumber: 1)
    #expect(numbered.map(\.destination.lastPathComponent) == ["Anh 01.jpg", "Anh 02.jpg"])
    let done = BatchRenamer.apply(numbered)
    #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["Anh 01.jpg", "Anh 02.jpg", "keep.jpg"])
    _ = BatchRenamer.apply(BatchRenamer.reversed(done.renamed))
    #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["x.jpg", "y.jpg", "keep.jpg"])
}
