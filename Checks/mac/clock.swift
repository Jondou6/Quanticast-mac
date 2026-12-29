// A window over the whole screen whose brightness steps once a second by the Mac's clock (ten levels, then round again).
// In a recording of it, the steps must stay exactly one second apart from beginning to end.
import AppKit
let app = NSApplication.shared; app.setActivationPolicy(.accessory)
let w = NSWindow(contentRect: NSScreen.main!.frame, styleMask: .borderless, backing: .buffered, defer: false); w.level = .screenSaver; w.ignoresMouseEvents = true
let v = NSView(); v.wantsLayer = true; w.contentView = v; w.orderFrontRegardless()
var last = -1
let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main); t.schedule(deadline: .now(), repeating: 0.01)
t.setEventHandler { let n = Int(ProcessInfo.processInfo.systemUptime) % 10; if n != last { last = n; CATransaction.begin(); CATransaction.setDisableActions(true); v.layer!.backgroundColor = CGColor(gray: 0.05 + 0.1 * CGFloat(n), alpha: 1); CATransaction.commit(); CATransaction.flush() } }
t.resume(); app.run()
