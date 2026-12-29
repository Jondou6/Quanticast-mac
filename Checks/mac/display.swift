// Lists a throwaway Mac's display modes and picks the largest sharp (2x) one, for clearer pictures.
import CoreGraphics
let d = CGMainDisplayID(), all = CGDisplayCopyAllDisplayModes(d, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as! [CGDisplayMode]
for m in all { print("\(m.width)x\(m.height) pixels \(m.pixelWidth)x\(m.pixelHeight)") }
if let m = all.filter({ $0.pixelWidth == $0.width * 2 }).max(by: { $0.width < $1.width }) { print("using \(m.width)x\(m.height) at 2x:", CGDisplaySetDisplayMode(d, m, nil).rawValue) }
