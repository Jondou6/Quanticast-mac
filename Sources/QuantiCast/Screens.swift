import AppKit
import ScreenCaptureKit

/// What is on the screen right now, front to back. Positions are points from the top left of the main screen.
struct OnScreen {
    let id: CGWindowID, pid: pid_t, owner: String, layer: Int, frame: CGRect
    static func list() -> [OnScreen] {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return all.compactMap { w in
            guard let b = w[kCGWindowBounds as String] as? NSDictionary, let f = CGRect(dictionaryRepresentation: b), let id = w[kCGWindowNumber as String] as? Int, let pid = w[kCGWindowOwnerPID as String] as? Int, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.01 else { return nil }
            return OnScreen(id: CGWindowID(id), pid: pid_t(pid), owner: w[kCGWindowOwnerName as String] as? String ?? "", layer: w[kCGWindowLayer as String] as? Int ?? 0, frame: f)
        }
    }
    /// Windows a person would call windows, without QuantiCast's own.
    static func ordinary() -> [OnScreen] { list().filter { $0.layer >= 0 && $0.layer < 20 && $0.pid != ProcessInfo.processInfo.processIdentifier && $0.frame.width > 40 && $0.frame.height > 30 } }
    static func own(_ p: CGPoint) -> Bool { list().first { $0.frame.contains(p) && $0.layer < 1000 }?.pid == ProcessInfo.processInfo.processIdentifier }
}

@MainActor
enum Snap {
    private static var busy = false
    /// Freezes the screen, lets the person choose, and returns that part of it. Nil if they cancelled.
    static func take() async throws -> CGImage? {
        guard !busy else { return nil }; busy = true; defer { busy = false }
        _ = try await Sources.refresh(); let windows = OnScreen.ordinary().map(\.frame); var shots: [CGDirectDisplayID: CGImage] = [:]
        for d in Sources.content?.displays ?? [] {
            let (f, size, _) = Recorder.filter(for: .display(d)), c = SCStreamConfiguration(); c.width = size.w; c.height = size.h; c.showsCursor = false; c.captureResolution = .best
            shots[d.displayID] = try await SCScreenshotManager.captureImage(contentFilter: f, configuration: c)
        }
        guard let (d, r) = await AreaPicker.pick(frozen: shots, windows: windows), let shot = shots[d.displayID] else { return nil }
        let k = CGFloat(shot.width) / d.frame.width
        return shot.cropping(to: CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k).integral.intersection(CGRect(x: 0, y: 0, width: shot.width, height: shot.height)))
    }
}

/// A window that asks before throwing work away.
@MainActor
final class Document: NSObject, NSWindowDelegate {
    private static var open: [Document] = []
    private let window: NSWindow, unsaved: () -> Bool, save: () -> Bool, question: String, detail: String, keep: String
    private init(_ w: NSWindow, _ unsaved: @escaping () -> Bool, _ save: @escaping () -> Bool, _ q: (String, String, String)) { window = w; self.unsaved = unsaved; self.save = save; (question, detail, keep) = q }

    @discardableResult
    static func show(_ title: String, _ view: NSViewController, size: CGSize, least: CGSize, ask: (String, String, String), unsaved: @escaping () -> Bool, save: @escaping () -> Bool) -> NSWindow {
        let w = NSWindow(contentViewController: view); w.title = title; w.styleMask = [.titled, .closable, .miniaturizable, .resizable]; w.isReleasedWhenClosed = false; w.tabbingMode = .disallowed
        let room = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.size ?? size; w.contentMinSize = least; w.setContentSize(CGSize(width: max(least.width, min(size.width, room.width - 40)), height: max(least.height, min(size.height, room.height - 60)))); w.center()
        let d = Document(w, unsaved, save, ask); w.delegate = d; open.append(d); NSApp.activate(ignoringOtherApps: true); w.makeKeyAndOrderFront(nil); return w
    }
    static var any: Bool { !open.isEmpty }
    /// Before quitting. False if the person wants to stay.
    static func closeAll() -> Bool { for d in open.reversed() { d.window.makeKeyAndOrderFront(nil); guard d.windowShouldClose(d.window) else { return false }; d.window.close() }; return true }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        window.makeFirstResponder(nil); guard unsaved() else { return true }
        let a = NSAlert(); a.messageText = question; a.informativeText = detail; a.addButton(withTitle: keep); a.addButton(withTitle: "Cancel"); let b = a.addButton(withTitle: "Don't \(keep)"); b.hasDestructiveAction = true
        switch a.runModal() { case .alertFirstButtonReturn: return save(); case .alertThirdButtonReturn: return true; default: return false }
    }
    func windowWillClose(_ n: Notification) { Document.open.removeAll { $0 === self } }
}
