import AppKit
import QuantiCore
import QuantiMarkup
import SwiftUI

/// The floating bar shown while a guide is being made. It never appears in the pictures.
@MainActor
enum GuideBar {
    private static var panel: NSPanel?
    static func show(_ r: GuideRecorder, done: @escaping () -> Void) {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 56), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true; p.level = .statusBar; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.isMovableByWindowBackground = true; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.contentView = NSHostingView(rootView: GuideBarView(r: r, done: done)); let s = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame; p.setFrameOrigin(NSPoint(x: s.midX - 220, y: s.minY + 24)); p.orderFrontRegardless(); panel = p
    }
    static func hide() { panel?.orderOut(nil); panel = nil }
}
struct GuideBarView: View {
    @ObservedObject var r: GuideRecorder; let done: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(r.paused ? Color.secondary : Brand.red).frame(width: 10, height: 10)
            Text(r.paused ? "Paused" : r.count == 0 ? "Click through your task" : "\(r.count) \(r.count == 1 ? "step" : "steps")").font(.system(size: 13.5, weight: .semibold)).lineLimit(1).fixedSize(); Spacer(minLength: 4)
            Button(r.paused ? "Resume" : "Pause") { r.paused.toggle() }.buttonStyle(Pill()).frame(width: 84); Button("Undo") { r.undo() }.buttonStyle(Pill()).frame(width: 72).disabled(r.count == 0); Button("Done", action: done).buttonStyle(Pill(primary: true, bar: true)).frame(width: 78)
        }.font(.system(size: 12.5)).padding(.horizontal, 16).frame(width: 440, height: 56).background(RoundedRectangle(cornerRadius: 18).fill(.regularMaterial)).tint(Brand.red)
    }
}

@MainActor
final class GuideDoc: ObservableObject {
    enum Kind: String, CaseIterable { case pdf = "PDF", word = "Word", web = "Web page" }
    @Published var title = "Untitled guide" { didSet { if title != oldValue { changed = true } } }
    @Published var steps: [GuideStep] { didSet { if steps != oldValue { changed = true; note = "" } } }
    @Published var removed: (at: Int, step: GuideStep)?
    @Published var note = ""
    @Published private(set) var last: URL?
    var changed = true; let folder: URL
    init(_ s: [GuideStep], folder: URL) { steps = s; self.folder = folder }

    func move(_ s: GuideStep, _ by: Int) { guard let i = steps.firstIndex(where: { $0.id == s.id }), steps.indices.contains(i + by) else { return }; steps.swapAt(i, i + by) }
    func remove(_ s: GuideStep) { guard let i = steps.firstIndex(where: { $0.id == s.id }) else { return }; steps.remove(at: i); removed = (i, s) }
    func restore() { if let r = removed { steps.insert(r.step, at: min(r.at, steps.count)); removed = nil } }
    func edit(_ s: GuideStep) {
        guard let i = Markup.image(s.png) else { return }
        SnapEditor.open(i, folder: folder) { [weak self] out in guard let self, let k = self.steps.firstIndex(where: { $0.id == s.id }), let d = Markup.png(out) else { return }; self.steps[k].png = d; self.steps[k].width = out.width; self.steps[k].height = out.height }
    }
    @discardableResult func save(_ k: Kind) -> Bool {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines), name = t.isEmpty ? "Untitled guide" : t; let d: Data?, ext: String
        switch k { case .pdf: (d, ext) = (GuidePDF.make(name, steps), "pdf"); case .word: (d, ext) = (GuideExport.docx(name, steps), "docx"); case .web: (d, ext) = (GuideExport.html(name, steps), "html") }
        guard let d, let u = try? Files.write(d, in: folder, name: GuideExport.fileName(name), ext: ext) else { note = "This folder can't be written to. Choose another with Save to."; return false }
        last = u; changed = false; note = "Saved \(u.lastPathComponent)"; return true
    }
    @discardableResult static func open(_ s: [GuideStep], folder: URL, title: String? = nil) -> NSWindow {
        let g = GuideDoc(s, folder: folder); if let title { g.title = title }
        return Document.show("Guide", NSHostingController(rootView: GuideView(g: g)), size: CGSize(width: 860, height: 780), least: CGSize(width: 620, height: 440), ask: ("Save this guide as a PDF?", "Once this window closes, the guide can only be changed in a saved Word file.", "Save"), unsaved: { g.changed && !g.steps.isEmpty }, save: { g.save(.pdf) })
    }
}

struct GuideView: View {
    @ObservedObject var g: GuideDoc
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    TextField("Title", text: $g.title).textFieldStyle(.plain).font(.system(size: 30, weight: .bold)); Text(summary).foregroundStyle(.secondary).font(.system(size: 13))
                    ForEach($g.steps) { $s in card($s) }
                }.frame(maxWidth: 760).padding(24).frame(maxWidth: .infinity)
            }
            Divider()
            HStack(spacing: 8) {
                if g.removed != nil { Button("Undo delete") { g.restore() }.buttonStyle(Pill()).frame(width: 120) }
                Text(g.note).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle); Spacer(minLength: 8)
                if let u = g.last { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(Pill()).frame(width: 136) }
                Text("Save as").font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize()
                ForEach(GuideDoc.Kind.allCases, id: \.self) { k in Button(k.rawValue) { g.save(k) }.buttonStyle(Pill(primary: k == .pdf, bar: true)).frame(width: k == .web ? 104 : 72).disabled(g.steps.isEmpty) }
            }.font(.system(size: 12.5)).padding(.horizontal, 18).padding(.vertical, 8)
        }.tint(Brand.red).frame(minWidth: 620, minHeight: 440)
    }
    private var summary: String {
        let n = g.steps.filter(\.nameless).count; if g.steps.isEmpty { return "No steps yet" }
        return n > 0 ? "\(n) \(n == 1 ? "step needs" : "steps need") a name: the program didn't say what was clicked. Click the words to fill it in." : "\(g.steps.count) \(g.steps.count == 1 ? "step" : "steps"). Click any words to change them."
    }
    private func card(_ s: Binding<GuideStep>) -> some View {
        let v = s.wrappedValue, i = g.steps.firstIndex { $0.id == v.id } ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(i + 1)").font(.system(size: 13, weight: .bold)).foregroundStyle(.white).frame(width: 26, height: 26).background(Circle().fill(Brand.red)); TextField("What to do", text: s.text, axis: .vertical).textFieldStyle(.plain).font(.system(size: 15, weight: .semibold))
                if v.nameless { Text("Needs a name").font(.system(size: 11, weight: .semibold)).foregroundStyle(.orange).fixedSize() }
                Group {
                    tool("chevron.up", "Move up") { g.move(v, -1) }.disabled(i == 0); tool("chevron.down", "Move down") { g.move(v, 1) }.disabled(i == g.steps.count - 1); tool("pencil.tip.crop.circle", "Edit picture") { g.edit(v) }; tool("trash", "Delete step") { g.remove(v) }
                }
            }
            StepPicture(png: v.png, shape: CGFloat(v.width) / CGFloat(max(1, v.height)))
        }.padding(18).background(RoundedRectangle(cornerRadius: 16).fill(Brand.card))
    }
    private func tool(_ s: String, _ n: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Image(systemName: s).frame(width: 22, height: 22).contentShape(Rectangle()) }.buttonStyle(.borderless).help(n).accessibilityLabel(n) }
}
private struct StepPicture: View { // decoded once, not at every keystroke
    let png: Data, shape: CGFloat; @State private var image: NSImage?
    var body: some View {
        ZStack { Color.clear; if let i = image { Image(nsImage: i).resizable().interpolation(.high) } }.aspectRatio(shape, contentMode: .fit).frame(maxHeight: 420).clipShape(RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.25)))
            .frame(maxWidth: .infinity).task(id: png) { image = NSImage(data: png) }
    }
}
