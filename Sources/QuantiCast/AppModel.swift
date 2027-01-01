import AppKit
import AVFoundation
import QuantiCore
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    enum Phase { case idle, counting(Int), starting, recording, saving }
    struct Problem: Identifiable { let id = UUID(); let title: String, detail: String, opensPrivacy: Bool }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var live = Recorder.State()
    @Published private(set) var sources: [Sources.Item] = [.init(id: "display:0", name: "Whole screen")]
    @Published private(set) var mics: [AVCaptureDevice] = []
    @Published private(set) var headline = "Ready to record"
    @Published private(set) var note = "Choose what to record, then press Record."
    @Published private(set) var last: URL?
    @Published var problem: Problem?
    @Published var mode: Mode { didSet { defaults.set(mode.rawValue, forKey: "Mode"); settings = AppModel.load(mode) } }
    @Published var settings: ModeSettings { didSet { if let d = try? JSONEncoder().encode(settings) { defaults.set(d, forKey: "Settings." + mode.rawValue) } } }
    @Published var micID: String { didSet { defaults.set(micID, forKey: "Microphone") } } // "" = the Mac's default
    @Published private(set) var folder: URL

    private let defaults = UserDefaults.standard, recorder = Recorder()
    private var timer: Timer?, counting: Task<Void, Never>?, keys: HotKeys?

    private static func load(_ m: Mode) -> ModeSettings { UserDefaults.standard.data(forKey: "Settings." + m.rawValue).flatMap { try? JSONDecoder().decode(ModeSettings.self, from: $0) } ?? .standard(m) }

    private init() {
        let m = Mode(rawValue: UserDefaults.standard.string(forKey: "Mode") ?? "") ?? .meeting
        mode = m; settings = AppModel.load(m); micID = UserDefaults.standard.string(forKey: "Microphone") ?? ""
        folder = AppModel.savedFolder()
        recorder.onStopped = { [weak self] e in Task { @MainActor in await self?.stop(); self?.problem = .init(title: e.title, detail: e.detail, opensPrivacy: false) } }
        keys = HotKeys([("R", { [weak self] in self?.toggle() }), ("P", { [weak self] in self?.pause() }), ("S", { [weak self] in self?.snap() }), ("G", { [weak self] in self?.guideKey() })])
        guide.onStopped = { [weak self] in self?.finishGuide() }
        recover()
    }

    /// A recording cut off by a crash or power loss is repaired the next time the app opens.
    private func recover() {
        guard let p = defaults.string(forKey: "Unfinished") else { return }
        let u = URL(fileURLWithPath: p)
        if FileManager.default.fileExists(atPath: p) {
            switch Movie.finish(u) {
            case .fixed, .alreadyPlain: last = u; headline = "Recording recovered"; note = describe(u)
            case .diskError: return // not reachable right now: try again next time
            default: note = "The last recording was cut off before anything was stored."
            }
        }
        defaults.removeObject(forKey: "Unfinished")
    }

    func refresh() async {
        guard phase == .idle else { return }
        mics = Sources.microphones()
        guard CGPreflightScreenCaptureAccess() else { return } // asking for the list would bring up the permission prompt
        if var s = try? await Sources.refresh() {
            if settings.source.hasPrefix("app:") && !s.contains(where: { $0.id == settings.source }) { s.append(.init(id: settings.source, name: "That app is not open")) }
            else if !s.contains(where: { $0.id == settings.source }) { settings.source = "display:0" }
            sources = s
        }
    }

    var sizeNote: String {
        var w = 1920, h = 1080
        if settings.source.hasPrefix("display:"), let d = Sources.display(Int(settings.source.dropFirst(8)) ?? 0) { let p = Recorder.filter(for: .display(d)).1; (w, h) = p }
        else if settings.source.hasPrefix("app:"), let v = Sources.window(String(settings.source.dropFirst(4))), let d = Sources.display(containing: v.frame) { let p = Recorder.filter(for: .window(v, on: d)).1; (w, h) = p }
        let e = Plan.encodedSize(w, h), g = Plan.gigabytesPerHour(e.w, e.h, fps: settings.fps, quality: settings.quality, audio: settings.sound || settings.mic)
        return String(format: "%@ %.1f GB per hour", settings.source == "area" ? "Up to" : "About", max(0.1, g))
    }

    var status: String {
        switch phase {
        case .idle: return note
        case .counting(let n): return "Starting in \(n)"
        case .starting: return "Starting…"
        case .saving: return "Saving…"
        case .recording:
            if live.paused { return "Paused" }
            if live.micMissing { return "Recording, but no microphone was found" }
            if settings.mic && !live.micHeard && live.elapsed > 6 { return "Recording, but your microphone is silent. Is it muted?" }
            return live.windowLost ? "Window closed. Still recording sound" : "Recording"
        }
    }

    func toggle() {
        switch phase {
        case .idle: if guiding { return }; counting = Task { await start() }
        case .counting: counting?.cancel(); Countdown.hide(); phase = .idle
        case .recording: Task { await stop() }
        case .starting, .saving: break
        }
    }
    func pause() { guard phase == .recording else { return }; recorder.setPaused(!live.paused); live = recorder.state() }

    private func mayCapture() -> Bool {
        if CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() { return true }
        problem = .init(title: "Allow QuantiClip to record the screen", detail: "In System Settings, turn on QuantiClip under Screen & System Audio Recording. macOS then asks you to quit and reopen QuantiClip.", opensPrivacy: true); return false
    }

    // MARK: Snap and Guide

    enum Tab: String, CaseIterable { case record = "Record", snap = "Snap", guide = "Guide" }
    @Published var tab = Tab(rawValue: UserDefaults.standard.string(forKey: "Tab") ?? "") ?? .record { didSet { defaults.set(tab.rawValue, forKey: "Tab") } }
    let guide = GuideRecorder()
    @Published private(set) var guiding = false
    private var guideBusy = false

    func snap() {
        guard mayCapture(), case let p = phase, p == .idle || p == .recording else { return }
        Task { do { if let i = try await Snap.take() { SnapEditor.open(i, folder: folder) } } catch { let e = Recorder.explain(error); problem = .init(title: "No screenshot was taken", detail: e.detail, opensPrivacy: false) } }
    }
    weak var mainWindow: NSWindow?
    func guideKey() { if guiding { finishGuide() } else { startGuide() } }
    func startGuide() {
        guard phase == .idle, !guiding, !guideBusy, mayCapture() else { return }
        // The Mac App Store sandbox cannot grant Accessibility access to other apps, so asking would
        // show this alert every time. Guide still captures a picture of each click; the person types the words.
        if !AppModel.sandboxed, !AXIsProcessTrusted() {
            let a = NSAlert(); a.messageText = "Let QuantiClip read button names?"; a.informativeText = "With the Accessibility permission, steps say what was clicked, such as Click the “Save” button. Without it every click still gets a picture, and you write the words.\n\nTyping is never recorded."
            a.addButton(withTitle: "Open System Settings"); a.addButton(withTitle: "Continue Without"); a.addButton(withTitle: "Cancel"); NSApp.activate(ignoringOtherApps: true)
            switch a.runModal() { case .alertFirstButtonReturn: _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary); return; case .alertSecondButtonReturn: break; default: return }
        }
        guideBusy = true
        Task {
            do { try await guide.start(); guiding = true; GuideBar.show(guide) { [weak self] in self?.finishGuide() }; mainWindow?.miniaturize(nil) } catch { let e = Recorder.explain(error); problem = .init(title: "The guide couldn't start", detail: e.detail, opensPrivacy: false) }
            guideBusy = false
        }
    }
    func finishGuide() {
        guard guiding, !guideBusy else { return }; guideBusy = true; GuideBar.hide()
        Task {
            let s = await guide.finish(); guiding = false; guideBusy = false; mainWindow?.deminiaturize(nil)
            if s.isEmpty { NSApp.activate(ignoringOtherApps: true); problem = .init(title: "No steps were captured", detail: "Start a guide, then click through the task in another app.", opensPrivacy: false) } else { GuideDoc.open(s, folder: folder) }
        }
    }

    private func start() async {
        guard mayCapture() else { return }
        phase = .starting
        do {
            if settings.mic, AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined { _ = await AVCaptureDevice.requestAccess(for: .audio) }
            if settings.mic, AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
                phase = .idle; problem = .init(title: "QuantiClip can't use the microphone", detail: "Turn it on in System Settings, Privacy & Security, Microphone. Or turn off Microphone here to record without your voice.", opensPrivacy: false); return
            }
            _ = try await Sources.refresh()
            guard let t = try await target() else { phase = .idle; return }
            if settings.countdown {
                for n in [3, 2, 1] { phase = .counting(n); Countdown.show(n, on: t); try await Task.sleep(nanoseconds: 1_000_000_000) }
                Countdown.hide(); phase = .starting; try await Task.sleep(nanoseconds: 80_000_000) // the "1" has to be off the screen
            }
            try Task.checkCancellation()
            try await recorder.begin(.init(target: t, settings: settings, micID: micID.isEmpty ? nil : micID, folder: folder, name: Files.stamp(mode)))
            phase = .recording; live = recorder.state()
            timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in Task { @MainActor in self?.refreshLive() } }
        } catch is CancellationError { Countdown.hide(); phase = .idle } catch {
            Countdown.hide(); phase = .idle; let e = error as? RecorderError ?? Recorder.explain(error); headline = "Nothing was recorded"; note = "Press Record to try again."; problem = .init(title: e.title, detail: e.detail, opensPrivacy: false)
        }
    }

    private func refreshLive() {
        guard phase == .recording else { return }
        var s = recorder.state(); func bar(_ v: Float) -> Float { v > 0.001 ? min(1, max(0, 1 + log10(v) / 2.5)) : 0 }
        s.sound = max(bar(s.sound), live.sound - 0.08); s.mic = max(bar(s.mic), live.mic - 0.08); live = s
    }

    private func target() async throws -> Target? {
        let s = settings.source
        if s == "area" { return await AreaPicker.pick().map { .area($0.0, $0.1) } }
        if s.hasPrefix("app:") {
            guard let w = Sources.window(String(s.dropFirst(4))), let d = Sources.display(containing: w.frame) else { throw RecorderError(title: "That app isn't open", detail: "Open it first, or choose something else to record.") }
            return .window(w, on: d)
        }
        guard let d = Sources.display(Int(s.dropFirst(8)) ?? 0) else { throw RecorderError(title: "No screen was found", detail: "") }
        return .display(d)
    }

    func stop() async {
        guard phase == .recording else { return }
        phase = .saving; timer?.invalidate(); timer = nil
        do { let u = try await recorder.end(); last = u; headline = "Recording saved"; note = describe(u) } catch {
            let e = error as? RecorderError ?? Recorder.explain(error); headline = "Nothing was recorded"; note = "Press Record to try again."; problem = .init(title: e.title, detail: e.detail, opensPrivacy: false)
        }
        phase = .idle; live = .init()
    }

    func trimmed(_ u: URL) { last = u; headline = "Trimmed copy saved"; note = describe(u) }
    private func describe(_ u: URL) -> String { "\(u.lastPathComponent) (\(ByteCountFormatter.string(fromByteCount: Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0), countStyle: .file)))" }

    func play() { if let u = last { NSWorkspace.shared.open(u) } }
    func openFolder() { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); NSWorkspace.shared.open(folder) }
    func reveal() {
        if let u = last, FileManager.default.fileExists(atPath: u.path) { NSWorkspace.shared.activateFileViewerSelecting([u]) } else { openFolder() }
    }
    func chooseFolder() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true; p.directoryURL = folder; p.prompt = "Save Here"
        if p.runModal() == .OK, let u = p.url {
            folder = u; defaults.set(u.path, forKey: "Folder"); AppModel.remember(u); AppModel.keepAccess(to: u)
            last = nil; headline = "Ready to record"; note = "Saving to \(u.lastPathComponent)"
        }
    }

    // MARK: Save folder under the App Sandbox
    // A sandboxed app (Mac App Store) can only write to folders the person picked, and only if it keeps a
    // security-scoped bookmark for them. The Movies folder is allowed by an entitlement, so recordings go to
    // Movies/QuantiClip, where people find them. Documents inside the app's container is only the fallback.

    static var sandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
            || NSHomeDirectory().contains("/Library/Containers/")
    }
    private static var accessed: URL?

    /// Keeps a picked folder open for writing while the app runs.
    private static func keepAccess(to u: URL) {
        guard sandboxed else { return }
        if let a = accessed, a != u { a.stopAccessingSecurityScopedResource() }
        if accessed != u { _ = u.startAccessingSecurityScopedResource(); accessed = u }
    }

    private static func remember(_ u: URL) {
        guard sandboxed, let d = try? u.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        UserDefaults.standard.set(d, forKey: "FolderBookmark")
    }

    private static func savedFolder() -> URL {
        let d = UserDefaults.standard
        if sandboxed {
            // A folder picked in an earlier session, reopened from its bookmark.
            if let b = d.data(forKey: "FolderBookmark") {
                var stale = false
                if let u = try? URL(resolvingBookmarkData: b, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) {
                    keepAccess(to: u); if stale { remember(u) }
                    return u
                }
            }
            // A folder saved by the unsandboxed app can't be written to without being picked again.
            d.removeObject(forKey: "Folder")
            // The container's Movies is a link to the real folder; following it gives a path worth showing.
            let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].resolvingSymlinksInPath().appendingPathComponent("QuantiClip")
            try? FileManager.default.createDirectory(at: movies, withIntermediateDirectories: true)
            if FileManager.default.isWritableFile(atPath: movies.path) { return movies }
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("QuantiClip")
            try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
            return docs
        }
        return d.string(forKey: "Folder").map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("QuantiClip")
    }
    @Published var trimRequest: URL?
    func trimLast() { if let u = last, FileManager.default.fileExists(atPath: u.path) { trimRequest = u } else { chooseAndTrim() } }
    func chooseAndTrim() { let p = NSOpenPanel(); p.allowedContentTypes = [.mpeg4Movie]; p.directoryURL = folder; p.message = "Choose a recording to trim"; if p.runModal() == .OK { trimRequest = p.url } }
    func openPrivacy() { if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(u) } }
}

extension AppModel.Phase: Equatable {}
