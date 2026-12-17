import Combine
import CoreGraphics
import Foundation

/// A picture being marked up, with undo. Knows nothing about windows.
@MainActor
public final class Editing: ObservableObject {
    private struct Step { var base: CGImage, marks: [Mark] }
    @Published public private(set) var base: CGImage
    @Published public private(set) var marks: [Mark] = []
    @Published public var tool = Tool.arrow { didSet { if tool != oldValue { finishTyping(); current = nil; note = "" } } }
    @Published public private(set) var color = 0
    @Published public private(set) var current: Int?
    @Published public private(set) var typing = false
    @Published public var frame = false { didSet { if frame != oldValue { changed = true; note = frame ? "Shadow border added" : "Shadow border removed" } } }
    @Published public var changed: Bool
    @Published public var note = ""
    @Published private var past: [Step] = []
    @Published private var future: [Step] = []
    private var before: Step, last = CGPoint.zero, dragging = false

    /// `unit` is how big marks are, in pixels per point of the screen the picture came from. Left out, it follows the width.
    public init(_ image: CGImage, changed: Bool, unit: CGFloat? = nil) { fixedUnit = unit; base = image; self.changed = changed; before = Step(base: image, marks: []) }
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    /// Marks grow with the picture, so they look the same on every screen.
    private let fixedUnit: CGFloat?
    public var unit: CGFloat { fixedUnit ?? max(0.8, min(3, CGFloat(base.width) / 1100)) }
    public func output() -> CGImage { let o = Markup.flatten(base, marks.filter { $0.tool != .write || !$0.text.isEmpty }); return frame ? Markup.framed(o) : o }

    private var now: Step { Step(base: base, marks: marks) }
    private func set(_ s: Step) { base = s.base; marks = s.marks; current = nil }
    private func remember(_ s: Step) { past.append(s); if past.count > 60 { past.removeFirst() }; future = []; changed = true; note = "" }

    public func undo() { finishTyping(); guard let s = past.popLast() else { return }; future.append(now); set(s); changed = true }
    public func redo() { finishTyping(); guard let s = future.popLast() else { return }; past.append(now); set(s); changed = true }
    public func choose(color c: Int) {
        color = c; guard let i = current, typing || tool == .select, marks[i].color != c else { return }
        if !typing { remember(now) }; marks[i].color = c
    }
    public func delete() { guard tool == .select, let i = current else { return }; remember(now); marks.remove(at: i); current = nil }

    private func inside(_ p: CGPoint) -> CGPoint { CGPoint(x: max(0, min(CGFloat(base.width), p.x)), y: max(0, min(CGFloat(base.height), p.y))) }
    public func press(_ at: CGPoint) {
        if typing { finishTyping(); return }
        let p = inside(at); last = p; before = now
        if tool == .select { current = marks.indices.last { marks[$0].bounds.insetBy(dx: -8 * marks[$0].unit, dy: -8 * marks[$0].unit).contains(p) }; dragging = current != nil; return }
        var m = Mark(tool, p, p, color: color, unit: unit)
        if tool == .number { m.n = (marks.filter { $0.tool == .number }.map(\.n).max() ?? 0) + 1; marks.append(m); remember(before); return }
        if tool == .write { m.a.y = max(0, p.y - 13 * unit); marks.append(m); current = marks.count - 1; remember(before); typing = true; return }
        marks.append(m); current = marks.count - 1; dragging = true
    }
    public func drag(_ at: CGPoint) {
        guard dragging, let i = current else { return }; let p = inside(at)
        if tool == .select { let d = CGVector(dx: p.x - last.x, dy: p.y - last.y); marks[i].a.x += d.dx; marks[i].a.y += d.dy; marks[i].b.x += d.dx; marks[i].b.y += d.dy; last = p } else { marks[i].b = p }
    }
    public func release() {
        guard dragging, let i = current else { return }; dragging = false; let m = marks[i]
        if tool == .select { if m.a != before.marks[i].a { remember(before) }; return }
        current = nil; let r = m.rect
        if hypot(r.width, r.height) < 6 * m.unit { marks = before.marks; return }
        if tool == .crop {
            marks = before.marks; let c = r.integral.intersection(CGRect(x: 0, y: 0, width: base.width, height: base.height))
            guard c.width > 8, c.height > 8, let cut = base.cropping(to: c) else { return }
            base = cut; for k in marks.indices { marks[k].a.x -= c.minX; marks[k].b.x -= c.minX; marks[k].a.y -= c.minY; marks[k].b.y -= c.minY }
            remember(before); tool = .arrow; return
        }
        remember(before)
    }

    public func type(_ s: String) { if typing, let i = current { marks[i].text += s } }
    public func backspace() { if typing, let i = current, !marks[i].text.isEmpty { marks[i].text.removeLast() } }
    public func finishTyping() {
        guard typing, let i = current else { return }; typing = false; current = nil
        if marks[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { marks.remove(at: i); _ = past.popLast() }
    }
}
