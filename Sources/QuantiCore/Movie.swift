import CCore
import Foundation

public enum Finish: Int32, Sendable { case fixed, alreadyPlain, nothingRecorded, notUnderstood, diskError }

public final class Movie {
    private let m: OpaquePointer
    public let length: Double, keys: [Double]
    /// Turns a crash-safe recording, finished or cut off, into an ordinary MP4 in place.
    public static func finish(_ u: URL) -> Finish { Finish(rawValue: qc_finish(u.path)) ?? .notUnderstood }
    public init?(_ u: URL) {
        guard let p = qc_open(u.path) else { return nil }
        m = p; length = qc_length(p); keys = (0..<qc_key_count(p)).map { qc_key(p, $0) }
    }
    deinit { qc_close(m) }
    /// Cuts begin on a complete picture, about every two seconds.
    public func snap(_ t: Double) -> Double { keys.min { abs($0 - t) < abs($1 - t) } ?? 0 }
    /// Copies the part to keep without re-encoding. The original isn't changed.
    public func trim(to out: URL, from a: Double, to b: Double) -> Bool { qc_trim(m, out.path, a, b) == 1 }
}
