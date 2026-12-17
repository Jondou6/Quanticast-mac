// Runs the Safari extension inside Apple's own web engine with real mouse events. Needs macOS 15.4.
import AppKit
import WebKit

setvbuf(stdout, nil, _IOLBF, 0)
var bad = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAILED", what); if !ok { bad += 1 } }

@MainActor final class Tab: NSObject, WKWebExtensionTab {
    let web: WKWebView; unowned let win: Win
    init(_ w: WKWebView, _ win: Win) { web = w; self.win = win }
    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { win }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { web }
    func url(for context: WKWebExtensionContext) -> URL? { web.url }
    func title(for context: WKWebExtensionContext) -> String? { web.title }
    func isSelected(for context: WKWebExtensionContext) -> Bool { win.active === self }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !web.isLoading }
    func indexInWindow(for context: WKWebExtensionContext) -> Int { win.list.firstIndex { $0 === self } ?? 0 }
    func size(for context: WKWebExtensionContext) -> CGSize { web.bounds.size }
    func activate(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) { win.show(self); completionHandler(nil) }
}
@MainActor final class Win: NSObject, WKWebExtensionWindow {
    let ns: NSWindow; var list: [Tab] = [], active: Tab?; var controller: WKWebExtensionController?
    override init() { ns = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 1000, height: 700), styleMask: [.titled], backing: .buffered, defer: false); super.init(); ns.acceptsMouseMovedEvents = true }
    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { list }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { active }
    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { .normal }
    func frame(for context: WKWebExtensionContext) -> CGRect { ns.frame }
    func screenFrame(for context: WKWebExtensionContext) -> CGRect { ns.screen?.frame ?? .zero }
    func focus(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) { completionHandler(nil) }
    func add(_ w: WKWebView) -> Tab { let t = Tab(w, self); list.append(t); controller?.didOpenTab(t); show(t); return t }
    func show(_ t: Tab) { let old = active; active = t; t.web.frame = ns.contentLayoutRect; ns.contentView = t.web; ns.makeKeyAndOrderFront(nil); ns.makeFirstResponder(t.web); if old !== t { controller?.didActivateTab(t, previousActiveTab: old) } }
}
@MainActor final class Host: NSObject, WKWebExtensionControllerDelegate {
    let win: Win; var saved: [String] = []; let place: URL
    init(_ w: Win) { win = w; place = FileManager.default.temporaryDirectory.appendingPathComponent("qc-" + UUID().uuidString); try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }
    func webExtensionController(_ c: WKWebExtensionController, openWindowsFor x: WKWebExtensionContext) -> [any WKWebExtensionWindow] { [win] }
    func webExtensionController(_ c: WKWebExtensionController, focusedWindowFor x: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { win }
    func webExtensionController(_ c: WKWebExtensionController, openNewTabUsing cfg: WKWebExtension.TabConfiguration, for x: WKWebExtensionContext, completionHandler: @escaping ((any WKWebExtensionTab)?, (any Error)?) -> Void) {
        let w = page(x.webViewConfiguration ?? WKWebViewConfiguration()); let t = win.add(w); if let u = cfg.url { w.load(URLRequest(url: u)) }; completionHandler(t, nil)
    }
    func webExtensionController(_ c: WKWebExtensionController, sendMessage m: Any, toApplicationWithIdentifier id: String?, for x: WKWebExtensionContext, replyHandler: @escaping (Any?, (any Error)?) -> Void) {
        let r = Saver.handle(m as? [String: Any] ?? [:], to: place); if let n = r["name"] as? String { saved.append(n) }; replyHandler(r, nil)
    }
}
@MainActor func page(_ c: WKWebViewConfiguration) -> WKWebView { let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700), configuration: c); w.isInspectable = true; return w }
@MainActor func js(_ w: WKWebView, _ s: String) async -> Any? { do { return try await w.callAsyncJavaScript(s, contentWorld: .page) } catch { print("   js:", (error as NSError).userInfo["WKJavaScriptExceptionMessage"] ?? error.localizedDescription); return nil } }
func nap(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
@MainActor func until(_ s: Double, _ f: () async -> Bool) async -> Bool { let end = Date().addingTimeInterval(s); while Date() < end { if await f() { return true }; await nap(0.15) }; return false }

@MainActor func run() async throws {
    guard CommandLine.arguments.count > 1 else { print("give the extension's folder"); exit(2) }
    WKWebExtension.MatchPattern.registerCustomURLScheme("safari-web-extension")
    let x = try await WKWebExtension(resourceBaseURL: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).absoluteURL); for e in x.errors { print("   manifest:", e.localizedDescription) }
    check(x.manifestVersion == 3 && x.displayName == "QuantiCast", "manifest reads"); check(x.hasBackgroundContent && !x.optionalPermissionMatchPatterns.isEmpty, "background and optional site access")
    let ctl = WKWebExtensionController(configuration: .nonPersistent()), win = Win(), host = Host(win), c = WKWebExtensionContext(for: x); ctl.delegate = host; c.baseURL = URL(string: "safari-web-extension://\(UUID().uuidString.lowercased())/")!; win.controller = ctl
    for p in x.requestedPermissions { c.setPermissionStatus(.grantedExplicitly, for: p) }; for p in x.optionalPermissionMatchPatterns { c.setPermissionStatus(.grantedExplicitly, for: p) }
    ctl.didOpenWindow(win); ctl.didFocusWindow(win); try ctl.load(c); do { try await c.loadBackgroundContent() } catch { print("   background:", error) }
    let cfg = WKWebViewConfiguration(); cfg.webExtensionController = ctl; cfg.websiteDataStore = .nonPersistent(); let site = win.add(page(cfg)); site.web.load(URLRequest(url: URL(string: "http://localhost:8124/index.html")!)); _ = await until(10) { !site.web.isLoading && site.web.url != nil }
    let ac = c.webViewConfiguration!; ac.userContentController.addUserScript(WKUserScript(source: "window.__e=[];addEventListener('error',e=>__e.push(e.message+' '+e.lineno+':'+e.colno));addEventListener('unhandledrejection',e=>__e.push('rejected '+(e.reason&&e.reason.message||e.reason)))", injectionTime: .atDocumentStart, forMainFrameOnly: true))
    let app = win.add(page(ac)); app.web.load(URLRequest(url: c.baseURL.appendingPathComponent("app.html"))); _ = await until(10) { await js(app.web, "return document.querySelectorAll('#tabs button').length") as? Int == 3 }; await nap(0.8)
    check((await js(app.web, "return document.querySelector('#guide').hidden===false") as? Bool) == true, "opens on Guide"); check((await js(app.web, "return document.querySelector('#record').innerText") as? String ?? "").contains("QuantiCast app"), "recording points at the app")
    print("   page errors:", await js(app.web, "return JSON.stringify(window.__e)") ?? "?")
    print("   start:", await js(app.web, "return JSON.stringify(await chrome.runtime.sendMessage({k:'start'}))") ?? "nothing"); await nap(0.8); win.show(site); await nap(0.5)

    var clock = 1, still = false
    func event(_ t: NSEvent.EventType, _ p: NSPoint, _ n: Int) -> NSEvent { clock += 1; return NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: win.ns.windowNumber, context: nil, eventNumber: clock, clickCount: n, pressure: t == .leftMouseDown ? 1 : 0)! }
    func click(_ sel: String, frame: CGPoint? = nil, times: Int = 1, right: Bool = false) async {
        guard let r = await js(site.web, "const r=document.querySelector('\(sel)').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2,r.x,r.y]") as? [Double] else { check(false, "finding \(sel)"); return }
        let q = frame.map { CGPoint(x: r[2] + $0.x, y: r[3] + $0.y) } ?? CGPoint(x: r[0], y: r[1]), p = site.web.convert(NSPoint(x: q.x, y: site.web.isFlipped ? q.y : site.web.bounds.height - q.y), to: nil)
        if !still { for d in [40.0, 3, 0] { let e = event(.mouseMoved, NSPoint(x: p.x - d, y: p.y), 0); for a in site.web.trackingAreas where a.options.contains(.mouseMoved) { (a.owner as? NSObject)?.perform(#selector(NSResponder.mouseMoved(with:)), with: e) }; await nap(0.05) } }; await nap(0.5)
        for n in 1...times { if right { site.web.rightMouseDown(with: event(.rightMouseDown, p, n)); site.web.rightMouseUp(with: event(.rightMouseUp, p, n)) } else { site.web.mouseDown(with: event(.leftMouseDown, p, n)); site.web.mouseUp(with: event(.leftMouseUp, p, n)) } }
        await nap(1.1)
    }
    await click("h1"); await click("#go"); _ = await js(site.web, "document.body.style.background='#fff'"); await click("#ic"); await click("#nm"); _ = await js(site.web, "nm.value='PRIVATE';pw.value='hunter2'"); await click("#pw"); await click("#cb"); await click("#bare"); still = true; await click("iframe", frame: CGPoint(x: 250, y: 56)); still = false; await click("#go", times: 2); _ = await js(site.web, "document.body.style.background='#fff'"); await click("#lnk")
    print("   pointer seen by the page:", await js(site.web, "return window.__moves||0") ?? "?")
    print("   frames:", await js(app.web, "const t=(await chrome.tabs.query({})).find(q=>(q.url||'').includes('8124'));if(!t)return 'no tab '+JSON.stringify(await chrome.tabs.query({}));try{return t.url+' '+JSON.stringify(await chrome.tabs.sendMessage(t.id,{ask:'frames'},{frameId:0}))}catch(e){return 'error '+e.message}") ?? "nothing")
    await nap(1); win.show(app); print("   stop:", await js(app.web, "return JSON.stringify(await chrome.runtime.sendMessage({k:'stop'}))") ?? "nothing")
    let shown = await until(12) { (await js(app.web, "return document.querySelectorAll('.step').length") as? Int ?? 0) > 0 }; check(shown, "steps appear in the editor"); await nap(1)
    let t = await js(app.web, "return [...document.querySelectorAll('.step textarea')].map(x=>x.value)") as? [String] ?? []; for (i, s) in t.enumerated() { print("   \(i + 1)", s) }
    check(t == ["On localhost, click “Bid Desk”", "Click the “Save bid” button", "Click the “Settings” button", "Click the “Project name” box", "Click the “Password” box", "Click the “Include tax” checkbox", "Click the spot marked in the picture", "Click the “Approve” button", "Double-click the “Save bid” button", "Click the “Open estimates” link"], "every step, in order, with the right words"); check(!t.joined().contains("PRIVATE") && !t.joined().contains("hunter2"), "nothing typed is in the steps")
    // For each picture: its size, the color of the page in it, and whether the ring is drawn where the click was
    let pics = await js(app.web, "return [...document.querySelectorAll('.shot')].map(c=>{const g=c.getContext('2d'),d=g.getImageData(0,0,c.width,c.height).data;let n=0,X=0,Y=0;for(let i=0;i<d.length;i+=4)if(d[i]>235&&d[i+1]>100&&d[i+1]<145&&d[i+2]<40){n++;X+=(i/4)%c.width;Y+=Math.floor(i/4/c.width)}return [c.width,c.height,d[4*(c.width*(c.height-20)+c.width-20)],n,n?X/n/c.width*1000:-1,n?Y/n/c.height:-1]})") as? [[Double]] ?? []
    for (i, p) in pics.enumerated() { print("   picture \(i + 1):", p.map { String(format: "%.2f", $0) }.joined(separator: " ")) }
    check(pics.count == t.count && pics.allSatisfy { $0[0] > 500 && $0[3] > 60 }, "every step has a picture with a ring"); if pics.count > 1 { check(pics[1][2] > 250, "the picture is from before the click") }; if pics.count > 7 { check(abs(pics[7][4] - 282) < 30, "the ring is right inside a frame from another site") }
    for k in ["PDF", "Word", "Web page"] { _ = await js(app.web, "[...document.querySelectorAll('.foot button')].find(b=>b.textContent=='\(k)').click()"); let n = host.saved.count; _ = await until(10) { host.saved.count > n }; await nap(0.4) }
    check(host.saved == ["Untitled guide.pdf", "Untitled guide.docx", "Untitled guide.html"], "guides are saved through the app: \(host.saved)")
    for f in host.saved { let d = try Data(contentsOf: host.place.appendingPathComponent(f)); print("   \(f): \(d.count / 1024) KB, starts \(String(decoding: d.prefix(5), as: UTF8.self).debugDescription)") }
    win.show(site); await nap(0.4); print("   snap:", await js(app.web, "return JSON.stringify(await chrome.runtime.sendMessage({k:'snap'}))") ?? "nothing"); check(await until(8) { (await js(app.web, "return !document.querySelector('#ed').hidden") as? Bool) == true }, "screenshot of the page opens in the editor")
    print("   page errors:", await js(app.web, "return JSON.stringify(window.__e)") ?? "?"); for e in c.errors { print("   extension:", e.localizedDescription) }
    print(bad == 0 ? "All good in Safari's engine." : "\(bad) failed."); exit(bad == 0 ? 0 : 1)
}
let app = NSApplication.shared; app.setActivationPolicy(.regular); app.finishLaunching()
Task { @MainActor in do { try await run() } catch { print("FAILED", error); exit(1) } }
DispatchQueue.main.asyncAfter(deadline: .now() + 150) { print("FAILED: took too long"); exit(1) }
app.activate(ignoringOtherApps: true); app.run()
