import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
public typealias PlatformColor = UIColor
typealias PlatformFont = UIFont
extension UIColor { convenience init(srgbRed r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha a: CGFloat) { self.init(red: r, green: g, blue: b, alpha: a) } }
/// Text drawn inside goes to this context, whose y axis points down.
func drawing(in c: CGContext, _ f: () -> Void) { UIGraphicsPushContext(c); f(); UIGraphicsPopContext() }
#else
import AppKit
public typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
func drawing(in c: CGContext, _ f: () -> Void) { NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true); f(); NSGraphicsContext.restoreGraphicsState() }
#endif

public enum Tool: Int, CaseIterable, Sendable {
    case select, arrow, box, mark, write, number, blur, crop
    public var name: String { ["Select", "Arrow", "Box", "Highlight", "Text", "Number", "Blur", "Crop"][rawValue] }
    public var symbol: String { ["cursorarrow", "arrow.up.right", "rectangle", "highlighter", "textformat", "1.circle", "square.grid.3x3.fill", "crop"][rawValue] }
}

/// Something added to a picture. Positions are pixels from the picture's top left.
public struct Mark {
    public var tool: Tool, a: CGPoint, b: CGPoint, color: Int, unit: CGFloat, text = "", n = 0
    public init(_ tool: Tool, _ a: CGPoint, _ b: CGPoint, color: Int = 0, unit: CGFloat = 1, text: String = "", n: Int = 0) { self.tool = tool; self.a = a; self.b = b; self.color = color; self.unit = unit; self.text = text; self.n = n }
    var rect: CGRect { CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }
    public var bounds: CGRect {
        switch tool {
        case .number: return CGRect(x: a.x - 17 * unit, y: a.y - 17 * unit, width: 34 * unit, height: 34 * unit)
        case .write: let s = Markup.string(text.isEmpty ? " " : text, 22 * unit, .black).size(); return CGRect(origin: a, size: s)
        default: return rect
        }
    }
}

public enum Markup {
    public static let colors: [PlatformColor] = [0xFF3B30, 0xFF9500, 0xFFCC00, 0x34C759, 0x0A84FF, 0x1D1D1F].map { (v: Int) in PlatformColor(srgbRed: CGFloat(v >> 16) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!

    static func string(_ s: String, _ size: CGFloat, _ c: PlatformColor, outline: CGFloat = 0) -> NSAttributedString {
        var a: [NSAttributedString.Key: Any] = [.font: PlatformFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: c]
        if outline > 0 { a[.strokeWidth] = outline / size * 100; a[.strokeColor] = c }
        return NSAttributedString(string: s, attributes: a)
    }

    /// Draws in a fresh picture whose y axis points down, like the positions above.
    static func make(_ w: Int, _ h: Int, _ f: (CGContext) -> Void) -> CGImage? {
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1); c.interpolationQuality = .high
        drawing(in: c) { f(c) }
        return c.makeImage()
    }
    static func place(_ i: CGImage, _ r: CGRect, _ c: CGContext) { c.saveGState(); c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1); c.draw(i, in: CGRect(origin: .zero, size: r.size)); c.restoreGState() }

    /// The picture with everything added to it. Blurs go underneath. Expects a y axis that points down.
    public static func paint(_ base: CGImage, _ marks: [Mark], _ c: CGContext) {
        place(base, CGRect(x: 0, y: 0, width: base.width, height: base.height), c)
        for m in marks where m.tool == .blur { blur(m, base, c) }
        for m in marks where m.tool != .blur { draw(m, c) }
    }
    public static func flatten(_ base: CGImage, _ marks: [Mark]) -> CGImage { make(base.width, base.height) { paint(base, marks, $0) } ?? base }

    /// Large solid blocks averaged from the picture: the original detail is gone.
    private static func blur(_ m: Mark, _ base: CGImage, _ c: CGContext) {
        let r = m.rect.integral.intersection(CGRect(x: 0, y: 0, width: base.width, height: base.height)); guard r.width >= 1, r.height >= 1, let part = base.cropping(to: r) else { return }
        let block = max(14 * m.unit, min(r.width, r.height) / 3), nx = max(1, Int(r.width / block)), ny = max(1, Int(r.height / block))
        guard let tiny = make(nx, ny, { place(part, CGRect(x: 0, y: 0, width: nx, height: ny), $0) }) else { c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fill(r); return }
        c.saveGState(); c.interpolationQuality = .none; place(tiny, r, c); c.restoreGState()
    }

    private static func draw(_ m: Mark, _ c: CGContext) {
        let u = m.unit, color = colors[m.color].cgColor; c.saveGState(); defer { c.restoreGState() }; c.setLineJoin(.round)
        switch m.tool {
        case .arrow:
            var d = CGVector(dx: m.b.x - m.a.x, dy: m.b.y - m.a.y); let l = hypot(d.dx, d.dy); guard l >= 2 else { return }; d.dx /= l; d.dy /= l
            let head = min(l * 0.6, 20 * u), wide = head * 0.55, half = 2.4 * u
            func at(_ along: CGFloat, _ side: CGFloat) -> CGPoint { CGPoint(x: m.a.x + d.dx * along - d.dy * side, y: m.a.y + d.dy * along + d.dx * side) }
            let p = CGMutablePath(); p.addLines(between: [at(0, half * 0.45), at(l - head * 0.85, half), at(l - head, wide), m.b, at(l - head, -wide), at(l - head * 0.85, -half), at(0, -half * 0.45)]); p.closeSubpath()
            c.addPath(p); c.setStrokeColor(CGColor(gray: 1, alpha: 0.8)); c.setLineWidth(3 * u); c.strokePath(); c.addPath(p); c.setFillColor(color); c.fillPath()
        case .box:
            let r = m.rect, k = min(5 * u, r.width / 2, r.height / 2); c.addPath(CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil)); c.setStrokeColor(color); c.setLineWidth(4 * u); c.strokePath()
        case .mark: c.setFillColor(color.copy(alpha: 0.35)!); c.fill(m.rect)
        case .number:
            for (r, f) in [(17 * u, CGColor(gray: 1, alpha: 0.9)), (15 * u, color)] { c.setFillColor(f); c.fillEllipse(in: CGRect(x: m.a.x - r, y: m.a.y - r, width: 2 * r, height: 2 * r)) }
            let s = string("\(m.n)", (m.n > 99 ? 12 : 17) * u, m.color == 2 ? .black : .white), z = s.size(); s.draw(at: CGPoint(x: m.a.x - z.width / 2, y: m.a.y - z.height / 2))
        case .write: string(m.text, 22 * u, .white, outline: 5 * u).draw(at: m.a); string(m.text, 22 * u, colors[m.color]).draw(at: m.a)
        case .select, .blur, .crop: break
        }
    }

    /// A white margin, rounded corners and a soft shadow, for pasting into documents.
    public static func margin(_ w: Int) -> CGFloat { CGFloat(max(24, min(64, w / 24))) }
    public static func paintFramed(_ i: CGImage, _ c: CGContext, scale: CGFloat = 1) {
        let m = margin(i.width), r = CGRect(x: m, y: m, width: CGFloat(i.width), height: CGFloat(i.height)), p = CGPath(roundedRect: r, cornerWidth: min(10, r.width / 2), cornerHeight: min(10, r.height / 2), transform: nil)
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(r.insetBy(dx: -m, dy: -m)); c.saveGState(); c.setShadow(offset: .zero, blur: m * 0.6 * scale, color: CGColor(gray: 0, alpha: 0.4)); c.addPath(p); c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fillPath(); c.restoreGState()
        c.saveGState(); c.addPath(p); c.clip(); place(i, r, c); c.restoreGState(); c.addPath(p); c.setStrokeColor(CGColor(gray: 0, alpha: 0.15)); c.setLineWidth(1); c.strokePath()
    }
    public static func framed(_ i: CGImage) -> CGImage { let m = Int(margin(i.width)); return make(i.width + 2 * m, i.height + 2 * m) { paintFramed(i, $0) } ?? i }

    /// The ring that shows where a guide's click was.
    public static func click(_ i: CGImage, at p: CGPoint, unit u: CGFloat) -> CGImage {
        make(i.width, i.height) { c in
            place(i, CGRect(x: 0, y: 0, width: i.width, height: i.height), c); let r = CGRect(x: p.x - 24 * u, y: p.y - 24 * u, width: 48 * u, height: 48 * u), o = CGColor(srgbRed: 1, green: 0.48, blue: 0, alpha: 1)
            c.setFillColor(o.copy(alpha: 0.25)!); c.fillEllipse(in: r); c.setStrokeColor(CGColor(gray: 1, alpha: 0.8)); c.setLineWidth(6 * u); c.strokeEllipse(in: r); c.setStrokeColor(o); c.setLineWidth(3.5 * u); c.strokeEllipse(in: r)
        } ?? i
    }

    public static func png(_ i: CGImage) -> Data? {
        let d = NSMutableData(); guard let o = CGImageDestinationCreateWithData(d, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(o, i, nil); return CGImageDestinationFinalize(o) ? d as Data : nil
    }
    public static func image(_ d: Data) -> CGImage? { CGImageSourceCreateWithData(d as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
}
