import CoreGraphics
import CoreImage
import CoreText
import Foundation

/// Đo và vẽ chữ bằng CoreText.
public enum TextLayout {
    static func font(size: CGFloat) -> CTFont {
        CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)
            ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    }

    static func lines(_ string: String) -> [String] {
        let parts = string.components(separatedBy: "\n")
        return parts.isEmpty ? [""] : parts
    }

    static func lineHeight(_ font: CTFont) -> CGFloat {
        CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)
    }

    static func attributed(_ string: String, _ attributes: [CFString: Any]) -> NSAttributedString {
        var converted: [NSAttributedString.Key: Any] = [:]
        for (key, value) in attributes { converted[NSAttributedString.Key(key as String)] = value }
        return NSAttributedString(string: string, attributes: converted)
    }

    public static func size(of string: String, fontSize: CGFloat) -> CGSize {
        let font = font(size: fontSize)
        let lines = lines(string)
        var width: CGFloat = 0
        for line in lines {
            let ctLine = CTLineCreateWithAttributedString(attributed(line, [kCTFontAttributeName: font]))
            width = max(width, CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil)))
        }
        return CGSize(width: max(width, fontSize * 0.5), height: lineHeight(font) * CGFloat(lines.count))
    }
}

/// Vẽ chú thích và xuất ảnh đã chỉnh sửa.
/// Mọi hàm vẽ nhận một CGContext có gốc ở góc trên-trái, y hướng xuống, đơn vị = pixel ảnh.
public final class AnnotationRenderer: @unchecked Sendable {
    public static let shared = AnnotationRenderer()

    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let patchCache = NSCache<NSString, PatchBox>()

    private final class PatchBox {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    public init() {
        patchCache.countLimit = 64
    }

    // MARK: - Vẽ

    public func draw(_ annotations: [Annotation], base: CGImage, in context: CGContext) {
        for annotation in annotations where annotation.isRedaction {
            drawRedaction(annotation, base: base, in: context)
        }
        for annotation in annotations where !annotation.isRedaction {
            Self.drawVector(annotation, in: context)
        }
    }

    static func drawVector(_ annotation: Annotation, in context: CGContext) {
        let color = annotation.color.cgColor
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(annotation.lineWidth)
        context.setLineJoin(.round)
        context.setLineCap(.round)

        switch annotation.kind {
        case let .arrow(from, to):
            drawArrow(from: from, to: to, lineWidth: annotation.lineWidth, in: context)
        case let .rectangle(rect):
            context.stroke(rect)
        case let .ellipse(rect):
            context.strokeEllipse(in: rect)
        case let .highlight(rect):
            context.setBlendMode(.multiply)
            context.setFillColor(annotation.color.withAlpha(0.55).cgColor)
            context.fill(rect)
        case let .text(origin, string, fontSize):
            drawText(string, origin: origin, fontSize: fontSize, color: annotation.color, in: context)
        case let .step(center, number, radius):
            let circle = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.fillEllipse(in: circle)
            context.setStrokeColor(annotation.color.contrasting.cgColor)
            context.setLineWidth(max(radius * 0.12, 1))
            context.strokeEllipse(in: circle.insetBy(dx: radius * 0.06, dy: radius * 0.06))
            let text = "\(number)"
            let fontSize = radius * (text.count > 1 ? 0.95 : 1.15)
            let size = TextLayout.size(of: text, fontSize: fontSize)
            drawText(
                text,
                origin: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2),
                fontSize: fontSize,
                color: annotation.color.contrasting,
                halo: false,
                in: context
            )
        case .blur, .pixelate:
            break
        }
    }

    static func drawArrow(from: CGPoint, to: CGPoint, lineWidth: CGFloat, in context: CGContext) {
        let dx = to.x - from.x, dy = to.y - from.y
        let length = hypot(dx, dy)
        guard length > 1 else { return }
        let headLength = min(max(lineWidth * 4, 10), length * 0.6)
        let headWidth = headLength * 0.9
        let ux = dx / length, uy = dy / length
        let headBase = CGPoint(x: to.x - ux * headLength * 0.8, y: to.y - uy * headLength * 0.8)

        context.move(to: from)
        context.addLine(to: headBase)
        context.strokePath()

        let back = CGPoint(x: to.x - ux * headLength, y: to.y - uy * headLength)
        context.move(to: to)
        context.addLine(to: CGPoint(x: back.x + uy * headWidth / 2, y: back.y - ux * headWidth / 2))
        context.addLine(to: CGPoint(x: back.x - uy * headWidth / 2, y: back.y + ux * headWidth / 2))
        context.closePath()
        context.fillPath()
    }

    static func drawText(
        _ string: String,
        origin: CGPoint,
        fontSize: CGFloat,
        color: RGBAColor,
        halo: Bool = true,
        in context: CGContext
    ) {
        let font = TextLayout.font(size: fontSize)
        let ascent = CTFontGetAscent(font)
        let lineHeight = TextLayout.lineHeight(font)
        for (index, line) in TextLayout.lines(string).enumerated() where !line.isEmpty {
            context.saveGState()
            context.translateBy(x: origin.x, y: origin.y + ascent + CGFloat(index) * lineHeight)
            context.scaleBy(x: 1, y: -1) // CoreText vẽ theo trục y hướng lên
            context.textMatrix = .identity
            context.setLineJoin(.round)
            if halo {
                let outline = TextLayout.attributed(line, [
                    kCTFontAttributeName: font,
                    kCTStrokeColorAttributeName: color.contrasting.cgColor,
                    kCTStrokeWidthAttributeName: 16 as CGFloat,
                ])
                context.textPosition = .zero
                CTLineDraw(CTLineCreateWithAttributedString(outline), context)
            }
            let fill = TextLayout.attributed(line, [
                kCTFontAttributeName: font,
                kCTForegroundColorAttributeName: color.cgColor,
            ])
            context.textPosition = .zero
            CTLineDraw(CTLineCreateWithAttributedString(fill), context)
            context.restoreGState()
        }
    }

    /// Vẽ CGImage đúng chiều vào context có trục y hướng xuống.
    public static func drawUpright(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    // MARK: - Làm mờ / pixelate

    private func drawRedaction(_ annotation: Annotation, base: CGImage, in context: CGContext) {
        let rect: CGRect
        let isBlur: Bool
        switch annotation.kind {
        case let .blur(r): rect = r; isBlur = true
        case let .pixelate(r): rect = r; isBlur = false
        default: return
        }
        let bounds = CGRect(x: 0, y: 0, width: base.width, height: base.height)
        let region = rect.integral.intersection(bounds)
        guard !region.isNull, region.width >= 2, region.height >= 2 else { return }

        let key = "\(ObjectIdentifier(base).hashValue)|\(isBlur)|\(region.debugDescription)" as NSString
        let patch: CGImage
        if let cached = patchCache.object(forKey: key) {
            patch = cached.image
        } else {
            guard let made = makePatch(region: region, blur: isBlur, base: base) else { return }
            patchCache.setObject(PatchBox(made), forKey: key)
            patch = made
        }
        Self.drawUpright(patch, in: region, context: context)
    }

    private func makePatch(region: CGRect, blur: Bool, base: CGImage) -> CGImage? {
        let image = CIImage(cgImage: base).clampedToExtent()
        // CIImage có gốc ở góc dưới-trái.
        let ciRect = CGRect(
            x: region.minX,
            y: CGFloat(base.height) - region.maxY,
            width: region.width,
            height: region.height
        )
        let side = min(region.width, region.height)
        let filtered: CIImage
        if blur {
            filtered = image.applyingGaussianBlur(sigma: max(6, side / 5))
        } else {
            filtered = image.applyingFilter("CIPixellate", parameters: [
                kCIInputScaleKey: max(8, side / 8),
                kCIInputCenterKey: CIVector(x: ciRect.minX, y: ciRect.minY),
            ])
        }
        return ciContext.createCGImage(filtered.cropped(to: ciRect), from: ciRect)
    }

    // MARK: - Xuất ảnh

    /// Ảnh nền + chú thích, rồi cắt theo vùng cắt.
    public func render(base: CGImage, document: EditDocument) -> CGImage? {
        let width = base.width, height = base.height
        let rgbSpace = base.colorSpace.flatMap { $0.model == .rgb ? $0 : nil }
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        func makeContext(_ space: CGColorSpace) -> CGContext? {
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        }
        guard let context = rgbSpace.flatMap(makeContext) ?? makeContext(sRGB) else { return nil }
        context.interpolationQuality = .high
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)

        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        Self.drawUpright(base, in: bounds, context: context)
        draw(document.annotations, base: base, in: context)
        guard let composed = context.makeImage() else { return nil }

        guard let crop = document.crop?.integral.intersection(bounds), !crop.isNull, !crop.isEmpty, crop != bounds else {
            return composed
        }
        return composed.cropping(to: crop)
    }

    @concurrent
    public func renderAsync(base: CGImage, document: EditDocument) async -> CGImage? {
        render(base: base, document: document)
    }

    /// Xoay/lật ảnh nền.
    public func apply(_ operation: OrientationOperation, to image: CGImage) -> CGImage? {
        var oriented = CIImage(cgImage: image).oriented(operation.imageOrientation)
        oriented = oriented.transformed(by: CGAffineTransform(
            translationX: -oriented.extent.minX, y: -oriented.extent.minY
        ))
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        return ciContext.createCGImage(oriented, from: oriented.extent, format: .RGBA8, colorSpace: space)
    }
}
