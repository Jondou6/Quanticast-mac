import QuantiCore
import SwiftUI

enum Brand {
    static let red = Color(red: 0.839, green: 0.188, blue: 0.165) // QuantiSheet's red
    static let card = Color(nsColor: .quaternaryLabelColor).opacity(0.35)
}

struct Pill: ButtonStyle {
    var primary = false, bar = false // bar: beside other buttons, all the same height
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        c.label.fontWeight(.semibold).lineLimit(1).padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: primary && !bar ? 44 : 32)
            .foregroundStyle(primary ? Color.white : Color.primary).background(Capsule(style: .circular).fill(primary ? AnyShapeStyle(Brand.red.gradient) : AnyShapeStyle(Brand.card)))
            .brightness(c.isPressed ? -0.08 : 0).opacity(enabled ? 1 : 0.45).contentShape(Capsule())
    }
}

struct Meter: View {
    let level: Float
    var body: some View {
        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(Brand.card); Capsule().fill(level > 0.97 ? Brand.red : .green).frame(width: g.size.width * CGFloat(level)) } }.frame(height: 5).accessibilityHidden(true)
    }
}

struct MainView: View {
    @EnvironmentObject private var m: AppModel
    @Environment(\.openWindow) private var openWindow
    private var idle: Bool { m.phase == .idle }
    private var recording: Bool { m.phase == .recording }

    var body: some View {
        VStack(spacing: 16) {
            Picker("View", selection: $m.tab) { ForEach(AppModel.Tab.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).labelsHidden().frame(width: 260).disabled(m.guiding)
            switch m.tab { case .record: record; case .snap: snap; case .guide: guide }
        }
        .padding(20).frame(width: 440).tint(Brand.red)
        .background(LinearGradient(colors: [Brand.red.opacity(0.06), .clear], startPoint: .top, endPoint: .center).ignoresSafeArea())
        .background(WindowFinder { m.mainWindow = $0 })
        .task { await m.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await m.refresh() } }
        .onChange(of: m.trimRequest) { _, u in if let u { openWindow(id: "trim", value: u); m.trimRequest = nil } }
        .alert(m.problem?.title ?? "", isPresented: Binding(get: { m.problem != nil }, set: { if !$0 { m.problem = nil } }), presenting: m.problem) { p in
            if p.opensPrivacy { Button("Open System Settings") { m.openPrivacy() }; Button("Not Now", role: .cancel) {} } else { Button("OK") {} }
        } message: { Text($0.detail) }
    }

    @ViewBuilder private var record: some View {
            VStack(spacing: 4) {
                Text(idle ? m.headline : Plan.clock(m.live.elapsed)).font(.system(size: idle ? 24 : 46, weight: .semibold)).monospacedDigit().frame(height: 54)
                Text(m.status).font(.system(size: 13)).foregroundStyle(recording && !m.live.paused ? Brand.red : .secondary).lineLimit(1).truncationMode(.middle)
            }
            HStack(spacing: 12) {
                switch m.phase {
                case .idle: Button("Record") { m.toggle() }.buttonStyle(Pill(primary: true)).frame(width: 200)
                case .counting: Button("Cancel") { m.toggle() }.buttonStyle(Pill()).frame(width: 200)
                case .recording: Button("Stop") { m.toggle() }.buttonStyle(Pill(primary: true)); Button(m.live.paused ? "Resume" : "Pause") { m.pause() }.buttonStyle(Pill())
                case .starting, .saving: ProgressView().controlSize(.small).frame(height: 44)
                }
            }.font(.system(size: 15)).frame(height: 44).padding(.horizontal, 40)
            card {
                row("Use for") { Picker("Use for", selection: $m.mode) { ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) } }.pickerStyle(.segmented).frame(width: 180, alignment: .trailing) }
                Divider()
                row("Record") { Picker("Record", selection: $m.settings.source) { ForEach(m.sources) { Text($0.name).tag($0.id) } }.frame(maxWidth: 240, alignment: .trailing) }
                Divider()
                row("Quality") { Text(m.sizeNote).font(.system(size: 12)).foregroundStyle(.secondary); Picker("Quality", selection: $m.settings.quality) { ForEach(Quality.allCases, id: \.self) { Text($0.name) } }.frame(width: 130, alignment: .trailing) }
                Divider()
                row("Smoothness") { Picker("Smoothness", selection: $m.settings.fps) { ForEach([15, 30, 60], id: \.self) { Text("\($0) frames per second") } }.frame(width: 190, alignment: .trailing) }
            }.disabled(!idle)
            card {
                row("Computer sound") { if recording && m.settings.sound { Meter(level: m.live.sound).frame(width: 150) }; toggle("Computer sound", $m.settings.sound) }
                Divider()
                row("Microphone") {
                    if recording && m.settings.mic { Meter(level: m.live.mic).frame(width: 150) }
                    else if m.settings.mic { Picker("Microphone", selection: $m.micID) { Text("Default").tag(""); ForEach(m.mics, id: \.uniqueID) { Text($0.localizedName).tag($0.uniqueID) } }.frame(maxWidth: 190, alignment: .trailing).disabled(!idle) }
                    toggle("Microphone", $m.settings.mic)
                }
                Divider()
                row("Show pointer") { toggle("Show pointer", $m.settings.pointer) }
                if #available(macOS 15.0, *) { Divider(); row("Highlight clicks") { toggle("Highlight clicks", $m.settings.clicks) } }
                Divider()
                row("Count down from 3") { toggle("Count down from 3", $m.settings.countdown) }
            }
            HStack(spacing: 8) {
                if m.last != nil { Button("Play") { m.play() }.disabled(!idle) }
                Button(m.last == nil ? "Trim a video…" : "Trim") { m.trimLast() }.disabled(!idle)
                Button(m.last == nil ? "Open folder" : "Show in Finder") { m.reveal() }
                Button("Save to…") { m.chooseFolder() }.disabled(!idle)
            }.buttonStyle(Pill()).font(.system(size: 12.5))
            Text("Control-Shift-R starts and stops, Control-Shift-P pauses, from any app.").font(.system(size: 11.5)).foregroundStyle(.secondary)
    }
    private func intro(_ symbol: String, _ title: String, _ about: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 40, weight: .light)).foregroundStyle(Brand.red).frame(height: 56); Text(title).font(.system(size: 24, weight: .semibold))
            Text(about).font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 24)
    }
    @ViewBuilder private var snap: some View {
        intro("camera.viewfinder", "Take a screenshot", "Click a window or drag over an area. Then add arrows, boxes, text and numbers, or blur anything private.")
        Button("Take Screenshot") { m.snap() }.buttonStyle(Pill(primary: true)).font(.system(size: 15)).frame(width: 200)
        folderRow; Text("Control-Shift-S takes one from any app.").font(.system(size: 11.5)).foregroundStyle(.secondary)
    }
    @ViewBuilder private var guide: some View {
        intro("list.number", "Make a step-by-step guide", AppModel.sandboxed ? "Click through a task once. Every click becomes a numbered step with a picture. Type what each step should say, then save as a PDF, Word file or web page. Typing is never recorded." : "Click through a task once. Every click becomes a numbered step with a picture, ready to edit and save as a PDF, Word file or web page. Typing is never recorded.")
        Button(m.guiding ? "Finish Guide" : "Start Guide") { m.guideKey() }.buttonStyle(Pill(primary: true)).font(.system(size: 15)).frame(width: 200).disabled(!idle)
        folderRow; Text("Control-Shift-G starts and finishes, from any app.").font(.system(size: 11.5)).foregroundStyle(.secondary)
    }
    private var folderRow: some View {
        HStack(spacing: 8) { Button("Open folder") { m.openFolder() }; Button("Save to…") { m.chooseFolder() }.disabled(!idle) }.buttonStyle(Pill()).font(.system(size: 12.5)).frame(width: 240)
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View { VStack(spacing: 0, content: c).padding(.horizontal, 14).background(RoundedRectangle(cornerRadius: 16).fill(Brand.card)) }
    private func row<C: View>(_ t: String, @ViewBuilder _ c: () -> C) -> some View { HStack(spacing: 8) { Text(t).fixedSize(); Spacer(minLength: 8); c() }.labelsHidden().font(.system(size: 13)).frame(height: 38) }
    private func toggle(_ t: String, _ b: Binding<Bool>) -> some View { Toggle(t, isOn: b).toggleStyle(.switch).tint(.green).disabled(!idle) }
}

struct WindowFinder: NSViewRepresentable {
    let found: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView { let v = NSView(); DispatchQueue.main.async { found(v.window) }; return v }
    func updateNSView(_ v: NSView, context: Context) {}
}
