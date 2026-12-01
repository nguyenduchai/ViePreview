import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ViePreviewCore

// MARK: - Helpers

private func makeTempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("ViePreviewTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func solidImage(width: Int, height: Int, red: CGFloat = 1, green: CGFloat = 0, blue: CGFloat = 0) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

@discardableResult
private func writeImage(
    _ image: CGImage, to url: URL, type: UTType = .png, properties: [CFString: Any] = [:]
) throws -> URL {
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return url
}

// MARK: - FolderScanner

@Test func naturalSortByName() {
    let names = ["img10.jpg", "img2.jpg", "IMG1.jpg", "img20.jpg"]
    let files = names.map { ImageFile(url: URL(fileURLWithPath: "/tmp/\($0)")) }
    let sorted = FolderScanner.sorted(files, by: .name, ascending: true).map(\.name)
    #expect(sorted == ["IMG1.jpg", "img2.jpg", "img10.jpg", "img20.jpg"])
    let descending = FolderScanner.sorted(files, by: .name, ascending: false).map(\.name)
    #expect(descending == ["img20.jpg", "img10.jpg", "img2.jpg", "IMG1.jpg"])
}

@Test func sortBySizeFallsBackToName() {
    let a = ImageFile(url: URL(fileURLWithPath: "/tmp/b.jpg"), fileSize: 10)
    let b = ImageFile(url: URL(fileURLWithPath: "/tmp/a.jpg"), fileSize: 10)
    let c = ImageFile(url: URL(fileURLWithPath: "/tmp/c.jpg"), fileSize: 5)
    #expect(FolderScanner.sorted([a, b, c], by: .size, ascending: true).map(\.name) == ["c.jpg", "a.jpg", "b.jpg"])
    #expect(FolderScanner.sorted([a, b, c], by: .size, ascending: false).map(\.name) == ["a.jpg", "b.jpg", "c.jpg"])
}

@Test func scanFindsOnlySupportedImages() throws {
    let folder = try makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let image = solidImage(width: 8, height: 8)
    try writeImage(image, to: folder.appendingPathComponent("a.png"))
    try writeImage(image, to: folder.appendingPathComponent("b.jpg"), type: .jpeg)
    try writeImage(image, to: folder.appendingPathComponent(".hidden.png"))
    try "hello".write(to: folder.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)
    let sub = folder.appendingPathComponent("sub", isDirectory: true)
    try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
    try writeImage(image, to: sub.appendingPathComponent("c.png"))

    let flat = try FolderScanner.scanSync(folder: folder, includeSubfolders: false)
    #expect(Set(flat.map(\.name)) == ["a.png", "b.jpg"])
    #expect(flat.first { $0.name == "b.jpg" }?.contentType == .jpeg)
    #expect(flat.allSatisfy { $0.fileSize > 0 })

    let deep = try FolderScanner.scanSync(folder: folder, includeSubfolders: true)
    #expect(Set(deep.map(\.name)) == ["a.png", "b.jpg", "c.png"])
}

// MARK: - ImageDecoder

@Test func thumbnailRespectsMaxPixelSize() throws {
    let folder = try makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = try writeImage(solidImage(width: 1200, height: 600), to: folder.appendingPathComponent("big.png"))

    let thumb = try #require(ImageDecoder.thumbnail(at: url, maxPixelSize: 256))
    #expect(max(thumb.width, thumb.height) == 256)
    let full = try #require(ImageDecoder.fullImage(at: url))
    #expect(full.width == 1200 && full.height == 600)
}

@Test func orientationIsApplied() throws {
    let folder = try makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    // Ảnh 100×50 với orientation 6 (xoay 90°) phải hiển thị 50×100.
    let url = try writeImage(
        solidImage(width: 100, height: 50),
        to: folder.appendingPathComponent("rotated.jpg"),
        type: .jpeg,
        properties: [kCGImagePropertyOrientation: 6]
    )
    let full = try #require(ImageDecoder.fullImage(at: url))
    #expect(full.width == 50 && full.height == 100)
    #expect(ImageDecoder.orientedPixelSize(at: url) == CGSize(width: 50, height: 100))
    let metadata = try #require(ImageMetadata.read(from: url))
    #expect(metadata.orientation == 6)
    #expect(metadata.orientedSize == CGSize(width: 50, height: 100))
}

@Test func caches() async throws {
    let folder = try makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = try writeImage(solidImage(width: 300, height: 200), to: folder.appendingPathComponent("x.png"))
    let file = try #require(FolderScanner.imageFile(at: url))

    let provider = ThumbnailProvider()
    #expect(provider.cached(for: file, maxPixelSize: 128) == nil)
    let thumb = await provider.thumbnail(for: file, maxPixelSize: 128)
    #expect(thumb != nil)
    #expect(provider.cached(for: file, maxPixelSize: 128) != nil)

    let loader = FullImageLoader()
    await loader.prefetch([file])
    let image = await loader.image(for: file)
    #expect(image?.width == 300)
    #expect(await loader.cachedImage(for: file) != nil)
}

// MARK: - Thùng rác

@Test func restoreMovesFileBack() throws {
    // Không đụng tới Thùng rác thật: giả lập một tệp "đã vào thùng rác" ở thư mục khác.
    let folder = try makeTempFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let fakeTrash = folder.appendingPathComponent("trash", isDirectory: true)
    try FileManager.default.createDirectory(at: fakeTrash, withIntermediateDirectories: true)
    let trashed = try writeImage(solidImage(width: 4, height: 4), to: fakeTrash.appendingPathComponent("x.png"))
    let original = folder.appendingPathComponent("x.png")

    let result = FileTrash.restoreSync([
        TrashedItem(original: original, trashed: trashed),
        TrashedItem(original: folder.appendingPathComponent("y.png"), trashed: nil),
    ])
    #expect(result.restored == [original])
    #expect(result.failed.count == 1)
    #expect(FileManager.default.fileExists(atPath: original.path))
}

// MARK: - Editing

/// Đọc màu một pixel, toạ độ gốc trên-trái.
private func pixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8) {
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    data.withUnsafeMutableBytes { buffer in
        let context = CGContext(
            data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    let i = (y * image.width + x) * 4
    return (data[i], data[i + 1], data[i + 2])
}

/// Ảnh nửa trái đỏ, nửa phải xanh dương.
private func splitImage(width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    context.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
    context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
    return context.makeImage()!
}

@Test func rotateRightMovesLeftEdgeToTop() throws {
    let image = splitImage(width: 100, height: 50)
    let rotated = try #require(AnnotationRenderer.shared.apply(.rotateRight, to: image))
    #expect(rotated.width == 50 && rotated.height == 100)
    #expect(pixel(rotated, x: 25, y: 10).r > 200)  // trên: đỏ
    #expect(pixel(rotated, x: 25, y: 90).b > 200)  // dưới: xanh

    let flipped = try #require(AnnotationRenderer.shared.apply(.flipHorizontal, to: image))
    #expect(pixel(flipped, x: 10, y: 25).b > 200)
}

@Test func annotationGeometryFollowsRotation() {
    let size = CGSize(width: 100, height: 50)
    let map = OrientationOperation.rotateRight.pointMapper(for: size)
    #expect(map(CGPoint(x: 0, y: 0)) == CGPoint(x: 50, y: 0))      // góc trên-trái → trên-phải
    #expect(map(CGPoint(x: 100, y: 50)) == CGPoint(x: 0, y: 100))

    let document = EditDocument(
        annotations: [Annotation(kind: .rectangle(CGRect(x: 10, y: 5, width: 20, height: 10)))],
        crop: CGRect(x: 0, y: 0, width: 50, height: 50)
    )
    let rotated = document.applying(.rotateRight, imageSize: size)
    #expect(rotated.annotations[0].kind == .rectangle(CGRect(x: 35, y: 10, width: 10, height: 20)))
    #expect(rotated.crop == CGRect(x: 0, y: 0, width: 50, height: 50))

    // Xoay phải rồi xoay trái trở về như cũ.
    let back = rotated.applying(.rotateLeft, imageSize: OrientationOperation.rotateRight.resultingSize(for: size))
    #expect(back == document)
}

@Test func hitTesting() {
    let arrow = Annotation(kind: .arrow(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 100, y: 0)), lineWidth: 2)
    #expect(arrow.contains(CGPoint(x: 50, y: 3), tolerance: 2))
    #expect(!arrow.contains(CGPoint(x: 50, y: 20), tolerance: 2))
    let box = Annotation(kind: .rectangle(CGRect(x: 10, y: 10, width: 20, height: 20)))
    #expect(box.contains(CGPoint(x: 20, y: 20), tolerance: 0))
    #expect(box.offsetBy(dx: 5, dy: -5).kind == .rectangle(CGRect(x: 15, y: 5, width: 20, height: 20)))
}

@Test func renderDrawsAnnotationsAndCrops() throws {
    let base = solidImage(width: 200, height: 100, red: 1, green: 1, blue: 1)
    let document = EditDocument(annotations: [
        Annotation(kind: .rectangle(CGRect(x: 20, y: 20, width: 60, height: 40)), color: .blue, lineWidth: 6),
        Annotation(kind: .text(origin: CGPoint(x: 100, y: 10), string: "Xin chào", fontSize: 20), color: .red),
    ])
    let full = try #require(AnnotationRenderer.shared.render(base: base, document: document))
    #expect(full.width == 200 && full.height == 100)
    let edge = pixel(full, x: 20, y: 40)           // cạnh trái của khung
    #expect(edge.b > 200 && edge.r < 80)
    #expect(pixel(full, x: 50, y: 40) == (255, 255, 255)) // giữa khung vẫn trắng

    var cropped = document
    cropped.crop = CGRect(x: 10, y: 10, width: 50, height: 30)
    let image = try #require(AnnotationRenderer.shared.render(base: base, document: cropped))
    #expect(image.width == 50 && image.height == 30)
    let croppedEdge = pixel(image, x: 10, y: 20)   // (20, 30) trong ảnh gốc
    #expect(croppedEdge.b > 200)
}

@Test func blurMixesColorsAcrossBoundary() throws {
    let base = splitImage(width: 100, height: 40)
    let document = EditDocument(annotations: [Annotation(kind: .blur(CGRect(x: 30, y: 0, width: 40, height: 40)))])
    let image = try #require(AnnotationRenderer.shared.render(base: base, document: document))
    let middle = pixel(image, x: 50, y: 20)
    #expect(middle.r > 40 && middle.b > 40)        // pha trộn đỏ và xanh
    #expect(pixel(image, x: 5, y: 20).r > 240)      // ngoài vùng làm mờ giữ nguyên
}

@Test func exportFormats() throws {
    let image = solidImage(width: 30, height: 20)
    for format in ExportFormat.allCases {
        let data = try #require(ImageExporter.data(for: image, format: format, quality: 0.8))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(decoded.width == 30 && decoded.height == 20, "\(format)")
    }
    #expect(ExportFormat(contentType: .jpeg) == .jpeg)
    #expect(ExportFormat(contentType: .png) == .png)
    #expect(ExportFormat(contentType: .gif) == nil)
}

@Test func recognizesTextInImage() async throws {
    let context = CGContext(
        data: nil, width: 600, height: 160, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 600, height: 160))
    context.translateBy(x: 0, y: 160)
    context.scaleBy(x: 1, y: -1)
    AnnotationRenderer.drawText("HELLO 2026", origin: CGPoint(x: 30, y: 40), fontSize: 64, color: .black, halo: false, in: context)
    let image = try #require(context.makeImage())

    let lines = try await TextRecognizer.recognizeText(in: image)
    #expect(lines.joined(separator: " ").uppercased().contains("HELLO"))
}

// MARK: - Metadata & Histogram

@Test func exifDateWithOffset() throws {
    let date = try #require(ImageMetadata.parseExifDate("2024:05:01 08:30:00", offset: "+07:00"))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    #expect(calendar.component(.hour, from: date) == 1)
    #expect(ImageMetadata.timeZone(fromOffset: "-05:30")?.secondsFromGMT() == -(5 * 3600 + 30 * 60))
}

@Test func gpsSignsFromRefs() {
    let props: [CFString: Any] = [
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: 33.5, kCGImagePropertyGPSLatitudeRef: "S",
            kCGImagePropertyGPSLongitude: 70.25, kCGImagePropertyGPSLongitudeRef: "W",
        ] as [CFString: Any],
    ]
    let metadata = ImageMetadata(properties: props)
    #expect(metadata.latitude == -33.5)
    #expect(metadata.longitude == -70.25)
    #expect(metadata.hasLocation)
}

@Test func histogramOfSolidRed() throws {
    let histogram = try #require(Histogram.compute(from: solidImage(width: 16, height: 16)))
    #expect(histogram.red[255] == 256)
    #expect(histogram.green[0] == 256)
    #expect(histogram.blue[0] == 256)
    #expect(histogram.luminance.reduce(0, +) == 256)
}
