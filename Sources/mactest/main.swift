// Checks of markup, editing and PDF export, on a Mac:  swift run mactest
import AppKit
import AVFoundation
import PDFKit
import QuantiCore
import QuantiPhone
@testable import QuantiMarkup

var bad = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAILED", what); if !ok { bad += 1 } }
var lastImage: CGImage?, lastBytes: [UInt8] = []
func px(_ i: CGImage, _ x: Int, _ y: Int) -> (Int, Int, Int) { // read through a layout we choose
    if i !== lastImage {
        lastBytes = [UInt8](repeating: 0, count: i.width * i.height * 4); lastImage = i
        lastBytes.withUnsafeMutableBytes { let c = CGContext(data: $0.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
    }
    let k = (y * i.width + x) * 4; return (Int(lastBytes[k]), Int(lastBytes[k + 1]), Int(lastBytes[k + 2]))
}
func near(_ a: (Int, Int, Int), _ b: (Int, Int, Int), _ by: Int = 6) -> Bool { abs(a.0 - b.0) <= by && abs(a.1 - b.1) <= by && abs(a.2 - b.2) <= by }
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func all(_ a: CGImage, _ r: CGRect) -> [(Int, Int, Int)] { var v: [(Int, Int, Int)] = []; for y in stride(from: Int(r.minY), to: Int(r.maxY), by: 2) { for x in stride(from: Int(r.minX), to: Int(r.maxX), by: 2) { v.append(px(a, x, y)) } }; return v }
func differs(_ a: CGImage, _ b: CGImage, _ r: CGRect) -> Int { zip(all(a, r), all(b, r)).filter { !near($0, $1, 12) }.count }

// Top half green, bottom half blue, and a patch of one-pixel black and white stripes standing in for private text.
let base = Markup.make(1100, 700) { c in
    c.setFillColor(CGColor(srgbRed: 0, green: 0.6, blue: 0.2, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 1100, height: 350)); c.setFillColor(CGColor(srgbRed: 0, green: 0.2, blue: 0.8, alpha: 1)); c.fill(CGRect(x: 0, y: 350, width: 1100, height: 350))
    for x in 0..<150 { c.setFillColor(CGColor(gray: x % 2 == 0 ? 0 : 1, alpha: 1)); c.fill(CGRect(x: 600 + x, y: 500, width: 1, height: 90)) }
}!
let green = (0, 153, 51), blue = (0, 51, 204), red = (255, 59, 48)
check(near(px(base, 5, 5), green) && near(px(base, 5, 690), blue), "pictures are the right way up: \(px(base, 5, 5)) over \(px(base, 5, 690))")
let f = Markup.flatten(base, [Mark(.box, P(100, 100), P(300, 200)), Mark(.arrow, P(400, 100), P(600, 100)), Mark(.mark, P(700, 100), P(800, 150), color: 2), Mark(.number, P(900, 100), P(900, 100), n: 3), Mark(.blur, P(590, 490), P(760, 600)), Mark(.write, P(100, 400), P(100, 400), text: "Hello\nthere")])
check(near(px(f, 5, 5), green) && near(px(f, 5, 690), blue), "still the right way up after markup")
check(near(px(f, 100, 150), red) && near(px(f, 200, 150), green), "box"); check(near(px(f, 590, 100), red) && near(px(f, 450, 100), red), "arrow points at its end"); check(!near(px(f, 750, 125), green) && !near(px(f, 750, 125), (255, 204, 0)), "highlight lets the picture through"); check(near(px(f, 888, 100), red), "number")
check(differs(base, f, CGRect(x: 100, y: 400, width: 70, height: 60)) > 60, "text, on two lines: \(differs(base, f, CGRect(x: 100, y: 400, width: 70, height: 27))) and \(differs(base, f, CGRect(x: 100, y: 430, width: 70, height: 27)))")
let stripes = (605..<745).map { px(f, $0, 545).0 }, steps1 = zip(stripes, stripes.dropFirst()).filter { $0 != $1 }.count; check(steps1 <= 5, "blur leaves nothing of the stripes (\(steps1) changes over 140 stripes)"); check(near(px(f, 580, 545), blue), "blur stays inside its box")
let fr = Markup.framed(f), m = Int(Markup.margin(1100)); check(fr.width == 1100 + 2 * m && near(px(fr, 1, 1), (255, 255, 255)) && near(px(fr, m + 30, m + 30), green) && px(fr, m - 3, 300).0 < 250, "shadow border")
let data = Markup.png(f)!; check(Markup.image(data).map { $0.width == 1100 && near(px($0, 100, 150), red) } == true, "PNG")
let ck = Markup.click(base, at: P(200, 100), unit: 2); check(!near(px(ck, 248, 100), green) && near(px(ck, 320, 100), green), "click ring")
for t in Tool.allCases where NSImage(systemSymbolName: t.symbol, accessibilityDescription: nil) == nil { check(false, "icon \(t.symbol)") }

MainActor.assumeIsolated {
    let e = Editing(base, changed: false)
    @MainActor func go(_ t: Tool, _ a: CGPoint, _ b: CGPoint) { e.tool = t; e.press(a); e.drag(b); e.release() }
    go(.box, P(100, 100), P(300, 200)); check(e.marks.count == 1 && e.changed && e.canUndo, "drawing a box"); go(.box, P(10, 10), P(11, 11)); check(e.marks.count == 1, "a stray click adds nothing")
    go(.select, P(100, 150), P(150, 180)); check(e.marks[0].a == P(150, 130), "moving"); e.undo(); check(e.marks[0].a == P(100, 100), "undo a move"); e.redo(); check(e.marks[0].a == P(150, 130), "redo")
    e.tool = .write; e.press(P(400, 400)); e.type("Hi"); e.type("!"); e.backspace(); e.tool = .number; check(e.marks.last?.text == "Hi" && !e.typing, "typing")
    e.tool = .write; e.press(P(500, 400)); e.type("  "); e.finishTyping(); check(e.marks.count == 2, "empty text isn't kept")
    e.tool = .number; e.press(P(50, 50)); e.press(P(60, 60)); check(e.marks.suffix(2).map(\.n) == [1, 2], "numbers count up")
    go(.crop, P(50, 40), P(650, 440)); check(e.base.width == 600 && e.base.height == 400 && e.marks[0].a == P(100, 90) && e.tool == .arrow, "crop moves the markup along"); check(near(px(e.output(), 300, 5), green) && near(px(e.output(), 300, 395), blue), "crop keeps the right part")
    e.undo(); check(e.base.width == 1100 && e.marks[0].a == P(150, 130), "undo a crop")
    go(.arrow, P(1000, 600), P(5000, 9000)); check(e.marks.last!.b == P(1100, 700), "markup stays on the picture")
    e.tool = .select; e.press(P(150, 150)); e.release(); e.delete(); check(!e.marks.contains { $0.tool == .box }, "delete"); e.choose(color: 4); check(e.color == 4, "color")
    while e.canUndo { e.undo() }; check(e.marks.isEmpty, "undo everything")
}

let tall = Markup.png(Markup.make(700, 1600) { $0.setFillColor(.white); $0.fill(CGRect(x: 0, y: 0, width: 700, height: 1600)) }!)!
var steps = (1...5).map { GuideStep(text: "In Excel, click the “Save \($0)” button", png: data, width: 1100, height: 700) }
steps.append(GuideStep(text: String(repeating: "A long description that wraps. ", count: 12), png: tall, width: 700, height: 1600))
let pdf = GuidePDF.make("Saving a budget", steps), doc = pdf.flatMap { PDFDocument(data: $0) }, words = doc?.string ?? ""
check(doc?.pageCount == 3, "PDF: \(doc?.pageCount ?? 0) pages for 6 steps"); check(words.contains("Saving a budget") && words.contains("“Save 5” button") && words.contains("6 steps"), "PDF text can be searched"); check((pdf?.count ?? .max) < 1_500_000, "PDF size \((pdf?.count ?? 0) / 1024) KB")
if let p = doc?.page(at: 0) { // the first picture's top left is green and it isn't upside down
    let im = p.thumbnail(of: CGSize(width: 612, height: 792), for: .mediaBox), r = NSBitmapImageRep(data: im.tiffRepresentation!)!, k = CGFloat(r.pixelsWide) / 612
    var seen: [String] = []; for y in stride(from: 100, to: 420, by: 4) { let c = r.colorAt(x: Int(70 * k), y: Int(CGFloat(y) * k))!.usingColorSpace(.sRGB)!; let s = c.greenComponent > c.blueComponent + 0.15 ? "green" : c.blueComponent > c.greenComponent + 0.25 ? "blue" : ""; if !s.isEmpty && seen.last != s { seen.append(s) } }
    check(Array(seen.prefix(2)) == ["green", "blue"], "PDF pictures are the right way up: \(seen)")
}
// The iPhone's recording writer, fed a made-up broadcast
do {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("phone-\(UUID().uuidString)"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    func look(_ u: URL) -> (Double, CGSize, CGAffineTransform, Int, [Float]) {
        let a = AVURLAsset(url: u), s = DispatchSemaphore(value: 0); var r = (0.0, CGSize.zero, CGAffineTransform.identity, 0, [Float]())
        Task { do {
            let v = try await a.loadTracks(withMediaType: .video).first, au = try await a.loadTracks(withMediaType: .audio); r.0 = try await a.load(.duration).seconds; r.3 = au.count; if let v { (r.1, r.2) = try await v.load(.naturalSize, .preferredTransform) }
            if let t = au.first { let rd = try AVAssetReader(asset: a), o = AVAssetReaderTrackOutput(track: t, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false]); rd.add(o); rd.startReading()
                while let b = o.copyNextSampleBuffer() { try b.withAudioBufferList { l, _ in if let p = l.first?.mData?.assumingMemoryBound(to: Float.self) { for i in 0..<b.numSamples { r.4.append(p[i * 2]) } } } } }
        } catch { print("   ", error) }; s.signal() }
        s.wait(); return r
    }
    func level(_ x: [Float], _ hz: Double) -> Double { let n = min(48000, x.count - 72000); guard n > 1000 else { return 0 }; var re = 0.0, im = 0.0; for i in 0..<n { let v = Double(x[72000 + i]), p = 2 * .pi * hz * Double(i) / 48000; re += v * cos(p); im += v * sin(p) }; return 2 * hypot(re, im) / Double(n) }
    let w = SampleBroadcast.write(to: dir, name: "Phone", seconds: 5); check(w.failure == nil && w.url != nil, "phone recording is written \(w.failure.map { "\($0)" } ?? "")")
    if let u = w.url { let f = Movie.finish(u), r = look(u); check(f == .fixed, "and repaired into an ordinary video"); check(abs(r.0 - 5) < 0.15 && r.1 == CGSize(width: 886, height: 1918) && r.3 == 1, String(format: "length %.2f, size %.0f × %.0f", r.0, r.1.width, r.1.height)); let a = level(r.4, 440), m = level(r.4, 1000); check(abs(a - 0.183) < 0.03 && abs(m - 0.183) < 0.03, String(format: "app sound %.3f and microphone %.3f both in the mix", a, m)); check((Movie(u)?.keys.count ?? 0) >= 2, "can be trimmed") }
    let side = SampleBroadcast.write(to: dir, name: "Side", seconds: 2, turned: .left); if let u = side.url { _ = Movie.finish(u); check(look(u).2.b != 0, "held sideways, the video is turned") }
    let cut = SampleBroadcast.write(to: dir, name: "Cut", seconds: 7, stopEarly: true); if let u = cut.url { let f = Movie.finish(u), r = look(u); check(f == .fixed && r.0 > 2.5, String(format: "cut off after 7 s, %.1f s are kept", r.0)) }
}
// The Mac recorder's file, when the Mac is too busy to keep every picture: the picture must stay with the sound.
// Same writer settings as Recorder.openFile, and pictures are timed the same way, by the clock.
final class Pieces: NSObject, AVAssetWriterDelegate { let f: FileHandle; init(_ f: FileHandle) { self.f = f }; func assetWriter(_ w: AVAssetWriter, didOutputSegmentData d: Data, segmentType: AVAssetSegmentType) { try? f.write(contentsOf: d) } }
// A clap: the picture turns white and the sound bursts at the same moment, about one second in. As a player shows it, they must meet.
func claps(_ m: AVURLAsset) async throws -> (Double, Double) {
    var clap = (-1.0, -9.0); let ig = AVAssetImageGenerator(asset: m); ig.requestedTimeToleranceBefore = .zero; ig.requestedTimeToleranceAfter = .zero
    for ms in stride(from: 850, to: 1250, by: 4) { let c = try await ig.image(at: CMTime(value: Int64(ms), timescale: 1000)).image; if px(c, 320, 180).0 > 180 { clap.0 = Double(ms) / 1000; break } }
    let r = try AVAssetReader(asset: m), o = AVAssetReaderAudioMixOutput(audioTracks: try await m.loadTracks(withMediaType: .audio), audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Mixer.rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false]); r.add(o); r.startReading()
    reading: while let b = o.copyNextSampleBuffer() { let t = b.presentationTimeStamp.seconds; var at = -1; try b.withAudioBufferList { l, _ in if let p = l.first?.mData?.assumingMemoryBound(to: Float.self) { for i in 0..<b.numSamples where abs(p[i * 2]) > 0.3 { at = i; break } } }; if at >= 0 { clap.1 = t + Double(at) / Double(Mixer.rate); break reading } }
    r.cancelReading(); return clap
}
func busy(_ name: String, fps: Int, seconds: Int, cutOff: Bool = false, trimmed: Bool = false, keep: (Int) -> Bool) throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("busy-\(UUID().uuidString)"), (u, file) = try Files.create(in: dir, name: name, ext: "mp4"), pieces = Pieces(file)
    let a = AVAssetWriter(contentType: .mpeg4Movie); a.outputFileTypeProfile = .mpeg4AppleHLS; a.preferredOutputSegmentInterval = CMTime(value: 2, timescale: 1); a.initialSegmentStartTime = .zero; a.delegate = pieces
    let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360, AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000, AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalDurationKey: 2, AVVideoAllowFrameReorderingKey: false, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel] as [String: Any]])
    let s = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Mixer.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 96_000])
    v.expectsMediaDataInRealTime = true; s.expectsMediaDataInRealTime = true; a.add(v); a.add(s)
    let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: nil)
    var d = AudioStreamBasicDescription(mSampleRate: Double(Mixer.rate), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0), f: CMAudioFormatDescription?
    CMAudioFormatDescriptionCreate(allocator: nil, asbd: &d, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &f)
    guard a.startWriting() else { check(false, "\(name): the writer started"); return }; a.startSession(atSourceTime: .zero)
    var pic: CVPixelBuffer?, white: CVPixelBuffer?; CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &white)
    CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pic)
    for (b, y) in [(pic!, Int32(30)), (white!, Int32(235))] { CVPixelBufferLockBaseAddress(b, []); for (p, v) in [(0, y), (1, Int32(128))] { memset(CVPixelBufferGetBaseAddressOfPlane(b, p), v, CVPixelBufferGetBytesPerRowOfPlane(b, p) * CVPixelBufferGetHeightOfPlane(b, p)) }; CVPixelBufferUnlockBaseAddress(b, []) }
    func ready(_ i: AVAssetWriterInput) { while !i.isReadyForMoreMediaData && a.status == .writing { usleep(1000) } }
    var want: [Double] = [], at = 0
    for i in 0..<(seconds * fps) {
        if keep(i) || i == fps || i == 5 * fps { ready(v); if ad.append(i / fps == 1 || i / fps == 5 ? white! : pic!, withPresentationTime: CMTime(value: Int64(i), timescale: CMTimeScale(fps))) { want.append(Double(i) / Double(fps)) } }
        while at + 1024 <= (i + 1) * Mixer.rate / fps { ready(s); if let b = PhoneWriter.buffer((0..<2048).map { let n = at + $0 / 2; return n / Mixer.rate == 1 || n / Mixer.rate == 5 ? (n / 24 % 2 == 0 ? 0.6 : -0.6) : 0.01 }, at: Int64(at), f!) { s.append(b) }; at += 1024 }
    }
    if cutOff { usleep(1_500_000) } else { v.markAsFinished(); s.markAsFinished(); let g = DispatchSemaphore(value: 0); a.finishWriting { g.signal() }; g.wait() }
    let fixed = Movie.finish(u); let g = DispatchSemaphore(value: 0); var got: [Double] = [], ends = [0.0, 0.0], shift = [0.0, 0.0], clap = [-1.0, -9.0]
    Task { do {
        let m = AVURLAsset(url: u); for (k, t) in [AVMediaType.video, .audio].enumerated() { if let x = try await m.loadTracks(withMediaType: t).first {
            ends[k] = try await x.load(.timeRange).end.seconds
            // Where the track sits in the finished film: it can start late, or skip its encoder's lead-in
            let g = try await x.load(.segments).first { !$0.isEmpty }?.timeMapping; shift[k] = (g?.target.start.seconds ?? 0) - (g?.source.start.seconds ?? 0)
            if k == 0 { let r = try AVAssetReader(asset: m), o = AVAssetReaderTrackOutput(track: x, outputSettings: nil); r.add(o); r.startReading(); while let b = o.copyNextSampleBuffer() { if b.numSamples > 0 { got.append(b.presentationTimeStamp.seconds) } } }
        } }
        (clap[0], clap[1]) = try await claps(m)
        if trimmed { // cut to 4...8 s, where the second clap is again one second in
            let cut = dir.appendingPathComponent("cut.mp4"); check(Movie(u)?.trim(to: cut, from: 4, to: 8) == true, "\(name): trimmed"); let c = try await claps(AVURLAsset(url: cut))
            check(abs(c.0 - c.1) < 0.025, String(format: "   trimmed, the picture claps at %.3f s and the sound at %.3f s", c.0, c.1))
        }
    } catch { print("   ", error) }; g.signal() }; g.wait()
    let worst = zip(got, want).map { abs(($0 - got[0]) - ($1 - want[0])) }.max() ?? 99
    check(fixed == .fixed && (cutOff ? got.count > want.count / 2 : got.count == want.count) && worst < 0.01 && abs(ends[0] - ends[1]) < (cutOff ? 2.5 : 0.6), String(format: "%@: %d of %d pictures kept, the worst is %.1f ms from its time; picture ends at %.2f s, sound at %.2f s", name, want.count, seconds * fps, worst * 1000, ends[0], ends[1]))
    check(abs(clap[0] - clap[1]) < 0.025, String(format: "   in the player the picture claps at %.3f s and the sound at %.3f s (tracks moved by %.4f and %.4f s)", clap[0], clap[1], shift[0], shift[1]))
    withExtendedLifetime(pieces) {}
}
try busy("Every picture kept", fps: 30, seconds: 20, trimmed: true) { _ in true }
try busy("A third skipped, 5 minutes", fps: 30, seconds: 300) { ($0 * 7919) % 97 >= 32 }
try busy("The last pictures of each piece skipped", fps: 30, seconds: 120) { $0 % 60 < 45 }
try busy("The first pictures of each piece skipped", fps: 15, seconds: 120) { $0 == 0 || $0 % 30 > 9 }
try busy("Stuck for seven seconds", fps: 30, seconds: 40) { $0 < 400 || $0 > 610 }
try busy("A third skipped, then cut off", fps: 30, seconds: 60, cutOff: true) { ($0 * 7919) % 97 >= 32 }
try busy("Half a second without a first picture", fps: 30, seconds: 20) { $0 >= 15 }
print(bad == 0 ? "All good on the Mac." : "\(bad) failed."); exit(bad == 0 ? 0 : 1)
