import AppKit
import SwiftUI

@main
struct QuantiCastApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    var body: some Scene {
        Window("QuantiCast", id: "main") { MainView().environmentObject(model) }
            .windowResizability(.contentSize)
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button(model.phase == .idle ? "Start Recording" : "Stop Recording") { model.toggle() }.keyboardShortcut("r")
                    Button(model.live.paused ? "Resume" : "Pause") { model.pause() }.keyboardShortcut("p").disabled(model.phase != .recording)
                    Divider()
                    Button("Trim a Video…") { model.chooseAndTrim() }.keyboardShortcut("t").disabled(model.phase != .idle)
                }
            }
        WindowGroup("Trim", id: "trim", for: URL.self) { $u in if let u { TrimView(url: u).environmentObject(model) } }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { AppModel.shared.phase == .idle }
    /// Quitting while recording saves first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard AppModel.shared.phase != .idle else { return .terminateNow }
        Task { @MainActor in await AppModel.shared.stop(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
