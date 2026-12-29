import AVKit
import QuantiCore
import SwiftUI

/// Choose the part to keep and save it as a copy, without losing quality.
struct TrimView: View {
    let url: URL
    @EnvironmentObject private var model: AppModel
    @State private var movie: Movie?
    @State private var player = AVPlayer()
    @State private var a = 0.0
    @State private var b = 0.0
    @State private var note = "Saves a copy. The original isn't changed."
    @State private var saving = false
    @State private var unreadable = false
    @State private var saved: URL?
    private var length: Double { movie?.length ?? 0 }

    var body: some View {
        VStack(spacing: 14) {
            VideoPlayer(player: player).clipShape(RoundedRectangle(cornerRadius: 12)).frame(minWidth: 560, minHeight: 320)
            if unreadable { Text("This video can't be trimmed. Choose an MP4 recorded with QuantiClip.").foregroundStyle(.secondary) } else {
                TrimBar(length: length, a: $a, b: $b, snap: { movie?.snap($0) ?? $0 }, seek: seek).frame(height: 36)
                Text("Keep \(time(a)) to \(time(b))  ·  \(time(b - a)) long").fontWeight(.semibold).monospacedDigit()
                HStack(spacing: 8) {
                    Button("Start here") { let t = movie?.snap(now) ?? 0; if t < b - 0.2 { a = t; seek(t); note = "A cut starts on the nearest full picture, about every 2 seconds." } else { note = "The start has to come before the end." } }
                    Button("End here") { if now > a + 0.2 { b = min(now, length) } else { note = "The end has to come after the start." } }
                }.buttonStyle(Pill()).frame(width: 260)
                HStack {
                    Text(note).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle); Spacer()
                    if let s = saved { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([s]) }.buttonStyle(Pill()).frame(width: 140) }
                    Button(saving ? "Saving…" : "Save copy", action: save).buttonStyle(Pill(primary: true, bar: true)).frame(width: 140).disabled(saving || b - a < 0.2 || (a < 0.01 && b > length - 0.01))
                }
            }
        }
        .padding(20).tint(Brand.red)
        .onAppear { movie = Movie(url); unreadable = movie == nil; b = length; player.replaceCurrentItem(with: AVPlayerItem(url: url)) }
        .onDisappear { player.pause() }
    }
    private var now: Double { player.currentTime().seconds }
    private func seek(_ t: Double) { player.pause(); player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
    private func time(_ t: Double) -> String { String(format: "%d:%04.1f", Int(t) / 60, t - Double(Int(t) / 60 * 60)) }
    private func save() {
        guard let m = movie else { return }
        saving = true; let out = Files.free(beside: AppModel.sandboxed ? model.folder.appendingPathComponent(url.lastPathComponent) : url, suffix: " trimmed"), from = a, to = b // sandboxed: beside the original may not be writable, so the save folder
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = m.trim(to: out, from: from, to: to)
            DispatchQueue.main.async { saving = false; if ok { saved = out; note = "Saved \(out.lastPathComponent)"; model.trimmed(out) } else { note = "The copy couldn't be saved. Check that the disk has room." } }
        }
    }
}

private struct TrimBar: View {
    let length: Double; @Binding var a: Double; @Binding var b: Double; let snap: (Double) -> Double, seek: (Double) -> Void
    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width - 24), x = { (t: Double) in CGFloat(t / max(0.001, length)) * w + 12 }, t = { (p: CGFloat) in Double(max(0, min(w, p - 12)) / w) * length }
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(Brand.card)
                RoundedRectangle(cornerRadius: 5).fill(Brand.red.opacity(0.22)).frame(width: max(2, x(b) - x(a))).offset(x: x(a))
                handle.offset(x: x(a) - 12).gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("bar")).onChanged { let v = snap(t($0.location.x)); if v < b - 0.2 { a = v; seek(v) } }).accessibilityLabel("Start")
                handle.offset(x: x(b)).gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("bar")).onChanged { let v = t($0.location.x); if v > a + 0.2 { b = v; seek(v) } }).accessibilityLabel("End")
            }.coordinateSpace(name: "bar")
        }
    }
    private var handle: some View { RoundedRectangle(cornerRadius: 5).fill(Brand.red).frame(width: 12).overlay(Capsule().fill(.white).frame(width: 2, height: 12)) }
}
