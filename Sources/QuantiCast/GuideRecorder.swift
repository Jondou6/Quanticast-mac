import AppKit
import ApplicationServices
import QuantiCore
import QuantiMarkup
import ScreenCaptureKit

/// Every click becomes a step with a picture and a description. Typing is never recorded.
@MainActor
final class GuideRecorder: ObservableObject {
    private struct Entry { let id: Int, right: Bool, app: String?; var what: String?, doubled = false, png: Data?, w = 0, h = 0 }
    @Published private(set) var count = 0
    @Published var paused = false
    private(set) var running = false
    var onStopped: (() -> Void)?

    private var entries: [Entry] = [], nextID = 0, lastPid: pid_t = 0, pictures = 0, names = 0
    private var monitor: Any?, timer: Timer?, frames: [CGDirectDisplayID: Frames] = [:], displays: [SCDisplay] = []
    private let pictureQueue = DispatchQueue(label: "quanticast.guide.pictures", qos: .userInitiated), nameQueue = DispatchQueue(label: "quanticast.guide.names", qos: .userInitiated)
    // Names are read while the pointer rests on something, before the click: afterwards the menu or button is often gone.
    private var resting = CGPoint(x: -1, y: -1), movedAt = 0.0, tried = CGPoint(x: -1, y: -1), triedAt = 0.0, looking = false, clickedAt = 0.0
    private var seen: (what: Names.What, at: CGPoint, window: CGWindowID, time: Double)?
    private var asked = Set<pid_t>()

    /// Automatic button names need Accessibility access to other apps, which the App Sandbox cannot grant.
    private static var canReadNames: Bool { !AppModel.sandboxed && AXIsProcessTrusted() }

    func start() async throws {
        entries = []; count = 0; paused = false; lastPid = 0; seen = nil; asked = []
        _ = try await Sources.refresh(); displays = Sources.content?.displays ?? []; frames = [:]
        for d in displays {
            let f = Frames(); f.onStopped = { [weak self] in Task { @MainActor in if self?.running == true { self?.onStopped?() } } }
            let (filter, size, _) = Recorder.filter(for: .display(d)), c = SCStreamConfiguration(); c.width = size.w; c.height = size.h; c.minimumFrameInterval = CMTime(value: 1, timescale: 15); c.queueDepth = 8; c.pixelFormat = kCVPixelFormatType_32BGRA; c.colorSpaceName = CGColorSpace.sRGB; c.showsCursor = false
            let s = SCStream(filter: filter, configuration: c, delegate: f); try s.addStreamOutput(f, type: .screen, sampleHandlerQueue: f.queue); f.stream = s
            do { try await s.startCapture() } catch { await stopStreams(); throw error }
            frames[d.displayID] = f
        }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in
            let p = e.cgEvent?.location ?? .zero, right = e.type == .rightMouseDown, n = e.clickCount, t = e.timestamp; MainActor.assumeIsolated { self?.clicked(p, right: right, times: n, at: t) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }; running = true
    }
    private func stopStreams() async { for f in frames.values { try? await f.stream?.stopCapture(); f.clear() }; frames = [:] }

    func undo() { if !entries.isEmpty { entries.removeLast(); count = entries.count; lastPid = 0 } }

    func finish() async -> [GuideStep] {
        guard running else { return [] }; running = false; if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil; timer?.invalidate(); timer = nil
        await stopStreams(); while pictures > 0 { try? await Task.sleep(nanoseconds: 20_000_000) }
        for _ in 0..<75 where names > 0 { try? await Task.sleep(nanoseconds: 20_000_000) } // at most 1.5 s
        return entries.compactMap { e in e.png.map { var t = Wording.sentence(e.what, right: e.right, app: e.app); if e.doubled { t = Wording.doubled(t) }; return GuideStep(text: t, png: $0, width: e.w, height: e.h) } }
    }

    private func look() {
        guard Self.canReadNames, !paused, !looking, NSEvent.pressedMouseButtons == 0, let p = CGEvent(source: nil)?.location else { return }; let t = ProcessInfo.processInfo.systemUptime
        if p != resting { resting = p; movedAt = t; return }
        guard t - movedAt > 0.04, p != tried || t - triedAt > (seen == nil ? 0.3 : 1) else { return }; tried = p; triedAt = t
        guard let w = OnScreen.list().first(where: { $0.frame.contains(p) && $0.layer < 1000 }), w.pid != ProcessInfo.processInfo.processIdentifier else { seen = nil; return }
        wake(w.pid); looking = true
        nameQueue.async { [weak self] in
            let n = Names.at(p); DispatchQueue.main.async { guard let self else { return }; self.looking = false; if self.clickedAt < t { self.seen = n.map { ($0, p, w.id, ProcessInfo.processInfo.systemUptime) } } }
        }
    }
    /// Programs built on Electron describe their buttons only after being asked to.
    private func wake(_ pid: pid_t) { if asked.insert(pid).inserted { nameQueue.async { AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXManualAccessibility" as CFString, kCFBooleanTrue) } } }

    private func clicked(_ p: CGPoint, right: Bool, times: Int, at t: Double) {
        guard running, !paused else { return }; clickedAt = ProcessInfo.processInfo.systemUptime
        if times > 1 && !right { if !entries.isEmpty { entries[entries.count - 1].doubled = true }; return }
        let all = OnScreen.list(), me = ProcessInfo.processInfo.processIdentifier, top = all.first { $0.frame.contains(p) && $0.layer < 1000 }; if top?.pid == me { return }
        guard let d = displays.first(where: { $0.frame.contains(p) }), let f = frames[d.displayID], let picture = f.before(t) else { return }
        // Which program, and how much of the screen to show: its window, plus any menu being clicked.
        var pid = top?.pid ?? 0, crop = d.frame, app: String?
        if let w = top, w.owner != "Window Server", w.owner != "Dock", w.layer >= 0 {
            let main = all.first { $0.pid == w.pid && $0.layer == 0 && $0.id != w.id && $0.frame.width * $0.frame.height > w.frame.width * w.frame.height }
            if w.layer == 0 || main != nil { crop = w.frame; if let m = main, w.layer != 0 || m.frame.intersects(w.frame) { crop = crop.union(m.frame) } }
        } else if top?.owner != "Dock", (top?.layer ?? 0) >= 0 { pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0 }
        if pid != lastPid, (top?.layer ?? 0) >= 0 { lastPid = pid; app = top?.owner == "Dock" ? "the Dock" : NSRunningApplication(processIdentifier: pid)?.localizedName.map { Wording.clean($0, 40) } }
        nextID += 1; let id = nextID, u = CGFloat(CVPixelBufferGetWidth(picture)) / d.frame.width; entries.append(Entry(id: id, right: right, app: app)); count = entries.count
        crop = crop.intersection(d.frame); if crop.isNull || crop.width < 40 || crop.height < 40 { crop = d.frame }
        let r = CGRect(x: (crop.minX - d.frame.minX) * u, y: (crop.minY - d.frame.minY) * u, width: crop.width * u, height: crop.height * u).integral, at = CGPoint(x: (p.x - d.frame.minX) * u - r.minX, y: (p.y - d.frame.minY) * u - r.minY)
        pictures += 1
        pictureQueue.async { [weak self] in
            let i = Frames.image(picture, r).map { Markup.click($0, at: at, unit: u) }, png = i.flatMap(Markup.png), w = i?.width ?? 0, h = i?.height ?? 0
            DispatchQueue.main.async { guard let self else { return }; self.pictures -= 1; if let k = self.entries.firstIndex(where: { $0.id == id }) { self.entries[k].png = png; self.entries[k].w = w; self.entries[k].h = h } }
        }
        guard Self.canReadNames else { return }
        let here = seen.map { hypot($0.at.x - p.x, $0.at.y - p.y) < 4 } ?? false
        if let s = seen, s.window == top?.id, s.what.frame.contains(p), clickedAt - s.time < (here ? 2.5 : 1.5), here || s.what.frame.width * s.what.frame.height < 20_000 { entries[entries.count - 1].what = s.what.words } else {
            names += 1; let window = top?.id
            nameQueue.async { [weak self] in
                let n = Names.at(p), still = OnScreen.list().first { $0.frame.contains(p) && $0.layer < 1000 }?.id == window // if the window has changed, no name is better than a wrong one
                DispatchQueue.main.async { guard let self else { return }; self.names -= 1; if still, let n, let k = self.entries.firstIndex(where: { $0.id == id }) { self.entries[k].what = n.words } }
            }
        }
        seen = nil; tried = CGPoint(x: -1, y: -1)
    }
}

/// Keeps the last moments of a screen, so that a step shows it as it was before the click did anything.
final class Frames: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "quanticast.guide.frames", qos: .userInitiated); var stream: SCStream?, onStopped: (() -> Void)?
    private let lock = NSLock(); private var kept: [(time: Double, picture: CVPixelBuffer)] = []
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) { guard type == .screen, let p = b.imageBuffer else { return }; lock.lock(); kept.append((b.presentationTimeStamp.seconds, p)); if kept.count > 3 { kept.removeFirst() }; lock.unlock() }
    func stream(_ s: SCStream, didStopWithError e: Error) { onStopped?() }
    func before(_ t: Double) -> CVPixelBuffer? { lock.lock(); defer { lock.unlock() }; return (kept.last { $0.time <= t } ?? kept.first)?.picture }
    func clear() { lock.lock(); kept = []; lock.unlock() }

    private static let context = CIContext(options: [.cacheIntermediates: false])
    static func image(_ p: CVPixelBuffer, _ r: CGRect) -> CGImage? {
        let i = CIImage(cvPixelBuffer: p), q = r.intersection(CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(p), height: CVPixelBufferGetHeight(p))); guard !q.isEmpty else { return nil }
        return context.createCGImage(i, from: CGRect(x: q.minX, y: i.extent.height - q.maxY, width: q.width, height: q.height), format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}

/// What is at a point, in words, from the descriptions programs give to VoiceOver. Needs the Accessibility permission.
enum Names {
    struct What { let words: String, frame: CGRect }
    private static func get(_ e: AXUIElement, _ a: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil }
    private static func text(_ e: AXUIElement, _ a: String) -> String { Wording.clean(get(e, a) as? String ?? "", 70) }
    private static func element(_ e: AXUIElement, _ a: String) -> AXUIElement? { get(e, a).flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil } }
    private static func frame(_ e: AXUIElement) -> CGRect {
        guard let p = get(e, "AXPosition"), let s = get(e, "AXSize"), CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return .null }
        var o = CGPoint.zero, z = CGSize.zero; return AXValueGetValue(p as! AXValue, .cgPoint, &o) && AXValueGetValue(s as! AXValue, .cgSize, &z) ? CGRect(origin: o, size: z) : .null
    }
    private static let kinds = ["AXButton": "button", "AXPopUpButton": "menu", "AXMenuButton": "menu", "AXCheckBox": "checkbox", "AXRadioButton": "option", "AXLink": "link", "AXTextField": "box", "AXComboBox": "box", "AXSearchField": "box", "AXMenuItem": "", "AXMenuBarItem": "menu", "AXSlider": "slider", "AXDisclosureTriangle": "arrow", "AXDockItem": "", "AXRow": "", "AXCell": ""]
    private static let walls: Set<String> = ["AXWindow", "AXSheet", "AXScrollArea", "AXWebArea", "AXTable", "AXOutline", "AXList", "AXToolbar", "AXMenu", "AXMenuBar", "AXTabGroup", "AXSplitGroup", "AXApplication", "AXBrowser"]

    private static func name(_ e: AXUIElement, _ role: String) -> String {
        let sub = text(e, "AXSubrole"); if sub == "AXSecureTextField" { return text(e, "AXTitle") }
        if let s = ["AXCloseButton": "Close", "AXMinimizeButton": "Minimize", "AXFullScreenButton": "Full Screen", "AXZoomButton": "Zoom"][sub] { return s }
        for a in ["AXTitle", "AXDescription"] { let s = text(e, a); if !s.isEmpty { return s } }
        if let l = element(e, "AXTitleUIElement") { let s = text(l, "AXValue"); if !s.isEmpty { return s } }
        for a in (role == "AXStaticText" ? ["AXValue"] : role == "AXImage" ? ["AXFilename"] : ["AXPlaceholderValue"]) + ["AXHelp"] { let s = text(e, a); if !s.isEmpty { return s } } // never the contents of a box: that could be something typed
        return role == "AXRow" || role == "AXCell" ? label(e, 0) : ""
    }
    /// A row in a list is called by the first words in it.
    private static func label(_ e: AXUIElement, _ depth: Int) -> String {
        guard depth < 3, let kids = get(e, "AXChildren") as? [AXUIElement] else { return "" }
        for k in kids.prefix(6) { let r = text(k, "AXRole"), s = r == "AXStaticText" || (r == "AXTextField" && text(k, "AXSubrole") != "AXSecureTextField" && (get(k, "AXFocused") as? Bool) != true) ? text(k, "AXValue") : label(k, depth + 1); if !s.isEmpty { return s } }
        return ""
    }
    static func at(_ p: CGPoint) -> What? {
        let all = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(all, 0.3); var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(all, Float(p.x), Float(p.y), &hit) == .success, var e = hit else { return nil }
        var pid: pid_t = 0; AXUIElementGetPid(e, &pid); if pid == ProcessInfo.processInfo.processIdentifier { return nil }
        let first = text(e, "AXRole"), small = frame(e), writing = first == "AXTextArea" || first == "AXTextField"; var spare: What?
        // A label or picture inside a button: take the button. Never climb to something much bigger than the spot.
        for _ in 0..<5 {
            let role = text(e, "AXRole"), f = frame(e); if walls.contains(role) || !f.contains(p) || (!small.isNull && f.width * f.height > max(small.width * small.height * 8, 40_000) && spare != nil) { break }
            let n = name(e, role)
            if let k = kinds[role], !n.isEmpty { let s = text(e, "AXSubrole"); return What(words: Wording.quote(n, s == "AXTabButton" ? "tab" : s == "AXSwitch" || s == "AXToggle" ? "switch" : s == "AXSecureTextField" ? "box" : k), frame: f) }
            if spare == nil, !n.isEmpty, role == "AXStaticText" || role == "AXImage" { spare = What(words: Wording.quote(n, ""), frame: f) }
            guard let up = element(e, "AXParent") else { break }; e = up
        }
        return spare ?? (writing && !small.isNull ? What(words: "in the text area", frame: small) : nil)
    }
}
