import PhotosUI
import QuantiCore
import QuantiMarkup
import SwiftUI

/// Guides from screenshots: iOS doesn't let any app see taps in another one. Guides of websites come from the Safari extension.
struct GuideView: View {
    @EnvironmentObject private var store: Store
    @State private var picks: [PhotosPickerItem] = []
    @State private var editing: UUID?
    @State private var clearing = false
    @State private var making = false
    var body: some View {
        NavigationStack {
            List {
                if store.steps.isEmpty {
                    Section { VStack(spacing: 14) {
                        Image(systemName: "list.number").font(.system(size: 54, weight: .light)).foregroundStyle(Brand.red); Text("Make a step-by-step guide").font(.title2.weight(.semibold))
                        Text("Take a screenshot at each step of your task. Then choose them here, in order, tap each one where people should tap, and say what to do.").multilineTextAlignment(.center).foregroundStyle(.secondary); add("Choose screenshots").buttonStyle(Pill(primary: true))
                    }.frame(maxWidth: .infinity).padding(.vertical, 14) }
                    Section { Label { Text("For websites, the QuantiCast extension makes the steps by itself as you tap. Turn it on in Settings, Apps, Safari, Extensions.") } icon: { Image(systemName: "safari").foregroundStyle(Brand.red) }.font(.subheadline) }
                } else {
                    Section { TextField("Title", text: $store.title).font(.title2.weight(.bold)).accessibilityIdentifier("title") } footer: { Text("Tap a picture to mark the spot to tap. Hold a step and drag to move it.") }
                    ForEach(Array(store.steps.enumerated()), id: \.element.id) { i, s in
                        Section { VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(i + 1)").font(.subheadline.weight(.bold)).foregroundStyle(.white).frame(width: 28, height: 28).background(Circle().fill(Brand.red)); TextField("What should they do?", text: text(s.id), axis: .vertical).fontWeight(.semibold).accessibilityIdentifier("step\(i + 1)")
                                Menu { Button("Edit picture", systemImage: "pencil.tip.crop.circle") { editing = s.id }; Button("Move up", systemImage: "chevron.up") { move(i, -1) }.disabled(i == 0); Button("Move down", systemImage: "chevron.down") { move(i, 1) }.disabled(i == store.steps.count - 1); Button("Delete step", systemImage: "trash", role: .destructive) { store.steps.remove(at: i) } } label: { Image(systemName: "ellipsis.circle").font(.title3) }.accessibilityLabel("Step \(i + 1) options")
                            }
                            StepPicture(step: s) { p in if let k = index(s.id) { store.steps[k].x = p.x; store.steps[k].y = p.y } }
                        } }
                    }
                    Section { add("Add more screenshots"); Button("Start a new guide", role: .destructive) { clearing = true } }
                }
                if !store.inbox.isEmpty { Section("From Safari") { ForEach(store.inbox, id: \.self) { u in Button { store.sharing = .init(items: [u]) } label: { Label(u.lastPathComponent, systemImage: "doc") }.swipeActions { Button("Delete", role: .destructive) { store.delete(u) } } } } }
            }
            .navigationTitle("Guide").scrollDismissesKeyboard(.immediately).toolbar { if !store.steps.isEmpty { Menu("Save") { Button("PDF") { make(.pdf) }; Button("Word") { make(.word) }; Button("Web page") { make(.web) } }.disabled(making).accessibilityIdentifier("save") } }
            .confirmationDialog("Start a new guide?", isPresented: $clearing, titleVisibility: .visible) { Button("Delete This Guide", role: .destructive) { store.steps = []; store.title = ""; store.saveGuide() } } message: { Text("This one is removed from the app. Files you saved stay.") }
        }
        .onChange(of: picks) { _, p in guard !p.isEmpty else { return }; picks = []; Task { await load(p) } }
        .fullScreenCover(item: Binding(get: { editing.flatMap { id in index(id).flatMap { Markup.image(store.steps[$0].png) } }.map { Editable(image: $0) } }, set: { if $0 == nil { editing = nil } })) { e in
            EditorView(image: e.image) { out in if let id = editing, let k = index(id), let d = Markup.png(out) { if out.width != store.steps[k].width || out.height != store.steps[k].height { store.steps[k].x = nil; store.steps[k].y = nil }; store.steps[k].png = d; store.steps[k].width = out.width; store.steps[k].height = out.height } }.environmentObject(store)
        }
    }
    private enum Kind { case pdf, word, web }
    private func index(_ id: UUID) -> Int? { store.steps.firstIndex { $0.id == id } }
    private func text(_ id: UUID) -> Binding<String> { Binding(get: { index(id).map { store.steps[$0].text } ?? "" }, set: { v in if let k = index(id) { store.steps[k].text = v } }) }
    private func move(_ i: Int, _ d: Int) { withAnimation { store.steps.swapAt(i, i + d) } }
    private func add(_ t: String) -> some View { PhotosPicker(selection: $picks, maxSelectionCount: 60, selectionBehavior: .ordered, matching: .screenshots, preferredItemEncoding: .current) { Text(t) } }
    private func load(_ p: [PhotosPickerItem]) async {
        var missed = 0; for i in p { if let d = try? await i.loadTransferable(type: Data.self), let c = UIImage(data: d)?.upright, let png = Markup.png(c) { store.steps.append(.init(png: png, width: c.width, height: c.height)) } else { missed += 1 } }
        if missed > 0 { store.problem = missed == 1 ? "One picture couldn't be opened." : "\(missed) pictures couldn't be opened." }; store.saveGuide()
    }
    private func make(_ k: Kind) {
        making = true; let name = store.title.trimmingCharacters(in: .whitespacesAndNewlines), t = name.isEmpty ? "Untitled guide" : name, all = store.steps
        Task.detached(priority: .userInitiated) {
            let g = all.enumerated().map { i, s in GuideStep(text: s.text.isEmpty ? "Step \(i + 1)" : s.text, png: Self.ringed(s), width: s.width, height: s.height) }; let d: Data?, ext: String
            switch k { case .pdf: (d, ext) = (GuidePDF.make(t, g), "pdf"); case .word: (d, ext) = (GuideExport.docx(t, g), "docx"); case .web: (d, ext) = (GuideExport.html(t, g), "html") }
            await MainActor.run { making = false; if let d { store.share(d, GuideExport.fileName(t) + "." + ext) } else { store.problem = "The guide couldn't be made." } }
        }
    }
    private nonisolated static func ringed(_ s: Store.Step) -> Data { guard let x = s.x, let y = s.y, let i = Markup.image(s.png) else { return s.png }; return Markup.png(Markup.click(i, at: CGPoint(x: x * Double(i.width), y: y * Double(i.height)), unit: density(i))) ?? s.png }
}

private struct StepPicture: View {
    let step: Store.Step, tap: (CGPoint) -> Void
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                if let image { Image(uiImage: image).resizable() } else { Color.clear }
                if let x = step.x, let y = step.y { Circle().fill(.orange.opacity(0.25)).overlay(Circle().stroke(.orange, lineWidth: 3)).frame(width: 40, height: 40).position(x: x * g.size.width, y: y * g.size.height) }
            }.contentShape(Rectangle()).onTapGesture { p in tap(CGPoint(x: p.x / g.size.width, y: p.y / g.size.height)) }
        }
        .aspectRatio(CGFloat(step.width) / CGFloat(max(1, step.height)), contentMode: .fit).frame(maxHeight: 420).clipShape(RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary)).frame(maxWidth: .infinity)
        .accessibilityElement().accessibilityLabel(step.x == nil ? "Picture, no spot marked" : "Picture, spot marked").accessibilityAddTraits(.isImage).task(id: step.png) { let d = step.png; image = await Task.detached { UIImage(data: d)?.preparingThumbnail(of: CGSize(width: 900, height: 900 * CGFloat(step.height) / CGFloat(max(1, step.width)))) ?? UIImage(data: d) }.value }
    }
}
