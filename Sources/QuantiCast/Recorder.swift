import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import QuantiCore
import ScreenCaptureKit
import UniformTypeIdentifiers

/// What to record.
enum Target {
    case display(SCDisplay)
    case area(SCDisplay, CGRect) // points, from the top left of the display
    case window(SCWindow, on: SCDisplay)
    var display: SCDisplay { switch self { case .display(let d), .area(let d, _), .window(_, let d): return d } }
}

struct RecordOptions {
    var target: Target, settings: ModeSettings, micID: String?
    var folder: URL, name: String
}

struct RecorderError: LocalizedError {
    let title: String, detail: String
    var errorDescription: String? { title }
}

/// Records to a file that stays playable if the app or the Mac stops suddenly. It becomes an ordinary MP4 at the end.
/// Everything below runs on `q`, apart from the calls marked "any thread".
final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate, AVCaptureAudioDataOutputSampleBufferDelegate, AVAssetWriterDelegate {
    struct State { var elapsed = 0.0, paused = false, sound: Float = 0, mic: Float = 0, micMissing = false, micHeard = false, windowLost = false }
    enum Source { static let sound = 0, mic = 1 }

    /// Called on the main thread when recording ends by itself (disk full, capture stopped).
    var onStopped: ((RecorderError) -> Void)?

    private let q = DispatchQueue(label: "quanticast.recorder", qos: .userInitiated)
    private let host = CMClockGetHostTimeClock()
    /// ScreenCaptureKit keeps `backgroundColor` unowned, so this color has to stay alive for the stream.
    private static let streamBackground = CGColor(srgbRed: 0.11, green: 0.11, blue: 0.11, alpha: 1)
    private var options: RecordOptions!
    private var picture: SCStream?, sound: SCStream?, mic: AVCaptureSession?, micDevice: String?
    private var writer: AVAssetWriter?, video: AVAssetWriterInput?, adaptor: AVAssetWriterInputPixelBufferAdaptor?, audio: AVAssetWriterInput?
    private var file: FileHandle?, writeFailed = false
    private(set) var url: URL?
    private var mixer = Mixer(sources: 2), audioFormat: CMAudioFormatDescription?
    private var latest: CVPixelBuffer?, timer: DispatchSourceTimer?, nextFrame: Int64 = 0
    private var start = 0.0, pausedAt: Double?, pausedTotal = 0.0, running = false, ticks = 0
    private var micMissing = false, micHeard = false, windowLost = false, windowApp: pid_t = 0, searching = false
    private var activity: NSObjectProtocol?

    private func now() -> Double { CMClockGetTime(host).seconds }
    private var elapsed: Double { running ? (pausedAt ?? now()) - start - pausedTotal : 0 }

    // MARK: control (any thread)

    func state() -> State {
        q.sync { State(elapsed: elapsed, paused: pausedAt != nil, sound: mixer.takePeak(Source.sound), mic: mixer.takePeak(Source.mic), micMissing: micMissing, micHeard: micHeard, windowLost: windowLost) }
    }

    func setPaused(_ p: Bool) {
        q.async { [self] in
            guard running, p != (pausedAt != nil) else { return }
            if p { pausedAt = now() } else { pausedTotal += now() - pausedAt!; pausedAt = nil }
            mixer.restart(Source.sound); mixer.restart(Source.mic)
        }
    }

    func begin(_ o: RecordOptions) async throws {
        let (filter, pixels, crop) = Recorder.filter(for: o.target), size = Plan.encodedSize(pixels.w, pixels.h)
        try q.sync { try openFile(o, size.w, size.h) }
        do {
            let c = SCStreamConfiguration()
            c.width = size.w; c.height = size.h; c.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(o.settings.fps)); c.queueDepth = 6
            c.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange; c.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2
            c.showsCursor = o.settings.pointer; c.scalesToFit = true
            c.backgroundColor = Self.streamBackground // only seen if a recorded window changes shape
            if let crop { c.sourceRect = crop }
            if #available(macOS 15.0, *) { c.showMouseClicks = o.settings.clicks }
            let p = SCStream(filter: filter, configuration: c, delegate: self)
            try p.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
            // Sound comes from the whole Mac through a stream of its own, so it carries on if the recorded window closes.
            var s: SCStream?
            if o.settings.sound {
                let a = SCStreamConfiguration()
                a.capturesAudio = true; a.sampleRate = Mixer.rate; a.channelCount = 2; a.excludesCurrentProcessAudio = true
                a.width = 2; a.height = 2; a.minimumFrameInterval = CMTime(value: 1, timescale: 1)
                let t = SCStream(filter: SCContentFilter(display: o.target.display, excludingApplications: [], exceptingWindows: []), configuration: a, delegate: self)
                try t.addStreamOutput(self, type: .audio, sampleHandlerQueue: q); s = t
            }
            q.sync { picture = p; sound = s; if case .window(let w, _) = o.target { windowApp = w.owningApplication?.processID ?? 0 } }
            if let s { try await s.startCapture() }
            try await p.startCapture()
            if o.settings.mic { q.sync { openMic() } }
            for _ in 0..<150 where q.sync(execute: { latest == nil }) { try await Task.sleep(nanoseconds: 20_000_000) } // the first picture
            guard q.sync(execute: { latest != nil }) else { throw RecorderError(title: "No picture arrived", detail: "macOS didn't send any frames for this choice. Try recording the whole screen.") }
            q.sync { go() }
        } catch {
            await closeStreams(); q.sync { abandon() }
            if let e = error as? RecorderError { throw e }
            throw Recorder.explain(error)
        }
    }

    /// Stops, saves and returns the finished file.
    func end() async throws -> URL {
        let stopAt: Double = q.sync { let e = elapsed; timer?.cancel(); timer = nil; return e }
        await closeStreams()
        let (w, u): (AVAssetWriter?, URL?) = q.sync {
            flushSound(to: stopAt, wait: true); running = false
            video?.markAsFinished(); audio?.markAsFinished(); return (writer, url)
        }
        guard let w, let u else { throw RecorderError(title: "Nothing was recorded", detail: "") }
        if w.status == .writing { await w.finishWriting() }
        let failed: Bool = q.sync { // the last pieces are delivered before finishWriting returns
            try? file?.close(); file = nil; writer = nil; video = nil; audio = nil; adaptor = nil; latest = nil; url = nil
            if let a = activity { ProcessInfo.processInfo.endActivity(a); activity = nil }
            return writeFailed || w.status == .failed
        }
        let r = Movie.finish(u)
        if r == .nothingRecorded || (r == .notUnderstood && failed) { throw RecorderError(title: "Nothing was recorded", detail: w.error?.localizedDescription ?? "The video encoder stopped.") }
        UserDefaults.standard.removeObject(forKey: "Unfinished")
        return u
    }

    // MARK: setting up

    /// The filter, the size in pixels, and for an area the part of the display to keep.
    static func filter(for t: Target) -> (SCContentFilter, (w: Int, h: Int), CGRect?) {
        switch t {
        case .display(let d), .area(let d, _):
            let f = SCContentFilter(display: d, excludingApplications: Sources.ownApp.map { [$0] } ?? [], exceptingWindows: []), k = CGFloat(f.pointPixelScale)
            if case .area(_, let r) = t { return (f, (Int(r.width * k), Int(r.height * k)), r) }
            return (f, (Int(f.contentRect.width * k), Int(f.contentRect.height * k)), nil)
        case .window(let w, _):
            let f = SCContentFilter(desktopIndependentWindow: w), k = CGFloat(f.pointPixelScale)
            return (f, (max(256, Int(f.contentRect.width * k)), max(144, Int(f.contentRect.height * k))), nil)
        }
    }

    private func openFile(_ o: RecordOptions, _ w: Int, _ h: Int) throws {
        options = o; mixer = Mixer(sources: 2); latest = nil; nextFrame = 0; pausedAt = nil; pausedTotal = 0; running = false; ticks = 0
        micMissing = false; micHeard = false; windowLost = false; writeFailed = false; searching = false
        do { let (u, f) = try Files.create(in: o.folder, name: o.name, ext: "mp4"); url = u; file = f } catch {
            throw RecorderError(title: "A video can't be saved in this folder", detail: "\(o.folder.path)\n\nChoose another with Save to. (\(error.localizedDescription))")
        }
        let a = AVAssetWriter(contentType: .mpeg4Movie)
        a.outputFileTypeProfile = .mpeg4AppleHLS // delivered in pieces; each is written to disk as soon as it's complete
        a.preferredOutputSegmentInterval = CMTime(value: 2, timescale: 1); a.initialSegmentStartTime = .zero; a.delegate = self
        let s = o.settings
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Plan.videoBitsPerSecond(w, h, fps: s.fps, quality: s.quality), AVVideoExpectedSourceFrameRateKey: s.fps,
                AVVideoMaxKeyFrameIntervalDurationKey: 2, AVVideoAllowFrameReorderingKey: false, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel] as [String: Any],
        ])
        v.expectsMediaDataInRealTime = true; a.add(v); video = v
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: nil)
        audio = nil
        if s.sound || s.mic {
            let i = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Mixer.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: Plan.audioBitsPerSecond(s.quality)])
            i.expectsMediaDataInRealTime = true; a.add(i); audio = i
            var d = AudioStreamBasicDescription(mSampleRate: Double(Mixer.rate), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
                                                mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &d, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &audioFormat)
        }
        guard a.startWriting() else {
            abandon(); throw RecorderError(title: "The Mac couldn't start its video encoder", detail: "The save folder is fine. Restarting the Mac often helps. (\(a.error?.localizedDescription ?? "no reason given"))")
        }
        a.startSession(atSourceTime: .zero); writer = a
    }

    private func go() {
        start = now(); running = true
        UserDefaults.standard.set(url?.path, forKey: "Unfinished")
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Recording the screen")
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: q)
        t.schedule(deadline: .now(), repeating: 1 / Double(options.settings.fps), leeway: .milliseconds(1)); t.setEventHandler { [weak self] in self?.tick() }; t.resume(); timer = t
    }

    /// Drops everything after a failed start, including the empty file made for it.
    private func abandon() {
        timer?.cancel(); timer = nil; running = false
        if writer?.status == .writing { writer?.cancelWriting() }
        writer = nil; video = nil; audio = nil; adaptor = nil; latest = nil; try? file?.close(); file = nil
        if let u = url { try? FileManager.default.removeItem(at: u) }; url = nil
    }

    private func closeStreams() async {
        let (p, s, m): (SCStream?, SCStream?, AVCaptureSession?) = q.sync { let r = (picture, sound, mic); picture = nil; sound = nil; mic = nil; return r }
        try? await p?.stopCapture(); try? await s?.stopCapture(); m?.stopRunning()
    }

    static func explain(_ e: Error) -> RecorderError {
        let n = e as NSError
        if n.domain == SCStreamErrorDomain && n.code == SCStreamError.Code.userDeclined.rawValue {
            return RecorderError(title: "QuantiClip isn't allowed to record the screen", detail: "Open System Settings, Privacy & Security, Screen & System Audio Recording, turn QuantiClip on, then open it again.")
        }
        return RecorderError(title: "Recording couldn't start", detail: "\(e.localizedDescription) (\(n.domain) \(n.code))")
    }

    // MARK: while recording

    private func tick() {
        guard running, pausedAt == nil, let w = writer, let v = video, let a = adaptor else { return }
        let fps = Int64(options.settings.fps), t = elapsed, frame = nextFrame == 0 ? 0 : max(nextFrame, Int64(t * Double(fps))) // the first picture is shown from the start, however late it was written
        if w.status == .failed || writeFailed { return stopped(RecorderError(title: "The recording stopped early", detail: w.error?.localizedDescription ?? "The disk couldn't be written to.")) }
        // The newest picture is written at a steady rate, also when nothing on screen changes. If the encoder is busy, a frame is skipped.
        if Double(frame) / Double(fps) <= t + 0.002, v.isReadyForMoreMediaData, let b = latest, a.append(b, withPresentationTime: CMTime(value: frame, timescale: CMTimeScale(fps))) { nextFrame = frame + 1 }
        flushSound(to: t - 0.25, wait: false) // a little behind, so late packets still fit
        ticks += 1
        if ticks % (Int(fps) * 2) == 0 { everyTwoSeconds() }
    }

    private func everyTwoSeconds() {
        if let u = url, let n = try? u.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, n > 0, n < 300 << 20 {
            return stopped(RecorderError(title: "Your disk is almost full", detail: "The recording was stopped and saved. Free up some space before you record again."))
        }
        if options.settings.mic && (mic == nil || micDevice != Sources.microphone(options.micID)?.uniqueID) { openMic() } // unplugged, or the default changed
        if windowLost { findWindow() }
    }

    private func flushSound(to seconds: Double, wait: Bool) {
        guard let i = audio, let f = audioFormat else { return }
        let limit = Int64(max(0, seconds) * Double(Mixer.rate)); var tries = 0
        while mixer.flushed < limit {
            if !i.isReadyForMoreMediaData { if !wait || tries > 200 || writer?.status != .writing { return }; tries += 1; usleep(5000); continue }
            guard let c = mixer.take(upTo: limit), let b = Recorder.buffer(c.samples, at: c.start, f) else { return }
            i.append(b)
        }
    }

    private static func buffer(_ s: [Float], at: Int64, _ f: CMAudioFormatDescription) -> CMSampleBuffer? {
        let bytes = s.count * 4; var block: CMBlockBuffer?, out: CMSampleBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == 0, let block else { return nil }
        guard s.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }) == 0 else { return nil }
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: f, sampleCount: s.count / 2, presentationTimeStamp: CMTime(value: at, timescale: CMTimeScale(Mixer.rate)), packetDescriptions: nil, sampleBufferOut: &out) == 0 else { return nil }
        return out
    }

    private func stopped(_ e: RecorderError) {
        guard timer != nil else { return }
        timer?.cancel(); timer = nil
        DispatchQueue.main.async { [weak self] in self?.onStopped?(e) }
    }

    // MARK: what arrives

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sb.isValid else { return }
        if type == .audio { if stream === sound { place(sb, Source.sound, at: sb.presentationTimeStamp.seconds) }; return }
        guard type == .screen, stream === picture, let b = sb.imageBuffer, let a = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let n = a.first?[.status] as? Int, SCFrameStatus(rawValue: n) == .complete else { return }
        latest = b; windowLost = false
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let m = mic, output === m.outputs.first else { return }
        var t = sb.presentationTimeStamp
        if let c = m.synchronizationClock { t = CMSyncConvertTime(t, from: c, to: host) }
        place(sb, Source.mic, at: t.seconds)
    }

    private func place(_ sb: CMSampleBuffer, _ source: Int, at t: Double) {
        guard running, pausedAt == nil else { return }
        let n = sb.numSamples, at = Int64((t - start - pausedTotal) * Double(Mixer.rate))
        try? sb.withAudioBufferList { list, _ in
            guard n > 0, let l = list.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
            let ch = Int(list[0].mNumberChannels)
            if list.count > 1, let r = list[1].mData?.assumingMemoryBound(to: Float.self) { mixer.add(source, at: at, left: l, right: r, stride: 1, count: n) }
            else { mixer.add(source, at: at, left: l, right: ch > 1 ? l + 1 : l, stride: max(1, ch), count: n) }
            if source == Source.mic && !micHeard { for i in stride(from: 0, to: n * max(1, ch), by: 4) where abs(l[i]) > 0.003 { micHeard = true; break } }
        }
    }

    private func openMic() {
        mic?.stopRunning(); mic = nil; mixer.restart(Source.mic)
        guard let d = Sources.microphone(options.micID), let i = try? AVCaptureDeviceInput(device: d) else { micMissing = true; micDevice = nil; return }
        let s = AVCaptureSession(), o = AVCaptureAudioDataOutput()
        o.audioSettings = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Mixer.rate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false]
        guard s.canAddInput(i), s.canAddOutput(o) else { micMissing = true; micDevice = nil; return }
        s.addInput(i); s.addOutput(o); o.setSampleBufferDelegate(self, queue: q)
        mic = s; micDevice = d.uniqueID; micMissing = false
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() } // can take a moment
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        q.async { [self] in
            if stream === sound { sound = nil; return }
            guard stream === picture else { return }
            picture = nil
            // Meeting apps swap windows (lobby, call). Keep the sound, hold the last picture, and look for the app's next window.
            if windowApp != 0 && (error as NSError).code != SCStreamError.Code.userStopped.rawValue { windowLost = true; findWindow() } else { stopped(RecorderError(title: "macOS stopped the recording", detail: error.localizedDescription)) }
        }
    }

    private func findWindow() {
        guard picture == nil, !searching, running, let v = adaptor, let first = latest else { return }
        _ = v; searching = true; let w = CVPixelBufferGetWidth(first), h = CVPixelBufferGetHeight(first), app = windowApp, s = options.settings
        Task { [self] in
            var found: SCStream?
            if let c = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
               let n = c.windows.filter({ $0.owningApplication?.processID == app && $0.windowLayer == 0 && $0.frame.width > 200 && $0.frame.height > 150 }).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) {
                let k = SCStreamConfiguration()
                k.width = w; k.height = h; k.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(s.fps)); k.queueDepth = 6; k.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                k.colorMatrix = CGDisplayStream.yCbCrMatrix_ITU_R_709_2; k.showsCursor = s.pointer; k.scalesToFit = true; k.backgroundColor = Self.streamBackground
                let p = SCStream(filter: SCContentFilter(desktopIndependentWindow: n), configuration: k, delegate: self)
                if (try? p.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)) != nil { q.sync { picture = p }; if (try? await p.startCapture()) != nil { found = p } else { q.sync { picture = nil } } }
            }
            let late = q.sync { () -> SCStream? in searching = false; return running ? nil : found }
            try? await late?.stopCapture()
        }
    }

    // MARK: pieces of the file

    func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData data: Data, segmentType: AVAssetSegmentType) {
        do { try file?.write(contentsOf: data); try file?.synchronize() } catch { writeFailed = true }
    }
}
