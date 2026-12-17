import Foundation

/// One step of a guide. Pictures are PNG.
public struct GuideStep: Identifiable, Equatable {
    public let id: UUID; public var text: String, png: Data, width: Int, height: Int
    public init(text: String, png: Data, width: Int, height: Int) { id = UUID(); self.text = text; self.png = png; self.width = width; self.height = height }
    /// The program didn't say what was clicked, so somebody has to.
    public var nameless: Bool { text.contains(Wording.unknown) }
}

/// The sentences, the same ones as on Windows.
public enum Wording {
    public static let unknown = "the spot marked in the picture"
    public static func clean(_ s: String, _ most: Int) -> String {
        let t = s.unicodeScalars.map { $0.value < 32 || $0.value == 0xA0 ? " " : String($0) }.joined().split(separator: " ").joined(separator: " ")
        return t.count > most ? t.prefix(most - 1) + "…" : t
    }
    /// The "Save" button
    public static func quote(_ name: String, _ kind: String) -> String { kind.isEmpty ? "“\(name)”" : "the “\(name)” \(kind)" }
    public static func sentence(_ what: String?, right: Bool, app: String?) -> String {
        let t = (right ? "ight-click " : "lick ") + (what ?? unknown)
        guard let app, !app.isEmpty else { return (right ? "R" : "C") + t }
        return "In \(app), " + (right ? "r" : "c") + t
    }
    public static func doubled(_ s: String) -> String {
        for (a, b) in [("Click ", "Double-click "), (", click ", ", double-click ")] {
            if let r = s.range(of: a), a != "Click " || r.lowerBound == s.startIndex { return s.replacingCharacters(in: r, with: b) }
        }
        return s
    }
}

public enum GuideExport {
    static func esc(_ s: String) -> String {
        var o = ""
        for c in s.unicodeScalars {
            switch c { case "&": o += "&amp;"; case "<": o += "&lt;"; case ">": o += "&gt;"; case "\"": o += "&quot;"; case "\n": o += " "
            default: if c.value >= 32 && c.value != 0xFFFE && c.value != 0xFFFF { o.unicodeScalars.append(c) } }
        }
        return o
    }

    /// One self-contained page, pictures included.
    public static func html(_ title: String, _ steps: [GuideStep]) -> Data {
        let t = esc(title)
        var d = Data("""
        <!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>\(t)</title><style>
        :root{color-scheme:light dark}body{font:17px/1.47 -apple-system,BlinkMacSystemFont,Inter,'Segoe UI',sans-serif;margin:0;background:#fff;color:#1d1d1f}main{max-width:860px;margin:auto;padding:48px 20px}
        h1{font-size:44px;letter-spacing:-.02em;line-height:1.1;margin:0 0 4px}p.n{color:#6e6e73;margin:0 0 32px}section{background:#f5f5f7;border-radius:18px;padding:22px;margin:0 0 20px;break-inside:avoid}
        h2{font-size:18px;font-weight:600;margin:0;display:flex;gap:12px}h2 b{flex:none;width:28px;height:28px;border-radius:50%;background:#d6302a;color:#fff;font-size:14px;display:grid;place-items:center}
        img{max-width:100%;height:auto;border-radius:10px;border:1px solid #e8e8ed;margin-top:16px;display:block}@media(prefers-color-scheme:dark){body{background:#000;color:#f5f5f7}section{background:#1d1d1f}img{border-color:#3a3a3e}}
        @media print{body{background:#fff;color:#000}section{padding:0;background:#fff}main{padding:0}}</style></head><body><main><h1>\(t)</h1><p class="n">\(steps.count) \(steps.count == 1 ? "step" : "steps")</p>
        """.utf8)
        for (i, s) in steps.enumerated() {
            let x = esc(s.text)
            d.append(Data("<section><h2><b>\(i + 1)</b><span>\(x)</span></h2><img alt=\"\(x)\" src=\"data:image/png;base64,".utf8)); d.append(s.png.base64EncodedData()); d.append(Data("\"></section>".utf8))
        }
        d.append(Data("</main></body></html>".utf8)); return d
    }

    /// A Word document.
    public static func docx(_ title: String, _ steps: [GuideStep]) -> Data {
        let X = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>", O = "http://schemas.openxmlformats.org", W = O + "/wordprocessingml/2006/main", R = O + "/officeDocument/2006/relationships", P = O + "/package/2006", A = O + "/drawingml/2006"
        var z = Zip()
        z.add("[Content_Types].xml", X + "<Types xmlns=\"\(P)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Default Extension=\"png\" ContentType=\"image/png\"/><Override PartName=\"/word/document.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml\"/><Override PartName=\"/word/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml\"/></Types>")
        z.add("_rels/.rels", X + "<Relationships xmlns=\"\(P)/relationships\"><Relationship Id=\"rId1\" Type=\"\(R)/officeDocument\" Target=\"word/document.xml\"/></Relationships>")
        z.add("word/styles.xml", X + "<w:styles xmlns:w=\"\(W)\"><w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii=\"Aptos\" w:hAnsi=\"Aptos\" w:cs=\"Arial\"/><w:sz w:val=\"22\"/></w:rPr></w:rPrDefault></w:docDefaults><w:style w:type=\"paragraph\" w:default=\"1\" w:styleId=\"Normal\"><w:name w:val=\"Normal\"/></w:style>"
            + "<w:style w:type=\"paragraph\" w:styleId=\"Title\"><w:name w:val=\"Title\"/><w:basedOn w:val=\"Normal\"/><w:pPr><w:spacing w:after=\"240\"/></w:pPr><w:rPr><w:b/><w:sz w:val=\"48\"/></w:rPr></w:style><w:style w:type=\"paragraph\" w:styleId=\"Heading1\"><w:name w:val=\"heading 1\"/><w:basedOn w:val=\"Normal\"/><w:pPr><w:keepNext/><w:spacing w:before=\"320\" w:after=\"120\"/><w:outlineLvl w:val=\"0\"/></w:pPr><w:rPr><w:b/><w:sz w:val=\"26\"/></w:rPr></w:style></w:styles>")
        var rel = X + "<Relationships xmlns=\"\(P)/relationships\"><Relationship Id=\"rIdS\" Type=\"\(R)/styles\" Target=\"styles.xml\"/>"
        var d = X + "<w:document xmlns:w=\"\(W)\" xmlns:r=\"\(R)\" xmlns:wp=\"\(A)/wordprocessingDrawing\" xmlns:a=\"\(A)/main\" xmlns:pic=\"\(A)/picture\"><w:body><w:p><w:pPr><w:pStyle w:val=\"Title\"/></w:pPr><w:r><w:t>\(esc(title))</w:t></w:r></w:p>"
        for (i, s) in steps.enumerated() {
            let n = i + 1, t = esc(s.text), w = Double(max(1, s.width)) * 9525, h = Double(max(1, s.height)) * 9525, k = min(1, min(5_943_600 / w, 3_291_840 / h)), e = "cx=\"\(Int(w * k))\" cy=\"\(Int(h * k))\""
            z.add("word/media/image\(n).png", s.png); rel += "<Relationship Id=\"rId\(n)\" Type=\"\(R)/image\" Target=\"media/image\(n).png\"/>"
            d += "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr><w:r><w:t xml:space=\"preserve\">\(n).  \(t)</w:t></w:r></w:p><w:p><w:r><w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\"><wp:extent \(e)/><wp:docPr id=\"\(n)\" name=\"Step \(n)\" descr=\"\(t)\"/><a:graphic><a:graphicData uri=\"\(A)/picture\"><pic:pic><pic:nvPicPr><pic:cNvPr id=\"\(n)\" name=\"image\(n).png\"/><pic:cNvPicPr/></pic:nvPicPr>"
            d += "<pic:blipFill><a:blip r:embed=\"rId\(n)\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext \(e)/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom><a:ln w=\"6350\"><a:solidFill><a:srgbClr val=\"D5D5DA\"/></a:solidFill></a:ln></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r></w:p>"
        }
        d += "<w:sectPr><w:pgSz w:w=\"12240\" w:h=\"15840\"/><w:pgMar w:top=\"1440\" w:right=\"1440\" w:bottom=\"1440\" w:left=\"1440\" w:header=\"720\" w:footer=\"720\" w:gutter=\"0\"/></w:sectPr></w:body></w:document>"
        z.add("word/document.xml", d); z.add("word/_rels/document.xml.rels", rel + "</Relationships>"); return z.done()
    }

    /// A file name made from the guide's title.
    public static func fileName(_ title: String) -> String {
        let s = Wording.clean(String(title.map { "/\\:*?\"<>|".contains($0) ? " " : $0 }), 80).trimmingCharacters(in: CharacterSet(charactersIn: ". ")); return s.isEmpty ? "Guide" : s
    }
}

/// Files stored as they are: the pictures are compressed already.
struct Zip {
    private var out = Data(), dir = Data(), count = 0
    private static let table: [UInt32] = (0..<256).map { i in (0..<8).reduce(UInt32(i)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 } }
    private static func crc(_ d: Data) -> UInt32 { ~d.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) } }
    private static func le(_ d: inout Data, _ v: Int, _ bytes: Int) { for i in 0..<bytes { d.append(UInt8((v >> (8 * i)) & 255)) } }
    mutating func add(_ name: String, _ s: String) { add(name, Data(s.utf8)) }
    mutating func add(_ name: String, _ d: Data) {
        let at = out.count, n = Data(name.utf8); var h = Data()
        for (v, b) in [(20, 2), (0, 2), (0, 2), (0, 2), (0x5A21, 2), (Int(Zip.crc(d)), 4), (d.count, 4), (d.count, 4), (n.count, 2), (0, 2)] { Zip.le(&h, v, b) }
        Zip.le(&out, 0x0403_4b50, 4); out.append(h); out.append(n); out.append(d)
        Zip.le(&dir, 0x0201_4b50, 4); Zip.le(&dir, 20, 2); dir.append(h); for (v, b) in [(0, 2), (0, 2), (0, 2), (0, 4), (at, 4)] { Zip.le(&dir, v, b) }; dir.append(n); count += 1
    }
    mutating func done() -> Data {
        let a = out.count, b = dir.count; out.append(dir)
        for (v, n) in [(0x0605_4b50, 4), (0, 4), (count, 2), (count, 2), (b, 4), (a, 4), (0, 2)] { Zip.le(&out, v, n) }
        return out
    }
}
