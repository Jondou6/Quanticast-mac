import PhotosUI
import QuantiCore
import QuantiMarkup
import SwiftUI

struct SnapView: View {
    @EnvironmentObject private var store: Store
    @State private var pick: PhotosPickerItem?
    @State private var editing: Editable?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: "camera.viewfinder").font(.system(size: 54, weight: .light)).foregroundStyle(Brand.red).padding(.top, 30)
                    Text("Mark up a screenshot").font(.title.weight(.semibold))
                    Text("Take it the usual way: press the side button and volume up together, or the top button and a volume button on an iPad. Then choose it here to add arrows, boxes, text and numbers, or blur anything private.").multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 480)
                    PhotosPicker(selection: $pick, matching: .screenshots, preferredItemEncoding: .current) { Text("Choose a screenshot") }.buttonStyle(Pill(primary: true)).accessibilityIdentifier("choose")
                    Button("Paste a picture") { if let i = UIPasteboard.general.image?.upright { editing = .init(image: i) } else { store.problem = "There's no picture to paste. Copy one first." } }.buttonStyle(Pill())
                    #if DEBUG
                    if CommandLine.arguments.contains("--samples") { Button("Sample") { editing = .init(image: Samples.page()) } }
                    #endif
                }.padding().frame(maxWidth: .infinity)
            }.navigationTitle("Snap")
        }
        .onChange(of: pick) { _, p in guard let p else { return }; pick = nil; Task { if let d = try? await p.loadTransferable(type: Data.self), let i = UIImage(data: d)?.upright { editing = .init(image: i) } else { store.problem = "That picture couldn't be opened." } } }
        .fullScreenCover(item: $editing) { e in EditorView(image: e.image, done: nil).environmentObject(store) }
    }
}
struct Editable: Identifiable { let id = UUID(); let image: CGImage }

extension UIImage {
    /// The pixels the right way up, whatever the camera noted.
    var upright: CGImage? { if imageOrientation == .up, let c = cgImage { return c }; let f = UIGraphicsImageRendererFormat(); f.scale = scale; return UIGraphicsImageRenderer(size: size, format: f).image { _ in draw(at: .zero) }.cgImage }
}
/// Pixels per point of the screen a picture came from, near enough: phone screenshots are about 400 points wide, tablets 800.
func density(_ i: CGImage) -> CGFloat { let w = CGFloat(min(i.width, i.height)); return max(1, min(4, w / (CGFloat(max(i.width, i.height)) / w > 1.6 ? 400 : 800))) }

/// The markup screen, for a screenshot or, with `done`, a guide's picture.
struct EditorView: View {
    @StateObject private var e: Editing
    let done: ((CGImage) -> Void)?
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var asking = false
    @State private var leaving = false
    init(image: CGImage, done: ((CGImage) -> Void)?) { _e = StateObject(wrappedValue: Editing(image, changed: false, unit: density(image))); self.done = done }
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Canvas(e: e).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(uiColor: .secondarySystemBackground)).clipped()
                VStack(spacing: 8) {
                    Text(hint).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    HStack(spacing: 14) { ForEach(Array(Markup.colors.enumerated()), id: \.offset) { i, c in Button { e.choose(color: i) } label: { Circle().fill(Color(uiColor: c)).frame(width: 26, height: 26).padding(4).overlay(Circle().stroke(e.color == i ? Brand.red : .clear, lineWidth: 2.5)) }.accessibilityLabel(["Red", "Orange", "Yellow", "Green", "Blue", "Black"][i]) } }
                    Group {
                        HStack(spacing: 2) { ForEach(Tool.allCases, id: \.self) { t in Button { e.tool = t } label: { VStack(spacing: 4) { Image(systemName: t.symbol).font(.system(size: 20)).frame(height: 24); Text(t.name).font(.caption2).lineLimit(1).minimumScaleFactor(0.7) }.frame(maxWidth: .infinity, minHeight: 54).foregroundStyle(e.tool == t ? Brand.red : .primary).background(RoundedRectangle(cornerRadius: 10).fill(e.tool == t ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear))) }.accessibilityLabel(t.name).accessibilityAddTraits(e.tool == t ? .isSelected : []) } }.padding(.horizontal, 6)
                    }.frame(maxWidth: 600)
                }.padding(.vertical, 8)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { if e.changed { leaving = true } else { dismiss() } } }
                ToolbarItemGroup(placement: .principal) { HStack(spacing: 18) { Button { e.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!e.canUndo).accessibilityLabel("Undo"); Button { e.redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!e.canRedo).accessibilityLabel("Redo"); if e.tool == .select { Button(role: .destructive) { e.delete() } label: { Image(systemName: "trash") }.disabled(e.current == nil).accessibilityLabel("Delete") } } }
                ToolbarItem(placement: .confirmationAction) { Button(done == nil ? "Share" : "Done") { let i = e.output(); if let done { done(i); dismiss() } else if let d = Markup.png(i) { e.changed = false; dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.share(d, Files.stamp("Screenshot") + ".png") } } } }
            }
            .onChange(of: e.typing) { _, t in if t { words = ""; asking = true } }
            .alert("Add text", isPresented: $asking) { TextField("Your text", text: $words); Button("Add") { e.type(words); e.finishTyping() }; Button("Cancel", role: .cancel) { e.finishTyping() } }
            .confirmationDialog("Throw away your changes?", isPresented: $leaving, titleVisibility: .visible) { Button("Throw Away", role: .destructive) { dismiss() } }
        }.interactiveDismissDisabled()
    }
    private var hint: String { if !e.note.isEmpty { return e.note }; switch e.tool { case .crop: return "Drag over the part to keep"; case .select: return "Tap something you added to move it"; case .blur: return "Drag over anything private"; case .write: return "Tap where the text goes"; case .number: return "Tap to add the next number"; default: return "Drag on the picture" } }
}

private struct Canvas: UIViewRepresentable {
    @ObservedObject var e: Editing
    func makeUIView(context: Context) -> Pad { let v = Pad(e); v.accessibilityIdentifier = "picture"; v.isAccessibilityElement = true; v.accessibilityLabel = "Picture"; return v }
    func updateUIView(_ v: Pad, context: Context) { v.setNeedsDisplay() }
    final class Pad: UIView {
        let e: Editing
        init(_ e: Editing) { self.e = e; super.init(frame: .zero); backgroundColor = .clear; contentMode = .redraw; isMultipleTouchEnabled = false }
        required init?(coder: NSCoder) { nil }
        private var place: (CGRect, CGFloat) { let w = CGFloat(e.base.width), h = CGFloat(e.base.height), k = min((bounds.width - 24) / w, (bounds.height - 24) / h, 1); return (CGRect(x: bounds.midX - w * k / 2, y: bounds.midY - h * k / 2, width: w * k, height: h * k), max(k, 0.001)) }
        private func point(_ t: Set<UITouch>) -> CGPoint? { guard let p = t.first?.location(in: self) else { return nil }; let (r, k) = place; return CGPoint(x: (p.x - r.minX) / k, y: (p.y - r.minY) / k) }
        override func touchesBegan(_ t: Set<UITouch>, with ev: UIEvent?) { if let p = point(t) { e.press(p) } }
        override func touchesMoved(_ t: Set<UITouch>, with ev: UIEvent?) { if let p = point(t) { e.drag(p) } }
        override func touchesEnded(_ t: Set<UITouch>, with ev: UIEvent?) { e.release() }
        override func touchesCancelled(_ t: Set<UITouch>, with ev: UIEvent?) { e.release() }
        override func draw(_ dirty: CGRect) {
            guard let c = UIGraphicsGetCurrentContext() else { return }; let (r, k) = place; c.interpolationQuality = .high; c.saveGState(); c.translateBy(x: r.minX, y: r.minY); c.scaleBy(x: k, y: k); Markup.paint(e.base, e.marks, c); c.restoreGState()
            guard let i = e.current, e.marks.indices.contains(i), [.select, .crop, .blur].contains(e.tool) else { return }
            let b = e.marks[i].bounds, q = CGRect(x: r.minX + b.minX * k, y: r.minY + b.minY * k, width: b.width * k, height: b.height * k).insetBy(dx: -4, dy: -4); c.setStrokeColor(CGColor(srgbRed: 0.839, green: 0.188, blue: 0.165, alpha: 1)); c.setLineWidth(1.5); c.setLineDash(phase: 0, lengths: [5, 4]); c.stroke(q)
        }
    }
}
