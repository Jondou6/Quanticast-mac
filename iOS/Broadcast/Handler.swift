import QuantiCore
import QuantiPhone
import ReplayKit

/// iOS runs this while the screen is being recorded, also when QuantiCast itself is closed.
final class Handler: RPBroadcastSampleHandler {
    private var writer: PhoneWriter?, shared: UserDefaults?, samples = 0
    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        shared = UserDefaults(suiteName: "group.com.quantisheet.quanticast")
        guard let g = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.quantisheet.quanticast") else { return fail("QuantiCast can't reach its storage. Reinstalling the app usually helps.") }
        let d = g.appendingPathComponent("Recordings", isDirectory: true); try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let name = Files.stamp("Recording"); writer = PhoneWriter(folder: d, name: name); shared?.set(name + ".mp4", forKey: "live"); note("recording", nil)
    }
    override func processSampleBuffer(_ sb: CMSampleBuffer, with type: RPSampleBufferType) {
        guard let w = writer, sb.isValid else { return }
        autoreleasepool {
            switch type {
            case .video:
                guard let b = sb.imageBuffer else { return }
                let o = (CMGetAttachment(sb, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber).flatMap { CGImagePropertyOrientation(rawValue: $0.uint32Value) } ?? .up
                w.picture(b, at: sb.presentationTimeStamp.seconds, turned: o); samples += 1
                if samples % 150 == 0, let u = w.url, let n = try? u.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, n > 0, n < 300 << 20 { fail("This device is almost full, so recording stopped. Everything up to now was saved.") }
            case .audioApp: w.sound(sb, .apps)
            case .audioMic: w.sound(sb, .mic)
            @unknown default: break
            }
            if let e = w.failure { fail("The recording stopped early. Everything up to now was saved. (\(e.localizedDescription))") }
        }
    }
    override func broadcastFinished() { let w = writer; w?.finish(); writer = nil; shared?.removeObject(forKey: "live"); note(w?.url == nil ? "empty" : w?.failure == nil ? "saved" : "failed", w?.failure?.localizedDescription) }
    /// Tells the app how the last recording ended, so it can say so.
    private func note(_ state: String, _ why: String?) { shared?.set(["state": state, "why": why ?? "", "at": Date().timeIntervalSince1970], forKey: "last") }
    private func fail(_ why: String) { writer?.finish(); writer = nil; shared?.removeObject(forKey: "live"); note("failed", why); finishBroadcastWithError(NSError(domain: "QuantiCast", code: 1, userInfo: [NSLocalizedFailureReasonErrorKey: why, NSLocalizedDescriptionKey: why])) }
}
