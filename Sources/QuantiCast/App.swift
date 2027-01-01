import AppKit
import SafariServices
import SwiftUI

@main
struct QuantiCastApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @StateObject private var model = AppModel.shared
    var body: some Scene {
        Window("QuantiClip", id: "main") { MainView().environmentObject(model).onOpenURL { _ in model.tab = .record; NSApp.activate(ignoringOtherApps: true) } }
            .windowResizability(.contentSize)
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button(model.phase == .idle ? "Start Recording" : "Stop Recording") { model.toggle() }.keyboardShortcut("r")
                    Button(model.live.paused ? "Resume" : "Pause") { model.pause() }.keyboardShortcut("p").disabled(model.phase != .recording)
                    Divider()
                    Button("Take a Screenshot") { model.snap() }.keyboardShortcut("s", modifiers: [.command, .shift])
                    Button(model.guiding ? "Finish the Guide" : "Start a Guide") { model.guideKey() }.keyboardShortcut("g", modifiers: [.command, .shift]).disabled(model.phase != .idle)
                    Divider()
                    Button("Trim a Video…") { model.chooseAndTrim() }.keyboardShortcut("t").disabled(model.phase != .idle)
                }
                CommandGroup(after: .appSettings) { Button("Safari Extension…") { SFSafariApplication.showPreferencesForExtension(withIdentifier: "com.quantisheet.quanticast.safari") { e in if e != nil { DispatchQueue.main.async { model.problem = .init(title: "Safari can't see the extension yet", detail: "Move QuantiClip to Applications and open it once from there. If it still doesn't show, this copy isn't signed: in Safari's Develop menu, allow unsigned extensions.", opensPrivacy: false) } } } } }
            }
            .handlesExternalEvents(matching: ["*"])
        WindowGroup("Trim", id: "trim", for: URL.self) { $u in if let u { TrimView(url: u).environmentObject(model) } }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) { if let i = CommandLine.arguments.firstIndex(of: "--samples"), CommandLine.arguments.count > i + 1 { Samples.make(URL(fileURLWithPath: CommandLine.arguments[i + 1])) }
        if let i = CommandLine.arguments.firstIndex(of: "--store-pictures"), CommandLine.arguments.count > i + 1 { Samples.storePictures(URL(fileURLWithPath: CommandLine.arguments[i + 1])) } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { AppModel.shared.phase == .idle && !AppModel.shared.guiding }
    /// Quitting while recording saves first.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if AppModel.shared.guiding { AppModel.shared.finishGuide(); return .terminateCancel } // show what was captured instead of losing it
        guard Document.closeAll() else { return .terminateCancel }
        guard AppModel.shared.phase != .idle else { return .terminateNow }
        Task { @MainActor in await AppModel.shared.stop(); NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
