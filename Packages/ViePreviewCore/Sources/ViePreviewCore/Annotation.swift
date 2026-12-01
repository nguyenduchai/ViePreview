import CoreGraphics
import Foundation
import ImageIO

/// Màu sRGB đơn giản, Sendable.
public struct RGBAColor: Equatable, Hashable, Sendable {
    public var red: CGFloat
    public var green: CGFloat
    public var blue: CGFloat
    public var alpha: CGFloat

    public init(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }

    public func withAlpha(_ alpha: CGFloat) -> RGBAColor { RGBAColor(red, green, blue, alpha) }

    /// Màu viền tương phản (đen cho màu sáng, trắng cho màu tối).
    public var contrasting: RGBAColor {
        let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        return luminance > 0.6 ? .black : .white
    }

    public static let red = RGBAColor(1, 0.23, 0.19)
    public static let orange = RGBAColor(1, 0.58, 0)
    public static let yellow = RGBAColor(1, 0.84, 0)
    public static let green = RGBAColor(0.2, 0.78, 0.35)
    public static let blue = RGBAColor(0, 0.48, 1)
    public static let purple = RGBAColor(0.69, 0.32, 0.87)
    public static let black = RGBAColor(0, 0, 0)
    public static let white = RGBAColor(1, 1, 1)

    public static let palette: [RGBAColor] = [.red, .orange, .yellow, .green, .blue, .purple, .black, .white]
}

/// Một chú thích vẽ lên ảnh. Toạ độ tính bằng pixel của ảnh nền, gốc ở góc trên-trái, y hướng xuống.
public struct Annotation: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case arrow(from: CGPoint, to: CGPoint)
        case rectangle(CGRect)
        case ellipse(CGRect)
        case highlight(CGRect)
        case text(origin: CGPoint, string: String, fontSize: CGFloat)
        case step(center: CGPoint, number: Int, radius: CGFloat)
        case blur(CGRect)
        case pixelate(CGRect)
    }

    public let id: UUID
    public var kind: Kind
    public var color: RGBAColor
    public var lineWidth: CGFloat

    public init(id: UUID = UUID(), kind: Kind, color: RGBAColor = .red, lineWidth: CGFloat = 4) {
        self.id = id
        self.kind = kind
        self.color = color
        self.lineWidth = lineWidth
    }

    /// Làm mờ / pixelate: luôn vẽ dưới các chú thích khác.
    public var isRedaction: Bool {
        switch kind {
        case .blur, .pixelate: true
        default: false
        }
    }

    public var bounds: CGRect {
        switch kind {
        case let .arrow(from, to):
            return Self.rect(from, to).insetBy(dx: -lineWidth * 2, dy: -lineWidth * 2)
        case let .rectangle(rect), let .ellipse(rect):
            return rect.insetBy(dx: -lineWidth / 2, dy: -lineWidth / 2)
        case let .highlight(rect), let .blur(rect), let .pixelate(rect):
            return rect
        case let .text(origin, string, fontSize):
            return CGRect(origin: origin, size: TextLayout.size(of: string, fontSize: fontSize))
        case let .step(center, _, radius):
            return CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        }
    }

    /// Điểm có nằm trên chú thích không (mũi tên: gần thân; còn lại: trong khung bao).
    public func contains(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        if case let .arrow(from, to) = kind {
            return Self.distance(from: point, toSegment: from, to) <= tolerance + lineWidth
        }
        return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
    }

    public func offsetBy(dx: CGFloat, dy: CGFloat) -> Annotation {
        transformed { CGPoint(x: $0.x + dx, y: $0.y + dy) }
    }

    /// Áp dụng phép biến đổi điểm (dời, xoay, lật). Hình chữ nhật lấy khung bao của hai góc; chữ giữ hướng đứng.
    public func transformed(_ map: (CGPoint) -> CGPoint) -> Annotation {
        var copy = self
        switch kind {
        case let .arrow(from, to):
            copy.kind = .arrow(from: map(from), to: map(to))
        case let .rectangle(rect):
            copy.kind = .rectangle(Self.map(rect, map))
        case let .ellipse(rect):
            copy.kind = .ellipse(Self.map(rect, map))
        case let .highlight(rect):
            copy.kind = .highlight(Self.map(rect, map))
        case let .blur(rect):
            copy.kind = .blur(Self.map(rect, map))
        case let .pixelate(rect):
            copy.kind = .pixelate(Self.map(rect, map))
        case let .text(origin, string, fontSize):
            let size = TextLayout.size(of: string, fontSize: fontSize)
            let center = map(CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2))
            copy.kind = .text(
                origin: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2),
                string: string,
                fontSize: fontSize
            )
        case let .step(center, number, radius):
            copy.kind = .step(center: map(center), number: number, radius: radius)
        }
        return copy
    }

    public static func rect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    static func map(_ rect: CGRect, _ map: (CGPoint) -> CGPoint) -> CGRect {
        Self.rect(map(rect.origin), map(CGPoint(x: rect.maxX, y: rect.maxY)))
    }

    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// Các chỉnh sửa trên một ảnh: chú thích và vùng cắt.
public struct EditDocument: Equatable, Sendable {
    public var annotations: [Annotation] = []
    /// Vùng cắt theo pixel của ảnh nền; nil = giữ nguyên khung.
    public var crop: CGRect?

    public init(annotations: [Annotation] = [], crop: CGRect? = nil) {
        self.annotations = annotations
        self.crop = crop
    }

    public var isEmpty: Bool { annotations.isEmpty && crop == nil }

    /// Biến đổi chú thích và vùng cắt theo phép xoay/lật của ảnh nền.
    public func applying(_ operation: OrientationOperation, imageSize: CGSize) -> EditDocument {
        let map = operation.pointMapper(for: imageSize)
        return EditDocument(
            annotations: annotations.map { $0.transformed(map) },
            crop: crop.map { Annotation.map($0, map) }
        )
    }
}

/// Xoay 90° và lật ảnh.
public enum OrientationOperation: Sendable, CaseIterable {
    case rotateLeft, rotateRight, flipHorizontal, flipVertical

    public func resultingSize(for size: CGSize) -> CGSize {
        switch self {
        case .rotateLeft, .rotateRight: CGSize(width: size.height, height: size.width)
        case .flipHorizontal, .flipVertical: size
        }
    }

    /// Ánh xạ một điểm (gốc trên-trái, y xuống) từ ảnh cũ sang ảnh mới.
    public func pointMapper(for size: CGSize) -> @Sendable (CGPoint) -> CGPoint {
        let w = size.width, h = size.height
        switch self {
        case .rotateRight: return { CGPoint(x: h - $0.y, y: $0.x) }
        case .rotateLeft: return { CGPoint(x: $0.y, y: w - $0.x) }
        case .flipHorizontal: return { CGPoint(x: w - $0.x, y: $0.y) }
        case .flipVertical: return { CGPoint(x: $0.x, y: h - $0.y) }
        }
    }

    var imageOrientation: CGImagePropertyOrientation {
        switch self {
        case .rotateRight: .right
        case .rotateLeft: .left
        case .flipHorizontal: .upMirrored
        case .flipVertical: .downMirrored
        }
    }
}
