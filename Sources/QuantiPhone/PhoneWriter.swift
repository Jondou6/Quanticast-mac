import AVFoundation
import QuantiCore

/// Writes what iOS sends during a broadcast: pictures, the sound of apps, and the microphone. Runs in a small helper that
/// iOS allows very little memory, so nothing is kept longer than a moment. Pieces go to disk every two seconds.
public final class PhoneWriter: NSObject, AVAssetWriterDelegate {
    public enum Sound: Int { case apps, mic }
    public private(set) var url: URL?, failure: Error?
    private let folder: URL, name: String, fps: Double
    private var file: FileHandle?, writer: AVAssetWriter?, video: AVAssetWriterInput?, audio: AVAssetWriterInput?, adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var start = 0.0, lastTime = -1.0, newest = 0.0, held: CVPixelBuffer?, mixer = Mixer(sources: 2), format: CMAudioFormatDescription?
    private var converters: [Sound: (from: AVAudioFormat, c: AVAudioConverter)] = [:]
    private static let mixed = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(Mixer.rate), channels: 2, interleaved: false)!

    public init(folder: URL, name: String, fps: Double = 30) { self.folder = folder; self.name = name; self.fps = fps }

    /// `turned` is how the device was held: iOS sends upright pictures and says which way they should be turned.
    public func picture(_ b: CVPixelBuffer, at t: Double, turned: CGImagePropertyOrientation = .up) {
        if writer == nil { guard failure == nil else { return }; do { try open(CVPixelBufferGetWidth(b), CVPixelBufferGetHeight(b), turned) } catch { failure = error; return }; start = t }
        let at = t - start; newest = max(newest, at); held = b
        guard at - lastTime >= 0.92 / fps, let v = video, v.isReadyForMoreMediaData, writer?.status == .writing else { return }
        if adaptor?.append(b, withPresentationTime: CMTime(seconds: at, preferredTimescale: 90_000)) == true { lastTime = at }
        flush(to: newest - 0.4, wait: false)
    }

    public func sound(_ sb: CMSampleBuffer, _ s: Sound) {
        guard writer != nil, sb.numSamples > 0, let d = sb.formatDescription, let f = AVAudioFormat(cmAudioFormatDescription: d) as AVAudioFormat? else { return }
        let n = AVAudioFrameCount(sb.numSamples), at = sb.presentationTimeStamp.seconds - start; newest = max(newest, at)
        guard let raw = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: n) else { return }; raw.frameLength = n
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sb, at: 0, frameCount: Int32(n), into: raw.mutableAudioBufferList) == noErr else { return }
        if converters[s]?.from != f { guard let c = AVAudioConverter(from: f, to: PhoneWriter.mixed) else { return }; c.primeMethod = .none; converters[s] = (f, c); mixer.restart(s.rawValue) }
        guard let c = converters[s]?.c, let out = AVAudioPCMBuffer(pcmFormat: PhoneWriter.mixed, frameCapacity: AVAudioFrameCount(Double(n) * PhoneWriter.mixed.sampleRate / f.sampleRate) + 64) else { return }
        var given = false; var e: NSError?; c.convert(to: out, error: &e) { _, st in if given { st.pointee = .noDataNow; return nil }; given = true; st.pointee = .haveData; return raw }
        guard e == nil, out.frameLength > 0, let ch = out.floatChannelData else { return }
        mixer.add(s.rawValue, at: Int64(at * Double(Mixer.rate)), left: ch[0], right: ch[1], stride: 1, count: Int(out.frameLength))
        flush(to: newest - 0.4, wait: false)
    }

    /// Ends the file. It still has to be turned into an ordinary MP4 with Movie.finish, which the app does.
    public func finish() {
        guard let w = writer else { return }
        if let b = held, newest - lastTime > 0.05, video?.isReadyForMoreMediaData == true { adaptor?.append(b, withPresentationTime: CMTime(seconds: newest, preferredTimescale: 90_000)) } // a still screen sends nothing
        held = nil; flush(to: newest, wait: true); video?.markAsFinished(); audio?.markAsFinished()
        if w.status == .writing { let s = DispatchSemaphore(value: 0); w.finishWriting { s.signal() }; _ = s.wait(timeout: .now() + 8) }
        if w.status == .failed { failure = w.error }; try? file?.close(); file = nil; writer = nil; video = nil; audio = nil; adaptor = nil
    }

    private func open(_ w: Int, _ h: Int, _ turned: CGImagePropertyOrientation) throws {
        let a = AVAssetWriter(contentType: .mpeg4Movie); a.outputFileTypeProfile = .mpeg4AppleHLS; a.preferredOutputSegmentInterval = CMTime(value: 2, timescale: 1); a.initialSegmentStartTime = .zero; a.delegate = self
        let W = w & ~1, H = h & ~1
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H, AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Plan.videoBitsPerSecond(W, H, fps: Int(fps), quality: .standard), AVVideoMaxKeyFrameIntervalDurationKey: 2, AVVideoAllowFrameReorderingKey: false, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel] as [String: Any]])
        v.expectsMediaDataInRealTime = true
        let angle: CGFloat = turned == .left || turned == .leftMirrored ? -.pi / 2 : turned == .right || turned == .rightMirrored ? .pi / 2 : turned == .down || turned == .downMirrored ? .pi : 0; v.transform = CGAffineTransform(rotationAngle: angle)
        let s = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: Mixer.rate, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128_000]); s.expectsMediaDataInRealTime = true
        a.add(v); a.add(s); adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: nil); video = v; audio = s
        var d = AudioStreamBasicDescription(mSampleRate: Double(Mixer.rate), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 8, mFramesPerPacket: 1, mBytesPerFrame: 8, mChannelsPerFrame: 2, mBitsPerChannel: 32, mReserved: 0)
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &d, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        let (u, f) = try Files.create(in: folder, name: name, ext: "mp4"); url = u; file = f
        guard a.startWriting() else { try? f.close(); try? FileManager.default.removeItem(at: u); url = nil; throw a.error ?? CocoaError(.fileWriteUnknown) }
        a.startSession(atSourceTime: .zero); writer = a
    }

    private func flush(to seconds: Double, wait: Bool) {
        guard let i = audio, let f = format else { return }; let limit = Int64(max(0, seconds) * Double(Mixer.rate)); var tries = 0
        while mixer.flushed < limit {
            if !i.isReadyForMoreMediaData { if !wait || tries > 200 || writer?.status != .writing { return }; tries += 1; usleep(5000); continue }
            guard let c = mixer.take(upTo: limit), let b = PhoneWriter.buffer(c.samples, at: c.start, f) else { return }; i.append(b)
        }
    }
    public static func buffer(_ s: [Float], at: Int64, _ f: CMAudioFormatDescription) -> CMSampleBuffer? {
        let bytes = s.count * 4; var block: CMBlockBuffer?, out: CMSampleBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == 0, let block, s.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }) == 0,
              CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: f, sampleCount: s.count / 2, presentationTimeStamp: CMTime(value: at, timescale: CMTimeScale(Mixer.rate)), packetDescriptions: nil, sampleBufferOut: &out) == 0 else { return nil }
        return out
    }
    public func assetWriter(_ writer: AVAssetWriter, didOutputSegmentData data: Data, segmentType: AVAssetSegmentType) { do { try file?.write(contentsOf: data); try file?.synchronize() } catch { failure = error } }
}

/// A short made-up broadcast in the formats iOS uses, for tests and sample content: the picture's brightness counts the
/// seconds, apps play 440 Hz as big-endian 16-bit 44.1 kHz stereo, the microphone 1000 Hz as 48 kHz mono.
public enum SampleBroadcast {
    public static func write(to folder: URL, name: String, seconds: Int, width: Int = 886, height: Int = 1918, turned: CGImagePropertyOrientation = .up, stopEarly: Bool = false) -> PhoneWriter {
        let w = PhoneWriter(folder: folder, name: name), base = 5000.0
        func tone(_ hz: Double, _ rate: Double, _ ch: Int, big: Bool, from: Int, count: Int) -> CMSampleBuffer? {
            var d = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked | (big ? kAudioFormatFlagIsBigEndian : 0), mBytesPerPacket: UInt32(2 * ch), mFramesPerPacket: 1, mBytesPerFrame: UInt32(2 * ch), mChannelsPerFrame: UInt32(ch), mBitsPerChannel: 16, mReserved: 0)
            var f: CMAudioFormatDescription?; CMAudioFormatDescriptionCreate(allocator: nil, asbd: &d, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &f); guard let f else { return nil }
            var s: [Int16] = []; for i in 0..<count { let v = Int16(6000 * sin(2 * .pi * hz * Double(from + i) / rate)); for _ in 0..<ch { s.append(big ? v.bigEndian : v.littleEndian) } }
            let bytes = s.count * 2; var block: CMBlockBuffer?, out: CMSampleBuffer?
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block); guard let block else { return nil }
            _ = s.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: f, sampleCount: count, presentationTimeStamp: CMTime(seconds: base + Double(from) / rate, preferredTimescale: 1_000_000), packetDescriptions: nil, sampleBufferOut: &out); return out
        }
        var pool: CVPixelBufferPool?; CVPixelBufferPoolCreate(nil, nil, [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelBufferWidthKey: width, kCVPixelBufferHeightKey: height, kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &pool)
        var a = 0, m = 0
        for i in 0..<(seconds * 30) {
            let t = Double(i) / 30; var b: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &b)
            if let b { CVPixelBufferLockBaseAddress(b, []); let y = Int32(40 + (Int(t) % 10) * 20); for (p, v) in [(0, y), (1, Int32(128))] { memset(CVPixelBufferGetBaseAddressOfPlane(b, p), v, CVPixelBufferGetBytesPerRowOfPlane(b, p) * CVPixelBufferGetHeightOfPlane(b, p)) }; CVPixelBufferUnlockBaseAddress(b, []); w.picture(b, at: base + t, turned: turned) }
            while Double(a) / 44100 < t { if let s = tone(440, 44100, 2, big: true, from: a, count: 1024) { w.sound(s, .apps) }; a += 1024 }
            while Double(m) / 48000 < t { if let s = tone(1000, 48000, 1, big: false, from: m, count: 1024) { w.sound(s, .mic) }; m += 1024 }
            usleep(stopEarly ? 4000 : 3000)
        }
        if !stopEarly { w.finish() }; return w
    }
}
