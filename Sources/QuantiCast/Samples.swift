import AppKit
import QuantiCore
import QuantiMarkup
import SwiftUI

/// `QuantiCast --samples <folder>` saves pictures of every window with made-up content, then quits. Used by the build to check the look.
@MainActor
enum Samples {
    static func make(_ folder: URL) {
        Task {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); var ok = true
            func keep(_ v: NSView?, _ name: String) {
                guard let v, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { ok = false; print("FAILED \(name): no window"); return }
                v.cacheDisplay(in: v.bounds, to: r); var seen = Set<Int>(); for x in stride(from: 2, to: r.pixelsWide, by: 9) { for y in stride(from: 2, to: r.pixelsHigh, by: 9) { if let c = r.colorAt(x: x, y: y) { seen.insert(Int(c.alphaComponent * 7) << 9 | Int(c.redComponent * 7) << 6 | Int(c.greenComponent * 7) << 3 | Int(c.blueComponent * 7)) } } }
                if seen.count < 5 { ok = false }; print(seen.count < 5 ? "FAILED" : "ok    ", "\(name): \(Int(v.bounds.width)) × \(Int(v.bounds.height)) points, \(seen.count) shades"); try? r.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
            }
            func settle() async { try? await Task.sleep(nanoseconds: 900_000_000) }
            let m = AppModel.shared; await settle()
            for t in AppModel.Tab.allCases { m.tab = t; await settle(); keep(m.mainWindow?.contentView, "main \(t.rawValue.lowercased())") }; m.tab = .record
            let page = NSHostingView(rootView: VStack(alignment: .leading, spacing: 18) { Text("Budget 2027").font(.system(size: 34, weight: .bold)); ForEach(0..<7) { i in HStack { Text("Item \(i + 1)"); Spacer(); Text("\(i * 1250 + 400)") }.font(.system(size: 18)); Divider() }; HStack { Spacer(); Text("Save").padding(.horizontal, 26).padding(.vertical, 9).background(Capsule().fill(.blue)).foregroundStyle(.white) } }.padding(40).frame(width: 1000, height: 620).background(.white).environment(\.colorScheme, .light))
            page.frame = NSRect(x: 0, y: 0, width: 1000, height: 620); page.layoutSubtreeIfNeeded(); guard let r = page.bitmapImageRepForCachingDisplay(in: page.bounds) else { print("FAILED sample"); exit(1) }; page.cacheDisplay(in: page.bounds, to: r); let i = r.cgImage!, k = CGFloat(i.width) / 1000
            let marked = Markup.flatten(i, [Mark(.arrow, CGPoint(x: 620 * k, y: 430 * k), CGPoint(x: 860 * k, y: 540 * k), unit: k * 1.4), Mark(.box, CGPoint(x: 30 * k, y: 120 * k), CGPoint(x: 970 * k, y: 170 * k), color: 4, unit: k), Mark(.number, CGPoint(x: 30 * k, y: 120 * k), .zero, color: 4, unit: k * 1.3, n: 1), Mark(.write, CGPoint(x: 420 * k, y: 395 * k), .zero, unit: k * 1.3, text: "Press this last"), Mark(.blur, CGPoint(x: 860 * k, y: 230 * k), CGPoint(x: 975 * k, y: 330 * k), unit: k)])
            let w = SnapEditor.open(marked, folder: folder); await settle(); keep(w.contentView, "snap editor")
            let shot = Markup.click(i, at: CGPoint(x: 915 * k, y: 560 * k), unit: k), png = Markup.png(shot)!
            let g = [GuideStep(text: "In Numbers, click the “Save” button", png: png, width: shot.width, height: shot.height), GuideStep(text: Wording.sentence(nil, right: false, app: nil), png: png, width: shot.width, height: shot.height)]
            let gw = GuideDoc.open(g, folder: folder); await settle(); keep(gw.contentView, "guide editor")
            let bar = NSHostingView(rootView: GuideBarView(r: m.guide, done: {})); bar.frame = NSRect(x: 0, y: 0, width: 440, height: 56); bar.layoutSubtreeIfNeeded(); keep(bar, "guide bar")
            if let d = GuidePDF.make("Saving a budget", g) { _ = try? Files.write(d, in: folder, name: "guide", ext: "pdf") } else { ok = false }
            print(ok ? "All windows drawn." : "Some windows didn't draw."); exit(ok ? 0 : 1)
        }
    }
}
