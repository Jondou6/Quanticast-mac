import AppKit
import AVFoundation
import QuantiCore
import ScreenCaptureKit

/// Screens, windows and microphones to choose from.
enum Sources {
    struct Item: Identifiable, Hashable { let id: String, name: String }
    private(set) static var ownApp: SCRunningApplication?
    private(set) static var content: SCShareableContent?

    static func refresh() async throws -> [Item] {
        let c = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        content = c; ownApp = c.applications.first { $0.processID == ProcessInfo.processInfo.processIdentifier }
        var out = c.displays.enumerated().map { i, _ in Item(id: "display:\(i)", name: c.displays.count == 1 ? "Whole screen" : "Screen \(i + 1)") }
        out.append(Item(id: "area", name: "Choose an area…"))
        var seen = Set<String>()
        for w in windows(c) { if let a = w.owningApplication, seen.insert(a.bundleIdentifier).inserted { out.append(Item(id: "app:\(a.bundleIdentifier)", name: a.applicationName)) } }
        return out
    }

    private static func windows(_ c: SCShareableContent) -> [SCWindow] {
        c.windows.filter { w in
            guard let a = w.owningApplication, w.windowLayer == 0, !(w.title ?? "").isEmpty else { return false }
            return a.processID != ProcessInfo.processInfo.processIdentifier && !a.bundleIdentifier.isEmpty && w.frame.width > 200 && w.frame.height > 150
        }
    }

    /// The app's largest window stands for the app: in a call, that's the meeting.
    static func window(_ bundle: String) -> SCWindow? {
        content.flatMap { windows($0).filter { $0.owningApplication?.bundleIdentifier == bundle }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height } }
    }
    static func display(_ i: Int) -> SCDisplay? { content.flatMap { $0.displays.indices.contains(i) ? $0.displays[i] : $0.displays.first } }
    static func display(containing r: CGRect) -> SCDisplay? { content?.displays.first { $0.frame.contains(CGPoint(x: r.midX, y: r.midY)) } ?? content?.displays.first }
    static func display(id: CGDirectDisplayID) -> SCDisplay? { content?.displays.first { $0.displayID == id } }

    static func microphones() -> [AVCaptureDevice] { AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified).devices }
    /// The chosen microphone, or the Mac's default when none is chosen or it's unplugged.
    static func microphone(_ id: String?) -> AVCaptureDevice? { id.flatMap { AVCaptureDevice(uniqueID: $0) }.flatMap { $0.isConnected ? $0 : nil } ?? AVCaptureDevice.default(for: .audio) }
}
