// Puts computer sound and microphone on one timeline and mixes them into a single track that every player can play.
public struct Follow {
    public private(set) var pos: Int64 = -1
    private var err = 0.0
    public init() {}
    public mutating func reset() { pos = -1; err = 0 }
    /// `at` is where the clock says a packet belongs. Returns 1 to play it one sample longer, -1 shorter, 0 as it is.
    /// Sound hardware runs slightly fast or slow; over a long meeting this keeps it with the picture, inaudibly.
    public mutating func packet(_ at: Int64) -> Int {
        if pos < 0 || abs(at - pos) > Int64(Mixer.rate / 12) { pos = at; err = 0; return 0 }
        err += (Double(at - pos) - err) * 0.02
        if err > Double(Mixer.rate / 250) { err -= 1; return 1 }
        if err < -Double(Mixer.rate / 250) { err += 1; return -1 }
        return 0
    }
    public mutating func advance(_ n: Int) { pos += Int64(n) }
}

public final class Mixer {
    public static let rate = 48000
    private static let frames = rate * 6
    private var ring = [Float](repeating: 0, count: frames * 2)
    private var follow: [Follow]
    public private(set) var flushed: Int64 = 0
    private var peaks: [Float]

    public init(sources: Int) { follow = Array(repeating: Follow(), count: sources); peaks = Array(repeating: 0, count: sources) }

    /// Call when a source stops for a while (pause, device change), so it lines up afresh.
    public func restart(_ source: Int) { follow[source].reset() }
    /// Loudest sample since the last call, for the level meters.
    public func takePeak(_ source: Int) -> Float { defer { peaks[source] = 0 }; return peaks[source] }

    public func add(_ source: Int, at: Int64, left: UnsafePointer<Float>, right: UnsafePointer<Float>, stride: Int, count n: Int) {
        guard n > 0 else { return }
        var adj = follow[source].packet(at); if n < 16 { adj = 0 }
        let out = n + adj, start = follow[source].pos
        for i in 0..<out {
            let x = Double(i) * Double(n) / Double(out), j = Int(x), k = min(j + 1, n - 1), w = Float(x - Double(j))
            let l = left[j * stride] + (left[k * stride] - left[j * stride]) * w, r = right[j * stride] + (right[k * stride] - right[j * stride]) * w
            peaks[source] = max(peaks[source], abs(l), abs(r))
            let q = start + Int64(i)
            if q >= flushed && q < flushed + Int64(Mixer.frames) { let s = Int(q % Int64(Mixer.frames)) * 2; ring[s] += l; ring[s + 1] += r }
        }
        follow[source].advance(out)
    }

    /// The next finished stretch of interleaved stereo, at most `chunk` frames, or nil when there is none before `limit`.
    public func take(upTo limit: Int64, chunk: Int = 1024) -> (start: Int64, samples: [Float])? {
        let n = Int(min(Int64(chunk), limit - flushed)); guard n > 0 else { return nil }
        var out = [Float](repeating: 0, count: n * 2)
        for i in 0..<n {
            let q = flushed + Int64(i), s = Int(q % Int64(Mixer.frames)) * 2
            let g: Float = q >= 7200 ? 1 : q < 4800 ? 0 : Float(q - 4800) / 2400 // the first 0.1 s can tick while devices start
            for c in 0..<2 { out[i * 2 + c] = max(-1, min(1, ring[s + c])) * g; ring[s + c] = 0 }
        }
        defer { flushed += Int64(n) }
        return (flushed, out)
    }
}
