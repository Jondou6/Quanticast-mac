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

    // MARK: windows for the App Store pictures

    /// `QuantiClip --store-pictures <folder>` saves the real windows, title bars included, at three times their size.
    static func storePictures(_ folder: URL) {
        setvbuf(stdout, nil, _IONBF, 0)
        Task { @MainActor in
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            func draw(_ v: NSView, _ k: CGFloat) -> NSBitmapImageRep {
                let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(v.bounds.width * k), pixelsHigh: Int(v.bounds.height * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                r.size = v.bounds.size; v.cacheDisplay(in: v.bounds, to: r); return r
            }
            // Text and lines are kept as pictures at the screen's own scale: have them drawn again, three times as fine.
            func sharpen(_ l: CALayer, _ k: CGFloat) {
                let old = l.contents; l.sublayers?.forEach { sharpen($0, k) }
                if let old, CFGetTypeID(old as CFTypeRef) == CGImage.typeID { return } // a photo or icon, not drawn text
                l.contentsScale = k; l.setNeedsDisplay(); l.displayIfNeeded(); if l.contents == nil { l.contents = old }
            }
            func keep(_ w: NSWindow?, _ name: String) async {
                guard let w, let v = w.contentView?.superview else { print("FAILED \(name)"); exit(1) }
                NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil); w.makeFirstResponder(nil); try? await Task.sleep(nanoseconds: 1_200_000_000)
                if let l = v.layer { sharpen(l, 3) }
                try? draw(v, 3).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png")); print("ok     \(name): \(Int(v.bounds.width)) × \(Int(v.bounds.height)) points, key \(w.isKeyWindow), screen scale \(w.backingScaleFactor), window \(w.windowNumber)")
            }
            @MainActor func sheet(_ total: String, _ button: String) -> CGImage {
                let r = ImageRenderer(content: StoreSheet(total: total, button: button).environment(\.colorScheme, .light)); r.scale = 2; return r.cgImage!
            }
            let m = AppModel.shared; try? await Task.sleep(nanoseconds: 1_500_000_000)
            for t in AppModel.Tab.allCases { m.tab = t; await keep(m.mainWindow, "main \(t.rawValue.lowercased())") }; m.tab = .record
            let a = sheet("$1,284,500", "Submit"), b = sheet("$1,279,300", "Export"), u: CGFloat = 2.6
            let marked = Markup.flatten(a, [Mark(.box, CGPoint(x: 56, y: 806), CGPoint(x: 1944, y: 922), color: 4, unit: 2), Mark(.number, CGPoint(x: 56, y: 806), .zero, color: 4, unit: u, n: 1), Mark(.write, CGPoint(x: 840, y: 972), .zero, unit: u, text: "Check the total first"), Mark(.arrow, CGPoint(x: 1480, y: 1006), CGPoint(x: 1655, y: 1006), unit: u), Mark(.blur, CGPoint(x: 1180, y: 60), CGPoint(x: 1950, y: 150), unit: 2)])
            let w = SnapEditor.open(marked, folder: folder); w.setContentSize(NSSize(width: 1080, height: 770)); await keep(w, "snap")
            func step(_ i: CGImage, _ x: CGFloat, _ y: CGFloat, _ text: String) -> GuideStep { let s = Markup.click(i, at: CGPoint(x: x, y: y), unit: 2); return GuideStep(text: text, png: Markup.png(s)!, width: s.width, height: s.height) }
            let g = [step(a, 1796, 1006, "Check the total, then click Submit"), step(b, 1796, 1006, "Click Export to save a copy for the file")]
            await keep(GuideDoc.open(g, folder: folder, title: "Submit the monthly budget"), "guide")
            if let d = GuidePDF.make("Submit the monthly budget", g) { _ = try? Files.write(d, in: folder, name: "guide", ext: "pdf") }
            exit(0)
        }
    }
}

/// A made-up budget, the program shown in the App Store pictures.
private struct StoreSheet: View {
    let total: String, button: String
    private let rows = [("General conditions", "Approved", "$148,200"), ("Concrete and foundations", "Approved", "$326,900"), ("Framing and drywall", "In review", "$274,400"), ("Electrical", "Approved", "$221,750"), ("Plumbing and HVAC", "In review", "$313,250")]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text("Monthly budget").font(.system(size: 30, weight: .bold)); Spacer(); Text("Prepared for: Sample Client, 555-0100").font(.system(size: 17)).foregroundStyle(.secondary) }.frame(height: 100)
            HStack { Text("Trade"); Spacer(); Text("Status").frame(width: 150, alignment: .leading); Text("Amount").frame(width: 130, alignment: .trailing) }.font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).frame(height: 36)
            ForEach(rows, id: \.0) { r in
                Divider()
                HStack { Text(r.0); Spacer(); HStack(spacing: 8) { Circle().fill(r.1 == "Approved" ? .green : .orange).frame(width: 8, height: 8); Text(r.1).foregroundStyle(.secondary) }.frame(width: 150, alignment: .leading); Text(r.2).monospacedDigit().frame(width: 130, alignment: .trailing) }.font(.system(size: 17)).frame(height: 52)
            }
            Divider()
            HStack { Text("Total").font(.system(size: 19, weight: .bold)); Spacer(); Text(total).font(.system(size: 19, weight: .bold)).monospacedDigit() }.frame(height: 60)
            HStack { Spacer(); Text(button).font(.system(size: 17, weight: .semibold)).frame(width: 124, height: 42).background(Capsule().fill(Color(red: 0.05, green: 0.44, blue: 0.9))).foregroundStyle(.white) }.padding(.top, 20); Spacer(minLength: 0)
        }.padding(.horizontal, 40).frame(width: 1000, height: 600).background(.white)
    }
}
