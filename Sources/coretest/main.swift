// Checks of the shared parts. Runs on a Mac or on Linux:  swift run coretest [crash-safe.mp4]
import Foundation
import QuantiCore

var bad = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAILED", what); if !ok { bad += 1 } }

for ppm in [-200.0, 0, 200] { // a two-hour meeting
    var f = Follow(), worst = 0.0, jumps = 0
    for i in 0..<720_000 {
        let t = Double(i) * 480 / (48000 * (1 + ppm * 1e-6)), jitter = Double((i * 7919) % 1600 - 800) * 1e-6, before = f.pos
        let a = f.packet(Int64(((t + jitter) * 48000).rounded())); if before >= 0 && f.pos != before { jumps += 1 }
        if i > 6000 { worst = max(worst, abs(Double(f.pos) / 48000 - t) * 1000) }; f.advance(480 + a)
    }
    check(worst < 6 && jumps == 0, "sound clock \(ppm) ppm off, 2 hours: at most \(String(format: "%.1f", worst)) ms out, \(jumps) jumps")
}
do { // two sources, mixed, in odd packet sizes
    let m = Mixer(sources: 2); var out: [Float] = [], at = [0, 0]
    func tone(_ hz: Double, _ a: Double, _ i: Int) -> Float { Float(a * sin(2 * .pi * hz * Double(i) / 48000)) }
    for _ in 0..<600 { for s in 0..<2 { let n = s == 0 ? 480 : 512; let b = (0..<n).map { tone(s == 0 ? 440 : 1000, s == 0 ? 0.3 : 0.1, at[s] + $0) }; b.withUnsafeBufferPointer { m.add(s, at: Int64(at[s]), left: $0.baseAddress!, right: $0.baseAddress!, stride: 1, count: n) }; at[s] += n }
        while let c = m.take(upTo: Int64(min(at[0], at[1]))) { out += c.samples } }
    var worst: Float = 0; for i in 8000..<(out.count / 2) { worst = max(worst, abs(out[i * 2] - tone(440, 0.3, i) - tone(1000, 0.1, i))) }
    check(worst < 1e-4, "mixing two sources is exact (error \(worst))"); check(m.takePeak(0) > 0.29 && m.takePeak(0) == 0, "level meters"); check(out[0] == 0 && out[9000] == 0, "quiet start")
}
check(Plan.encodedSize(5120, 2880) == (4096, 2304), "5K screens fit the encoder"); check(Plan.encodedSize(1281, 721) == (1280, 720), "odd sizes made even")
let gb = Plan.gigabytesPerHour(1920, 1080, fps: 15, quality: .small, audio: true); check(gb > 0.4 && gb < 0.6, "meeting size \(String(format: "%.2f", gb)) GB an hour")
check(Plan.clock(3725) == "01:02:05", "clock")
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qctest-\(UUID().uuidString)")
let (u1, _) = try Files.create(in: dir, name: "Meeting", ext: "mp4"), (u2, _) = try Files.create(in: dir, name: "Meeting", ext: "mp4"); check(u1 != u2 && u2.lastPathComponent == "Meeting (2).mp4", "names never collide")
for m in Mode.allCases { let s = ModeSettings.standard(m); check(try JSONDecoder().decode(ModeSettings.self, from: JSONEncoder().encode(s)) == s, "\(m.rawValue) settings are kept") }
check(Wording.sentence("the “Save” button", right: false, app: "Excel") == "In Excel, click the “Save” button" && Wording.sentence(nil, right: true, app: nil) == "Right-click the spot marked in the picture", "step wording")
check(Wording.doubled("Click “A, click B”") == "Double-click “A, click B”" && Wording.doubled("In Finder, click “x”") == "In Finder, double-click “x”" && Wording.doubled("Right-click “x”") == "Right-click “x”", "double-clicks")
check(Wording.clean("  a\n\tb\u{a0} c ", 40) == "a b c" && Wording.clean(String(repeating: "x", count: 99), 70).count == 70, "names tidied")
check(GuideExport.fileName("Q3: a/b?.") == "Q3 a b" && GuideExport.fileName("??") == "Guide", "guide file names")
do {
    let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==")!
    let g = [GuideStep(text: "Click the “A & <B>” button", png: png, width: 1600, height: 900), GuideStep(text: Wording.sentence(nil, right: false, app: nil), png: png, width: 300, height: 1200)]
    check(!g[0].nameless && g[1].nameless, "steps without a name are flagged")
    let w = try Files.write(GuideExport.docx("R&D \"guide\"", g), in: dir, name: "Guide", ext: "docx"), h = try Files.write(GuideExport.html("R&D", g), in: dir, name: "Guide", ext: "html"), p = String(decoding: try Data(contentsOf: h), as: UTF8.self)
    check(p.contains("A &amp; &lt;B&gt;") && p.contains("2 steps") && !p.contains("<B>"), "web page"); check(try Data(contentsOf: w).prefix(2) == Data("PK".utf8), "Word file"); print("       ", w.path)
}
if CommandLine.arguments.count > 1 {
    let src = URL(fileURLWithPath: CommandLine.arguments[1]), all = try Data(contentsOf: src)
    for (n, part) in [("whole", 1.0), ("cut off at 60%", 0.6)] {
        let f = dir.appendingPathComponent("\(part).mp4"); try all.prefix(Int(Double(all.count) * part)).write(to: f)
        check(Movie.finish(f) == .fixed, "\(n) recording repaired"); check(Movie.finish(f) == .alreadyPlain, "\(n): second time changes nothing")
        guard let m = Movie(f) else { check(false, "opens for trimming"); continue }
        let o = Files.free(beside: f, suffix: " trimmed"), a = m.snap(4.8), b = m.length - 1
        check(m.trim(to: o, from: a, to: b), "\(n): trimmed"); let t = Movie(o); check(t != nil && abs(t!.length - (b - a)) < 0.1, "\(n): \(String(format: "%.2f", t?.length ?? -1)) s kept of \(String(format: "%.2f", m.length)) s"); check(!m.trim(to: o, from: a, to: b), "\(n): won't replace a file"); print("       ", o.path)
    }
}
print(bad == 0 ? "All good." : "\(bad) failed."); exit(bad == 0 ? 0 : 1)
