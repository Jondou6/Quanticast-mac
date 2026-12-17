import AppKit
import ScreenCaptureKit
import SwiftUI

/// 3, 2, 1 in the middle of what will be recorded.
@MainActor
enum Countdown {
    private static var panel: NSPanel?
    static func show(_ n: Int, on t: Target) {
        let p = panel ?? { let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 180, height: 180), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.level = .screenSaver; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; return p }()
        p.contentView = NSHostingView(rootView: Text("\(n)").font(.system(size: 104, weight: .semibold)).foregroundStyle(.white).frame(width: 180, height: 180).background(RoundedRectangle(cornerRadius: 36).fill(.black.opacity(0.8))))
        var r = t.display.frame; if case .area(let d, let a) = t { r = a.offsetBy(dx: d.frame.minX, dy: d.frame.minY) } else if case .window(let w, _) = t { r = w.frame }
        let top = NSScreen.screens.first?.frame.maxY ?? 0 // capture counts from the top of the main screen, windows from its bottom
        p.setFrameOrigin(NSPoint(x: r.midX - 90, y: top - r.midY - 90)); p.orderFrontRegardless(); panel = p
    }
    static func hide() { panel?.orderOut(nil) }
}

/// Drag over part of a screen. Esc cancels.
@MainActor
final class AreaPicker {
    private static var current: AreaPicker?
    private var panels: [NSPanel] = [], done: CheckedContinuation<Target?, Never>?

    static func pick() async -> Target? {
        let p = AreaPicker(); current = p; defer { current = nil }
        return await withCheckedContinuation { c in p.done = c; p.open() }
    }
    private func open() {
        for s in NSScreen.screens {
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID, let d = Sources.display(id: id) else { continue }
            let p = KeyPanel(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.level = .screenSaver; p.isReleasedWhenClosed = false; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let v = PickView(frame: NSRect(origin: .zero, size: s.frame.size)); v.finish = { [weak self] r in self?.close(r.map { .area(d, $0) }) }
            p.contentView = v; p.setFrame(s.frame, display: true); p.orderFrontRegardless(); panels.append(p)
        }
        guard let f = panels.first else { close(nil); return }
        f.makeKey(); f.makeFirstResponder(f.contentView)
    }
    private func close(_ t: Target?) { panels.forEach { $0.orderOut(nil) }; panels = []; done?.resume(returning: t); done = nil }

    private final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }
    private final class PickView: NSView {
        var finish: ((CGRect?) -> Void)?
        private var from: NSPoint?, sel = NSRect.zero
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
        override func mouseDown(with e: NSEvent) { window?.makeKey(); from = convert(e.locationInWindow, from: nil); sel = .zero; needsDisplay = true }
        override func mouseDragged(with e: NSEvent) { guard let f = from else { return }; let p = convert(e.locationInWindow, from: nil); sel = NSRect(x: min(f.x, p.x), y: min(f.y, p.y), width: abs(f.x - p.x), height: abs(f.y - p.y)).intersection(bounds); needsDisplay = true }
        override func mouseUp(with e: NSEvent) { if sel.width >= 64 && sel.height >= 64 { finish?(sel.integral) } else { sel = .zero; needsDisplay = true } }
        override func rightMouseDown(with e: NSEvent) { finish?(nil) }
        override func keyDown(with e: NSEvent) { if e.keyCode == 53 { finish?(nil) } else { super.keyDown(with: e) } }
        override func draw(_ dirty: NSRect) {
            NSColor.black.withAlphaComponent(0.45).setFill(); bounds.fill()
            let t: String
            if sel.isEmpty { t = "Drag over the area to record. Esc cancels." } else {
                NSColor.clear.setFill(); sel.fill(using: .copy); NSColor(red: 0.839, green: 0.188, blue: 0.165, alpha: 1).setStroke(); let b = NSBezierPath(rect: sel); b.lineWidth = 2; b.stroke()
                let k = window?.backingScaleFactor ?? 1; t = "\(Int(sel.width * k)) × \(Int(sel.height * k))"
            }
            let s = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.white]), z = s.size()
            let at = sel.isEmpty ? NSPoint(x: bounds.midX - z.width / 2, y: bounds.maxY - 130) : NSPoint(x: sel.midX - z.width / 2, y: sel.minY > 44 ? sel.minY - 34 : sel.minY + 14)
            NSColor.black.withAlphaComponent(0.8).setFill(); NSBezierPath(roundedRect: NSRect(x: at.x - 14, y: at.y - 6, width: z.width + 28, height: z.height + 12), xRadius: 16, yRadius: 16).fill(); s.draw(at: at)
        }
    }
}
