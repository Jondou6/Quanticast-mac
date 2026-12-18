import AVKit
import QuantiCore
import ReplayKit
import SwiftUI

struct RecordView: View {
    @EnvironmentObject private var store: Store
    @State private var open: Store.Recording?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 14) {
                        Text(store.live ? "Recording" : "Ready to record").font(.title.weight(.semibold)).foregroundStyle(store.live ? Brand.red : .primary)
                        Text(store.live ? "Tap Stop, or the red mark at the top of the screen, when you're done. The recording then appears here." : "Tap Record, then Start Broadcast. It records everything on your screen, in every app, until you stop it. Then it appears here, ready to save to Photos or share.").multilineTextAlignment(.center).foregroundStyle(.secondary)
                        Text(store.live ? "Stop" : "Record").font(.headline).foregroundStyle(.white).frame(width: 190, height: 54).background(Capsule().fill(Brand.red.gradient)).overlay(Picker().frame(width: 190, height: 54)).accessibilityElement(children: .ignore).accessibilityLabel(store.live ? "Stop" : "Record").accessibilityAddTraits(.isButton).accessibilityIdentifier("record")
                        Label("To add your voice, turn on the microphone in that same box.", systemImage: "mic").font(.footnote).foregroundStyle(.secondary)
                        Label("Phone and FaceTime calls don't share their sound, and some apps hide protected video.", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                Section { if let n = store.note { Label(n, systemImage: "checkmark.circle.fill").foregroundStyle(.green).accessibilityIdentifier("note") } }
                Section {
                    ForEach(store.recordings) { r in
                        Button { open = r } label: { HStack { Image(systemName: "play.rectangle.fill").font(.title2).foregroundStyle(Brand.red); VStack(alignment: .leading, spacing: 2) { Text(r.name).foregroundStyle(Color.primary); Text("\(Plan.clock(r.seconds))  ·  \(ByteCountFormatter.string(fromByteCount: r.bytes, countStyle: .file))").font(.footnote).foregroundStyle(.secondary) }; Spacer() } }
                            .swipeActions { Button("Delete", role: .destructive) { store.delete(r.url) }; Button("Share") { store.sharing = .init(items: [r.url]) }.tint(.blue); Button("Photos") { store.saveToPhotos(r.url) }.tint(.green) }
                    }
                } header: { Text("Recordings") } footer: { Text(store.recordings.isEmpty ? "Your recordings appear here. They're also in the Files app, under On My iPhone, QuantiClip." : "Also in the Files app, under On My iPhone, QuantiClip. Swipe left on one to save or share it.") }
            }
            .navigationTitle("QuantiClip").refreshable { store.refresh() }.sheet(item: $open) { PlayView(r: $0).environmentObject(store) }
            .onChange(of: store.opened) { _, r in if let r { open = r; store.opened = nil } }.onChange(of: store.note) { _, n in if n != nil { Task { try? await Task.sleep(nanoseconds: 4_000_000_000); store.note = nil } } }
        }
    }
    /// Apple's own button: only it can start a recording of the whole screen.
    private struct Picker: UIViewRepresentable {
        func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
            let v = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 190, height: 54)); v.preferredExtension = (Bundle.main.bundleIdentifier ?? "") + ".broadcast"; v.showsMicrophoneButton = true; v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            for case let b as UIButton in v.subviews { b.setImage(nil, for: .normal); b.imageView?.tintColor = .clear; b.frame = v.bounds; b.autoresizingMask = [.flexibleWidth, .flexibleHeight] }; return v
        }
        func updateUIView(_ v: RPSystemBroadcastPickerView, context: Context) {}
    }
}

struct PlayView: View {
    let r: Store.Recording
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var player = AVPlayer()
    @State private var movie: Movie?
    @State private var a = 0.0
    @State private var b = 0.0
    @State private var busy = false
    private var cut: Bool { a > 0.01 || b < r.seconds - 0.01 }
    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                VideoPlayer(player: player).clipShape(RoundedRectangle(cornerRadius: 12))
                TrimBar(length: r.seconds, a: $a, b: $b, snap: { movie?.snap($0) ?? $0 }) { t in player.pause(); player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }.frame(height: 48)
                Text(cut ? "Keeping \(Plan.clock(a)) to \(Plan.clock(b))" : "Drag the red handles to trim").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                if !cut { Button("Save to Photos") { player.pause(); store.saveToPhotos(r.url); dismiss() }.buttonStyle(Pill(primary: true)).accessibilityIdentifier("photos") }
                HStack { Button("Delete", role: .destructive) { player.pause(); store.delete(r.url); dismiss() }.buttonStyle(Pill()); Button(busy ? "Saving…" : cut ? "Save trimmed copy" : "Share", action: go).buttonStyle(Pill(primary: !cut ? false : true)).disabled(busy).accessibilityIdentifier("share") }
            }.padding().navigationTitle(r.name).navigationBarTitleDisplayMode(.inline).toolbar { Button("Done") { dismiss() } }
        }
        .onAppear { movie = Movie(r.url); b = r.seconds; player.replaceCurrentItem(with: AVPlayerItem(url: r.url)) }.onDisappear { player.pause() }
    }
    private func go() {
        player.pause(); guard cut, let m = movie else { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { store.sharing = .init(items: [r.url]) }; return }
        busy = true; let to = Files.free(beside: r.url, suffix: " trimmed"), from = a, end = b
        Task.detached { let ok = m.trim(to: to, from: from, to: end); await MainActor.run { busy = false; if ok { store.refresh(); dismiss() } else { dismiss(); store.problem = "The copy couldn't be saved. Check that this device has room." } } }
    }
}

struct TrimBar: View {
    let length: Double; @Binding var a: Double; @Binding var b: Double; let snap: (Double) -> Double, seek: (Double) -> Void
    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width - 40), x = { (t: Double) in CGFloat(t / max(0.001, length)) * w + 20 }, t = { (p: CGFloat) in Double(max(0, min(w, p - 20)) / w) * length }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary); Rectangle().fill(Brand.red.opacity(0.22)).frame(width: max(2, x(b) - x(a))).offset(x: x(a))
                handle.offset(x: x(a) - 20).gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("bar")).onChanged { let v = snap(t($0.location.x)); if v < b - 0.2 { a = v; seek(v) } }).accessibilityLabel("Start").accessibilityIdentifier("from")
                handle.offset(x: x(b)).gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("bar")).onChanged { let v = t($0.location.x); if v > a + 0.2 { b = v; seek(v) } }).accessibilityLabel("End").accessibilityIdentifier("to")
            }.coordinateSpace(name: "bar")
        }
    }
    private var handle: some View { RoundedRectangle(cornerRadius: 6).fill(Brand.red).frame(width: 20).overlay(Capsule().fill(.white).frame(width: 3, height: 18)).contentShape(Rectangle().inset(by: -10)) }
}
