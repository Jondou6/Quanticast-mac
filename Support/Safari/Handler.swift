import Foundation
import SafariServices

/// Safari doesn't let an extension's page download a file, so the page sends it here in pieces.
/// On a Mac it goes to Downloads; on an iPhone or iPad to the QuantiCast app. Nothing is ever replaced.
@objc(SafariHandler)
final class SafariHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem, m = item?.userInfo?[SFExtensionMessageKey] as? [String: Any] ?? [:]
        let out = NSExtensionItem(); out.userInfo = [SFExtensionMessageKey: Saver.handle(m)]; context.completeRequest(returningItems: [out], completionHandler: nil)
    }
}

enum Saver {
    static let kinds: Set<String> = ["png", "pdf", "docx", "html"]
    static func folder() -> URL? {
        #if os(iOS)
        guard let g = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.quantisheet.quanticast") else { return nil }
        let u = g.appendingPathComponent("Inbox", isDirectory: true); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
        #else
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        #endif
    }
    static func handle(_ m: [String: Any], to place: URL? = folder()) -> [String: Any] {
        guard m["k"] as? String == "save", let id = (m["id"] as? String).flatMap(UUID.init(uuidString:)), let name = m["name"] as? String, let d = (m["data"] as? String).flatMap({ Data(base64Encoded: $0) }), let last = m["last"] as? Bool else { return ["ok": false, "error": "That message wasn't understood."] }
        let f = FileManager.default, part = f.temporaryDirectory.appendingPathComponent(id.uuidString + ".part")
        do {
            if !f.fileExists(atPath: part.path) { try Data().write(to: part) }
            let h = try FileHandle(forWritingTo: part); try h.seekToEnd(); try h.write(contentsOf: d); try h.close(); if !last { return ["ok": true] }
            let n = name.map { "/:\\".contains($0) || $0.isNewline ? " " : $0 }, u = URL(fileURLWithPath: String(n)), ext = u.pathExtension.lowercased(), stem = u.deletingPathExtension().lastPathComponent
            guard kinds.contains(ext), !stem.isEmpty, !stem.hasPrefix("."), let place else { try? f.removeItem(at: part); return ["ok": false, "error": "There's no place to save it."] }
            for i in 1..<1000 {
                let to = place.appendingPathComponent(stem + (i > 1 ? " (\(i))" : "") + "." + ext); if f.fileExists(atPath: to.path) { continue }
                try f.moveItem(at: part, to: to); return ["ok": true, "name": to.lastPathComponent]
            }
            return ["ok": false, "error": "That name is taken."]
        } catch { try? f.removeItem(at: part); return ["ok": false, "error": error.localizedDescription] }
    }
}
