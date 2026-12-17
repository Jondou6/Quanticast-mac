import Foundation

public enum Mode: String, CaseIterable, Codable, Sendable { case meeting = "Meeting", tutorial = "Tutorial" }
public enum Quality: Int, CaseIterable, Codable, Sendable {
    case small, standard, best
    public var name: String { ["Smaller file", "Standard", "Best"][rawValue] }
}

public struct ModeSettings: Codable, Equatable, Sendable {
    public var quality: Quality, fps: Int, sound = true, mic = true, pointer = true, clicks: Bool, countdown: Bool
    /// "display:<n>", "area" or "app:<bundle id>"
    public var source = "display:0"
    public static func standard(_ m: Mode) -> ModeSettings {
        m == .meeting ? .init(quality: .small, fps: 15, clicks: false, countdown: false) : .init(quality: .standard, fps: 30, clicks: true, countdown: true)
    }
    init(quality: Quality, fps: Int, clicks: Bool, countdown: Bool) { self.quality = quality; self.fps = fps; self.clicks = clicks; self.countdown = countdown }
}

public enum Plan {
    /// Same sizes and rates as on Windows.
    public static func encodedSize(_ w: Int, _ h: Int) -> (w: Int, h: Int) {
        let k = min(1, min(4096 / Double(max(1, w)), 2304 / Double(max(1, h))))
        func even(_ v: Int) -> Int { max(2, Int((Double(v) * k).rounded()) & ~1) }
        return (even(w), even(h))
    }
    public static func videoBitsPerSecond(_ w: Int, _ h: Int, fps: Int, quality: Quality) -> Int {
        let base = [1.2, 4.0, 10.0][quality.rawValue], f = fps <= 15 ? 0.8 : fps > 30 ? 1.5 : 1
        return Int(max(0.4, min(60, base * pow(Double(w * h) / 2_073_600, 0.75) * f)) * 1e6)
    }
    public static func audioBitsPerSecond(_ q: Quality) -> Int { q == .small ? 96_000 : 192_000 }
    public static func gigabytesPerHour(_ w: Int, _ h: Int, fps: Int, quality: Quality, audio: Bool) -> Double {
        Double(videoBitsPerSecond(w, h, fps: fps, quality: quality) + (audio ? audioBitsPerSecond(quality) : 0)) * 3600 / 8 / 1e9
    }
    public static func clock(_ seconds: Double) -> String { let s = Int(max(0, seconds)); return String(format: "%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) }
}

public enum Files {
    /// Creates a new, empty file and returns it. Never opens one that exists.
    public static func create(in folder: URL, name: String, ext: String) throws -> (URL, FileHandle) {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for i in 1...999 {
            let u = folder.appendingPathComponent(i == 1 ? "\(name).\(ext)" : "\(name) (\(i)).\(ext)")
            let fd = open(u.path, O_CREAT | O_EXCL | O_RDWR, 0o644)
            if fd >= 0 { return (u, FileHandle(fileDescriptor: fd, closeOnDealloc: true)) }
            if errno != EEXIST { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(EEXIST))
    }
    /// Writes a new file, or nothing at all.
    public static func write(_ d: Data, in folder: URL, name: String, ext: String) throws -> URL {
        let (u, f) = try create(in: folder, name: name, ext: ext)
        do { try f.write(contentsOf: d); try f.close(); return u } catch { try? FileManager.default.removeItem(at: u); throw error }
    }
    /// A name that isn't taken, for a copy next to the original.
    public static func free(beside u: URL, suffix: String) -> URL {
        let base = u.deletingPathExtension().lastPathComponent + suffix, dir = u.deletingLastPathComponent(); var i = 1
        while true { let v = dir.appendingPathComponent(i == 1 ? "\(base).mp4" : "\(base) (\(i)).mp4"); if !FileManager.default.fileExists(atPath: v.path) { return v }; i += 1 }
    }
    public static func stamp(_ mode: Mode, _ d: Date = Date()) -> String { stamp(mode.rawValue, d) }
    public static func stamp(_ what: String, _ d: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH-mm-ss"; return "\(what) \(f.string(from: d))"
    }
}
