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

/// Drag over part of a screen. Esc cancels. With frozen pictures of the screens it takes a screenshot: a click chooses a window.
@MainActor
final class AreaPicker {
    private static var current: AreaPicker?
    private var panels: [NSPanel] = [], done: CheckedContinuation<(SCDisplay, CGRect)?, Never>?, frozen: [CGDirectDisplayID: CGImage] = [:], windows: [CGRect] = []

    static func pick(frozen: [CGDirectDisplayID: CGImage] = [:], windows: [CGRect] = []) async -> (SCDisplay, CGRect)? {
        guard current == nil else { return nil }; let p = AreaPicker(); current = p; p.frozen = frozen; p.windows = windows; defer { current = nil }
        return await withCheckedContinuation { c in p.done = c; p.open() }
    }
    private func open() {
        for s in NSScreen.screens {
            guard let id = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID, let d = Sources.display(id: id) else { continue }
            let p = KeyPanel(contentRect: s.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.level = .screenSaver; p.isReleasedWhenClosed = false; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let v = PickView(frame: NSRect(origin: .zero, size: s.frame.size)); v.finish = { [weak self] r in self?.close(r.map { (d, $0) }) }
            v.picture = frozen[id]; v.windows = windows.map { $0.offsetBy(dx: -d.frame.minX, dy: -d.frame.minY).intersection(v.bounds) }.filter { $0.width > 40 && $0.height > 30 }; v.acceptsHover()
            p.contentView = v; p.setFrame(s.frame, display: true); p.orderFrontRegardless(); panels.append(p)
        }
        guard let f = panels.first else { close(nil); return }
        f.makeKey(); f.makeFirstResponder(f.contentView)
    }
    private func close(_ t: (SCDisplay, CGRect)?) { panels.forEach { $0.orderOut(nil) }; panels = []; done?.resume(returning: t); done = nil }

    private final class KeyPanel: NSPanel { override var canBecomeKey: Bool { true } }
    private final class PickView: NSView {
        var finish: ((CGRect?) -> Void)?
        var picture: CGImage?, windows: [NSRect] = []
        private var from: NSPoint?, sel = NSRect.zero, hover = NSRect.zero
        func acceptsHover() { if picture != nil { addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) } }
        private func point(_ p: NSPoint) { let h = windows.first { $0.contains(p) } ?? bounds; if h != hover { hover = h; needsDisplay = true } }
        override func mouseMoved(with e: NSEvent) { if from == nil { point(convert(e.locationInWindow, from: nil)) } }
        override func mouseExited(with e: NSEvent) { if from == nil { hover = .zero; needsDisplay = true } }
        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
        override func mouseDown(with e: NSEvent) { window?.makeKey(); from = convert(e.locationInWindow, from: nil); sel = .zero; needsDisplay = true }
        override func mouseDragged(with e: NSEvent) { guard let f = from else { return }; let p = convert(e.locationInWindow, from: nil); sel = NSRect(x: min(f.x, p.x), y: min(f.y, p.y), width: abs(f.x - p.x), height: abs(f.y - p.y)).intersection(bounds); needsDisplay = true }
        override func mouseUp(with e: NSEvent) {
            from = nil; let least: CGFloat = picture == nil ? 64 : 4
            if picture != nil && sel.width < 5 && sel.height < 5 { point(convert(e.locationInWindow, from: nil)); finish?(hover); return } // a plain click takes the window
            if sel.width >= least && sel.height >= least { finish?(sel.integral) } else { sel = .zero; needsDisplay = true }
        }
        override func rightMouseDown(with e: NSEvent) { finish?(nil) }
        override func keyDown(with e: NSEvent) { if e.keyCode == 53 { finish?(nil) } else { super.keyDown(with: e) } }
        override func draw(_ dirty: NSRect) {
            let shown = from == nil || sel.width >= 5 || sel.height >= 5 ? (sel.isEmpty && from == nil ? hover : sel) : .zero, red = NSColor(red: 0.839, green: 0.188, blue: 0.165, alpha: 1)
            if let i = picture { NSImage(cgImage: i, size: bounds.size).draw(in: bounds, from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil); let d = NSBezierPath(rect: bounds); d.append(NSBezierPath(rect: shown)); d.windingRule = .evenOdd; NSColor.black.withAlphaComponent(0.45).setFill(); d.fill() } else { NSColor.black.withAlphaComponent(0.45).setFill(); bounds.fill() }
            func pill(_ t: String, _ size: CGFloat, _ at: (NSSize) -> NSPoint) {
                let s = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: NSColor.white]), z = s.size(), p = at(z)
                NSColor.black.withAlphaComponent(0.8).setFill(); NSBezierPath(roundedRect: NSRect(x: p.x - 14, y: p.y - 6, width: z.width + 28, height: z.height + 12), xRadius: 14, yRadius: 14).fill(); s.draw(at: p)
            }
            if !shown.isEmpty {
                if picture == nil { NSColor.clear.setFill(); shown.fill(using: .copy) }; red.setStroke(); let b = NSBezierPath(rect: shown.insetBy(dx: 1, dy: 1)); b.lineWidth = 2; b.stroke()
                let k = window?.backingScaleFactor ?? 1; if shown != bounds { pill("\(Int(shown.width * k)) × \(Int(shown.height * k))", 13) { NSPoint(x: shown.midX - $0.width / 2, y: shown.minY > 44 ? shown.minY - 32 : shown.minY + 14) } }
            }
            if from == nil { pill(picture == nil ? "Drag over the area to record. Esc cancels." : "Click a window, or drag over an area. Esc cancels.", 15) { NSPoint(x: bounds.midX - $0.width / 2, y: bounds.maxY - 130) } }
        }
    }
}
