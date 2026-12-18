#if DEBUG
import QuantiCore
import QuantiMarkup
import QuantiPhone
import SwiftUI

/// Made-up content for tests and pictures of the app: launch with --samples.
@MainActor
enum Samples {
    static func page() -> CGImage {
        let v = VStack(alignment: .leading, spacing: 22) { Text("Bid Desk").font(.largeTitle.bold()); ForEach(0..<6) { i in HStack { Text("Item \(i + 1)"); Spacer(); Text("\(i * 1250 + 400)") }; Divider() }; Spacer(); HStack { Spacer(); Text("Save").foregroundStyle(.white).padding(.horizontal, 40).padding(.vertical, 14).background(Capsule().fill(.blue)); Spacer() } }.padding(26).frame(width: 393, height: 852).background(.white).environment(\.colorScheme, .light)
        let r = ImageRenderer(content: v); r.scale = 3; return r.cgImage!
    }
    static func fill(_ s: Store) {
        for d in [s.videos, s.library] { for u in (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: u) } }
        let i = page(), d = Markup.png(i)!; s.title = "Saving a bid"; s.steps = [.init(text: "Check the items", png: d, width: i.width, height: i.height), .init(text: "", png: d, width: i.width, height: i.height)]
        let w = SampleBroadcast.write(to: s.videos, name: "Recording sample", seconds: 6, width: 590, height: 1278); NSLog("sample recording: \(w.url?.lastPathComponent ?? "none") \(w.failure.map { "\($0)" } ?? "ok")")
        try? Data("%PDF-1.4".utf8).write(to: s.fromSafari.appendingPathComponent("From Safari.pdf"))
    }
}
#endif
