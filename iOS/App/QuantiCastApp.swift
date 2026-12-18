import Photos
import QuantiCore
import QuantiPhone
import SwiftUI

@main
struct QuantiCastApp: App {
    @StateObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            TabView(selection: $store.tab) {
                RecordView().tabItem { Label("Record", systemImage: "record.circle") }.tag(Store.Tab.record)
                SnapView().tabItem { Label("Snap", systemImage: "camera.viewfinder") }.tag(Store.Tab.snap)
                GuideView().tabItem { Label("Guide", systemImage: "list.number") }.tag(Store.Tab.guide)
            }
            .tint(Brand.red).environmentObject(store).onOpenURL { _ in store.tab = .record }
            .sheet(item: $store.sharing) { Share(items: $0.items).presentationDetents([.medium, .large]) }
            .alert(store.problem ?? "", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) { Button("OK") {} }
        }
        .onChange(of: phase) { _, p in if p == .active { store.refresh() } else { store.saveGuide() } }
    }
}

enum Brand { static let red = Color(red: 0.839, green: 0.188, blue: 0.165) }

struct Pill: ButtonStyle {
    var primary = false
    @Environment(\.isEnabled) private var on
    func makeBody(configuration c: Configuration) -> some View {
        c.label.fontWeight(.semibold).lineLimit(1).padding(.horizontal, 18).frame(minHeight: 48).foregroundStyle(primary ? Color.white : Color.primary)
            .background(Capsule().fill(primary ? AnyShapeStyle(Brand.red.gradient) : AnyShapeStyle(.quaternary))).brightness(c.isPressed ? -0.08 : 0).opacity(on ? 1 : 0.45)
    }
}

struct Share: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ v: UIActivityViewController, context: Context) {}
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    enum Tab { case record, snap, guide }
    struct Recording: Identifiable, Hashable { var id: URL { url }; let url: URL, seconds: Double, bytes: Int64, at: Date; var name: String { url.deletingPathExtension().lastPathComponent } }
    struct Sharing: Identifiable { let id = UUID(); let items: [Any] }
    struct Step: Identifiable, Codable {
        var id = UUID()
        var text = ""
        var png: Data
        var width: Int
        var height: Int
        var x: Double?
        var y: Double?
    }

    @Published var tab = Tab.record
    @Published private(set) var recordings: [Recording] = []
    @Published private(set) var inbox: [URL] = []
    @Published private(set) var live = false
    @Published var sharing: Sharing?
    @Published var opened: Recording?
    @Published var note: String?
    @Published var problem: String?
    @Published var title = "" { didSet { touched = true } }
    @Published var steps: [Step] = [] { didSet { touched = true } }
    private var touched = false, working = false
    let base: URL
    /// Where iOS's recording helper writes. Finished recordings move to `library`.
    var videos: URL { base.appendingPathComponent("Recordings", isDirectory: true) }
    /// The app's own Recordings folder: the Files app shows it under On My iPhone, QuantiClip.
    let library = URL.documentsDirectory.appendingPathComponent("Recordings", isDirectory: true)
    private var seen = Set<URL>(), first = true
    var fromSafari: URL { base.appendingPathComponent("Inbox", isDirectory: true) }
    private let draft = URL.applicationSupportDirectory.appendingPathComponent("guide.json"), shared = UserDefaults(suiteName: "group.com.quantisheet.quanticast")

    private init() {
        // Without the app group (an unsigned simulator build) use a folder of the app's own that is not the Documents one, so `videos` and `library` stay apart.
        base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.quantisheet.quanticast") ?? URL.applicationSupportDirectory.appendingPathComponent("Shared", isDirectory: true)
        for d in [videos, library, fromSafari, URL.applicationSupportDirectory] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        if let d = try? Data(contentsOf: draft), let g = try? JSONDecoder().decode(Draft.self, from: d) { title = g.title; steps = g.steps; touched = false }
        NotificationCenter.default.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in try? await Task.sleep(nanoseconds: 1_500_000_000); self?.refresh() } }
        #if DEBUG
        if CommandLine.arguments.contains("--samples") { Samples.fill(self) }
        // Tests and screenshots can start on a tab: --tab snap or --tab guide.
        if let i = CommandLine.arguments.firstIndex(of: "--tab"), i + 1 < CommandLine.arguments.count { tab = ["snap": .snap, "guide": .guide][CommandLine.arguments[i + 1]] ?? .record }
        #endif
        refresh()
    }
    private struct Draft: Codable { let title: String, steps: [Step] }
    func saveGuide() { guard touched, let d = try? JSONEncoder().encode(Draft(title: title, steps: steps)) else { return }; if (try? d.write(to: draft, options: .atomic)) != nil { touched = false } }

    /// Finds recordings, and makes each new one an ordinary video. One cut off by a restart or a full device is repaired the same way.
    func refresh() {
        let now = shared?.string(forKey: "live"); live = now != nil && UIScreen.main.isCaptured
        guard !working else { return }; working = true; let dir = videos, lib = library, box = fromSafari, busy = live ? now : nil, last = shared?.dictionary(forKey: "last")
        Task.detached(priority: .userInitiated) {
            let f = FileManager.default, keys: [URLResourceKey] = [.fileSizeKey, .creationDateKey, .contentModificationDateKey]; var found: [Recording] = []
            var empty = 0
            for u in (try? f.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)) ?? [] where u.pathExtension == "mp4" {
                guard let v = try? u.resourceValues(forKeys: Set(keys)), u.lastPathComponent != busy || Date().timeIntervalSince(v.contentModificationDate ?? .distantPast) > 8 else { continue }
                if Movie.finish(u) == .nothingRecorded { try? f.removeItem(at: u); empty += 1; continue }
                if Movie(u) != nil, dir.standardizedFileURL != lib.standardizedFileURL { let to = Files.free(beside: lib.appendingPathComponent(u.lastPathComponent), suffix: ""); try? f.moveItem(at: u, to: to) }
            }
            for u in (try? f.contentsOfDirectory(at: lib, includingPropertiesForKeys: keys)) ?? [] where u.pathExtension == "mp4" {
                guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
                guard let m = Movie(u) else { continue }; found.append(.init(url: u, seconds: m.length, bytes: Int64((try? f.attributesOfItem(atPath: u.path)[.size] as? Int64) ?? 0), at: v.creationDate ?? .now))
            }
            let files = ((try? f.contentsOfDirectory(at: box, includingPropertiesForKeys: [.creationDateKey])) ?? []).filter { !$0.lastPathComponent.hasPrefix(".") }.sorted { $0.lastPathComponent < $1.lastPathComponent }, list = found.sorted { $0.at > $1.at }
            await MainActor.run { self.arrived(list, empty: empty, last: last); self.recordings = list; self.inbox = files; self.working = false }
        }
    }
    /// Opens a recording that just arrived, or says why there isn't one.
    private func arrived(_ list: [Recording], empty: Int, last: [String: Any]?) {
        let new = list.filter { !seen.contains($0.url) }; seen.formUnion(list.map(\.url)); defer { first = false }
        if let state = last?["state"] as? String, state != "recording" {
            shared?.removeObject(forKey: "last"); let why = (last?["why"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            if state == "failed" { problem = why ?? "The recording stopped early." } else if state == "empty" || (new.isEmpty && empty > 0) { problem = "Nothing was recorded. Tap Record, then Start Broadcast, and stop it from the red mark at the top of the screen." }
        }
        // Not with made-up content: the sample recording must not pull a test or screenshot back to Record.
        if !first, let n = new.first, opened == nil, !CommandLine.arguments.contains("--samples") { tab = .record; opened = n }
    }
    func saveToPhotos(_ u: URL) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { s in
            guard s == .authorized || s == .limited else { Task { @MainActor in self.problem = "QuantiClip isn't allowed to add to Photos. Turn it on in Settings, Apps, QuantiClip, Photos." }; return }
            PHPhotoLibrary.shared().performChanges({ _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: u) }) { ok, e in Task { @MainActor in if ok { self.note = "Saved to Photos" } else { self.problem = "It couldn't be saved to Photos. \(e?.localizedDescription ?? "")" } } }
        }
    }
    func delete(_ u: URL) { do { try FileManager.default.removeItem(at: u) } catch { problem = "That couldn't be deleted." }; refresh() }
    func share(_ d: Data, _ name: String) {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(name); do { try d.write(to: u, options: .atomic); sharing = .init(items: [u]) } catch { problem = "The file couldn't be made. Check that this device has room." }
    }
}
