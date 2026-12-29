import AppKit
import QuantiCore
import QuantiMarkup
import SwiftUI

@MainActor
enum SnapEditor {
    /// A new screenshot, or with `done` a guide's picture.
    @discardableResult
    static func open(_ image: CGImage, folder: URL, done: ((CGImage) -> Void)? = nil) -> NSWindow {
        let e = Editing(image, changed: done == nil); weak var window: NSWindow?
        func save() -> Bool {
            e.finishTyping(); if let done { done(e.output()); e.changed = false; return true }
            do { guard let d = Markup.png(e.output()) else { return false }; let u = try Files.write(d, in: folder, name: Files.stamp("Screenshot"), ext: "png"); e.changed = false; e.note = "Saved \(u.lastPathComponent)"; return true } catch { e.note = "This folder can't be written to. Choose another with Save to."; return false }
        }
        let v = SnapView(e: e, isStep: done != nil, save: { if save(), done != nil { window?.close() } }), k = NSScreen.main?.backingScaleFactor ?? 2
        window = Document.show(done == nil ? "Screenshot" : "Edit Picture", NSHostingController(rootView: v), size: CGSize(width: CGFloat(image.width) / k + 60, height: CGFloat(image.height) / k + 190), least: CGSize(width: 800, height: 480),
                               ask: done == nil ? ("Save this screenshot?", "It hasn't been saved yet.", "Save") : ("Keep your changes to this picture?", "", "Keep"), unsaved: { e.finishTyping(); return e.changed }, save: save)
        return window!
    }
}

struct SnapView: View {
    @ObservedObject var e: Editing
    let isStep: Bool, save: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(Tool.allCases, id: \.self) { t in
                    Button { e.tool = t } label: {
                        VStack(spacing: 4) { Image(systemName: t.symbol).font(.system(size: 16)).frame(height: 20); Text(t.name).font(.system(size: 10.5)) }.frame(width: 56, height: 46)
                            .foregroundStyle(e.tool == t ? Brand.red : .primary).background(RoundedRectangle(cornerRadius: 8).fill(e.tool == t ? Brand.card : .clear)).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(e.tool == t ? .isSelected : [])
                }
                Spacer(minLength: 10)
                ForEach(Array(Markup.colors.enumerated()), id: \.offset) { i, c in
                    Button { e.choose(color: i) } label: { Circle().fill(Color(nsColor: c)).frame(width: 16, height: 16).overlay(Circle().stroke(.secondary.opacity(0.4), lineWidth: 0.5)).padding(3).overlay(Circle().stroke(e.color == i ? Brand.red : .clear, lineWidth: 2)).contentShape(Circle()) }
                        .buttonStyle(.plain).accessibilityLabel(["Red", "Orange", "Yellow", "Green", "Blue", "Black"][i])
                }
                Spacer(minLength: 10)
                Button { e.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!e.canUndo).help("Undo"); Button { e.redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!e.canRedo).help("Redo")
            }.padding(.horizontal, 14).padding(.vertical, 8)
            Divider()
            Canvas(e: e, framed: e.frame && !isStep, save: save, copy: copy).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: .underPageBackgroundColor))
            Divider()
            HStack(spacing: 10) {
                Text(hint).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle); Spacer(minLength: 10)
                if isStep { Button("Done", action: save).buttonStyle(Pill(primary: true, bar: true)).frame(width: 110) } else {
                    Toggle("Shadow border", isOn: $e.frame).toggleStyle(.switch).controlSize(.small).fixedSize(); Button("Copy", action: copy).buttonStyle(Pill()).frame(width: 96); Button("Save", action: save).buttonStyle(Pill(primary: true, bar: true)).frame(width: 96)
                }
            }.padding(.horizontal, 18).padding(.vertical, 8)
        }.tint(Brand.red).frame(minWidth: 800, minHeight: 480)
    }
    private var hint: String {
        if !e.note.isEmpty { return e.note }; if e.typing { return "Type your text, then click anywhere to finish." }
        switch e.tool { case .crop: return "Drag over the part to keep."; case .select: return "Click something you added to move it. Delete removes it."; case .blur: return "Drag over anything private."; case .write: return "Click where the text goes."; default: return "\(e.base.width) × \(e.base.height)" }
    }
    private func copy() {
        e.finishTyping(); let i = e.output(), p = NSPasteboard.general; p.clearContents()
        e.note = p.writeObjects([NSImage(cgImage: i, size: NSSize(width: i.width, height: i.height))]) ? "Copied. Paste it anywhere with Command-V." : "Copying didn't work. Try again."
    }
}

private struct Canvas: NSViewRepresentable {
    @ObservedObject var e: Editing
    let framed: Bool, save: () -> Void, copy: () -> Void
    func makeNSView(context: Context) -> CanvasView { CanvasView(e) }
    func updateNSView(_ v: CanvasView, context: Context) { v.framed = framed; v.save = save; v.copy = copy; v.needsDisplay = true; v.window?.invalidateCursorRects(for: v) }
}

final class CanvasView: NSView {
    private let e: Editing; var framed = false, save: () -> Void = {}, copy: () -> Void = {}
    init(_ e: Editing) { self.e = e; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() { DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(self) } }

    /// Where the picture is, and how many points one of its pixels takes. Never enlarged.
    private var place: (CGRect, CGFloat) {
        let m = framed ? Markup.margin(e.base.width) : 0, w = CGFloat(e.base.width), h = CGFloat(e.base.height), room = bounds.insetBy(dx: 18, dy: 18), k = max(0.01, min(1 / (window?.backingScaleFactor ?? 2), room.width / (w + 2 * m), room.height / (h + 2 * m)))
        return (CGRect(x: bounds.midX - w * k / 2, y: bounds.midY - h * k / 2, width: w * k, height: h * k), k)
    }
    private func pixel(_ ev: NSEvent) -> CGPoint { let p = convert(ev.locationInWindow, from: nil), (r, k) = place; return CGPoint(x: (p.x - r.minX) / k, y: (p.y - r.minY) / k) }
    override func mouseDown(with ev: NSEvent) { window?.makeFirstResponder(self); if e.typing || place.0.insetBy(dx: -8, dy: -8).contains(convert(ev.locationInWindow, from: nil)) { e.press(pixel(ev)) } }
    override func mouseDragged(with ev: NSEvent) { e.drag(pixel(ev)) }
    override func mouseUp(with ev: NSEvent) { e.release() }
    override func resetCursorRects() { addCursorRect(place.0.intersection(bounds), cursor: e.tool == .select ? .arrow : e.tool == .write ? .iBeam : .crosshair) }

    override func keyDown(with ev: NSEvent) {
        if e.typing { interpretKeyEvents([ev]) } else if ev.keyCode == 51 || ev.keyCode == 117 { e.delete() } else { super.keyDown(with: ev) }
    }
    override func insertText(_ s: Any) { e.type((s as? NSAttributedString)?.string ?? s as? String ?? "") }
    override func insertNewline(_ sender: Any?) { e.type("\n") }
    override func deleteBackward(_ sender: Any?) { e.backspace() }
    override func cancelOperation(_ sender: Any?) { e.finishTyping() }
    override func doCommand(by s: Selector) { if responds(to: s) { perform(s, with: nil) } }
    override func performKeyEquivalent(with ev: NSEvent) -> Bool {
        let f = ev.modifierFlags.intersection([.command, .shift, .option, .control]); guard f == .command || f == [.command, .shift] else { return super.performKeyEquivalent(with: ev) }
        switch (ev.charactersIgnoringModifiers?.lowercased() ?? "", f.contains(.shift)) {
        case ("z", false): e.undo(); case ("z", true): e.redo(); case ("c", false): copy(); case ("s", false): save()
        default: return super.performKeyEquivalent(with: ev)
        }
        return true
    }

    override func draw(_ dirty: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }; let (r, k) = place; c.interpolationQuality = .high
        c.saveGState(); c.translateBy(x: r.minX, y: r.minY); c.scaleBy(x: k, y: k)
        if framed { let m = Markup.margin(e.base.width); c.translateBy(x: -m, y: -m); Markup.paintFramed(Markup.flatten(e.base, e.marks), c, scale: k) } else { Markup.paint(e.base, e.marks, c) }
        c.restoreGState(); guard let i = e.current, e.marks.indices.contains(i), e.typing || e.tool == .select || e.tool == .crop || e.tool == .blur else { return }
        let b = e.marks[i].bounds, q = NSRect(x: r.minX + b.minX * k, y: r.minY + b.minY * k, width: b.width * k, height: b.height * k).insetBy(dx: -4, dy: -4), p = NSBezierPath(rect: q); p.lineWidth = 1.3; p.setLineDash([4, 3], count: 2, phase: 0); NSColor(srgbRed: 0.839, green: 0.188, blue: 0.165, alpha: 1).setStroke(); p.stroke()
    }
}
