import QuantiCore
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Text stays text, so it can be searched and copied. Two steps to a page where they fit.
public enum GuidePDF {
    static let page = CGRect(x: 0, y: 0, width: 612, height: 792), edge: CGFloat = 54, indent: CGFloat = 30
    public static func make(_ title: String, _ steps: [GuideStep]) -> Data? {
        let out = NSMutableData(); var box = page
        guard let to = CGDataConsumer(data: out), let c = CGContext(consumer: to, mediaBox: &box, [kCGPDFContextTitle: title, kCGPDFContextCreator: "QuantiClip"] as CFDictionary) else { return nil }
        let width = page.width - 2 * edge, bottom = page.height - edge, ink = PlatformColor(white: 0.11, alpha: 1), grey = PlatformColor(white: 0.45, alpha: 1); var y = edge, n = 0
        func text(_ s: String, _ size: CGFloat, _ w: PlatformFont.Weight, _ col: PlatformColor) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: PlatformFont.systemFont(ofSize: size, weight: w), .foregroundColor: col]) }
        func height(_ s: NSAttributedString, _ w: CGFloat) -> CGFloat { ceil(s.boundingRect(with: CGSize(width: w, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height) }
        func put(_ s: NSAttributedString, _ r: CGRect) { s.draw(with: r, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil) }
        func open() {
            n += 1; c.beginPDFPage(nil); c.translateBy(x: 0, y: page.height); c.scaleBy(x: 1, y: -1)
            push(c)
            let s = text("\(n)", 9, .regular, grey); s.draw(at: CGPoint(x: page.midX - s.size().width / 2, y: page.height - 36)); y = edge
        }
        func close() { pop(); c.endPDFPage() }
        open()
        let t = text(title, 26, .bold, ink), th = height(t, width); put(t, CGRect(x: edge, y: y, width: width, height: th)); y += th + 2
        put(text("\(steps.count) \(steps.count == 1 ? "step" : "steps")", 11, .regular, grey), CGRect(x: edge, y: y, width: width, height: 16)); y += 30
        for (i, s) in steps.enumerated() {
            let line = text(s.text, 12.5, .semibold, ink), h = max(20, height(line, width - indent)), w = CGFloat(max(1, s.width)), ph = CGFloat(max(1, s.height)), k = min(width / w, 262 / ph, 0.75), pic = CGSize(width: w * k, height: ph * k)
            if y + h + 10 + pic.height > bottom, y > edge { close(); open() }
            c.setFillColor(CGColor(srgbRed: 0.839, green: 0.188, blue: 0.165, alpha: 1)); c.fillEllipse(in: CGRect(x: edge, y: y, width: 20, height: 20))
            let num = text("\(i + 1)", i > 98 ? 8 : 10.5, .bold, .white), z = num.size(); num.draw(at: CGPoint(x: edge + 10 - z.width / 2, y: y + 10 - z.height / 2)); put(line, CGRect(x: edge + indent, y: y + 2, width: width - indent, height: h)); y += h + 10
            let r = CGRect(x: edge, y: y, width: pic.width, height: pic.height)
            if let p = jpeg(s.png) { Markup.place(p, r, c) }
            c.setStrokeColor(CGColor(gray: 0.83, alpha: 1)); c.setLineWidth(0.5); c.stroke(r); y += pic.height + 24
        }
        close(); c.closePDF(); return out as Data
    }
    /// Stored as a JPEG inside the PDF, which keeps a long guide small enough to email.
    private static func jpeg(_ png: Data) -> CGImage? {
        guard let i = Markup.image(png) else { return nil }
        guard let d = encode(i), let p = CGDataProvider(data: d as CFData) else { return i }
        return CGImage(jpegDataProviderSource: p, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? i
    }
}

#if canImport(UIKit)
private func push(_ c: CGContext) { UIGraphicsPushContext(c) }
private func pop() { UIGraphicsPopContext() }
private func encode(_ i: CGImage) -> Data? { UIImage(cgImage: i).jpegData(compressionQuality: 0.9) }
#else
private func push(_ c: CGContext) { NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: true) }
private func pop() { NSGraphicsContext.restoreGraphicsState() }
private func encode(_ i: CGImage) -> Data? { NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.9]) }
#endif
