import Cocoa
import WebKit

// 구글 연결: 오목이 안의 브라우저(WKWebView)로 로그인하고, 숨은 브라우저로 Apps Script 를 불러 옴 (크롬 안 씀)
// 로그인 창과 숨은 브라우저는 같은 저장소(.default)를 써서 구글 로그인이 이어져요.
let SafariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

final class Link: NSObject, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    static let shared = Link()

    // ---- 숨은 브라우저 ----
    private var web: WKWebView?
    private var holder: NSWindow?
    private var queue: [(id: String, url: String)] = []
    private var cur: (id: String, url: String, at: Date)?
    private var timer: Timer?

    private func makeWeb() -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 360), configuration: cfg)
        w.customUserAgent = SafariUA
        return w
    }

    func run(id: String, url: String) {
        queue.append((id, url))
        if web == nil {
            let w = makeWeb()
            w.navigationDelegate = self
            let h = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 480, height: 360), styleMask: [.borderless], backing: .buffered, defer: false)
            h.isReleasedWhenClosed = false
            h.contentView = w
            h.alphaValue = 0; h.ignoresMouseEvents = true; h.hasShadow = false
            h.collectionBehavior = [.transient, .ignoresCycle, .canJoinAllSpaces]
            h.orderBack(nil)
            web = w; holder = h
            timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.watchdog() }
            RunLoop.main.add(timer!, forMode: .common)
        }
        next()
    }

    private func next() {
        guard cur == nil, !queue.isEmpty, let w = web else { return }
        let c = queue.removeFirst()
        guard let u = URL(string: c.url) else { finish(c.id, "", "", "주소 오류"); next(); return }
        cur = (c.id, c.url, Date())
        w.load(URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60))
    }

    private func finish(_ id: String, _ host: String, _ body: String, _ err: String) {
        Core.shared.call("onLinkResult", [id, host, body, err])
    }

    private func done(host: String, body: String, err: String) {
        guard let c = cur else { return }
        cur = nil
        finish(c.id, host, body, err)
        next()
    }

    private func watchdog() {
        if let c = cur, Date().timeIntervalSince(c.at) > 70 {
            web?.stopLoading()
            done(host: "", body: "", err: "구글 응답이 너무 늦어요")
        }
    }

    // ---- 로그인 창 ----
    private var loginWin: NSWindow?
    private var loginWeb: WKWebView?
    private var titleObs: NSKeyValueObservation?
    private var loginDone = false

    func openLogin(_ url: String) {
        closeLogin(notify: false)
        guard let u = URL(string: url) else { return }
        let w = makeWeb()
        w.navigationDelegate = self
        w.uiDelegate = self
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 680), styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        win.title = "오목이 로그인 · 회사 구글 계정"
        win.isReleasedWhenClosed = false
        win.contentView = w
        win.delegate = self
        win.level = .floating
        win.center()
        loginWin = win; loginWeb = w; loginDone = false
        titleObs = w.observe(\.title, options: [.new]) { [weak self] wv, _ in
            guard let self = self, !self.loginDone else { return }
            let t = wv.title ?? ""
            if t.hasPrefix("OMOKI_OK|") || t.hasPrefix("OMOKI_ERR|") {
                let ok = Core.shared.call("onLoginTitle", [t])?.toBool() ?? false
                if ok {
                    self.loginDone = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { self.closeLogin() }
                }
            }
        }
        w.load(URLRequest(url: u))
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func closeLogin(notify: Bool = true) {
        titleObs?.invalidate(); titleObs = nil
        if let w = loginWin { w.delegate = nil; w.orderOut(nil); w.close() }
        loginWin = nil; loginWeb = nil
        if notify { Core.shared.call("onLoginClosed") }
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === loginWin {
            titleObs?.invalidate(); titleObs = nil
            loginWin = nil; loginWeb = nil
            Core.shared.call("onLoginClosed")
        }
    }

    // ---- WKNavigationDelegate ----
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === web, cur != nil else { return }
        let js = "JSON.stringify([location.host, (document.querySelector('pre') || document.body || {innerText: ''}).innerText])"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            webView.evaluateJavaScript(js) { [weak self] v, e in
                guard let self = self else { return }
                var host = "", body = ""
                if let s = v as? String, let d = s.data(using: .utf8), let a = try? JSONSerialization.jsonObject(with: d) as? [Any], a.count == 2 {
                    host = a[0] as? String ?? ""; body = a[1] as? String ?? ""
                }
                self.done(host: host, body: body, err: e != nil && body.isEmpty ? "응답을 읽지 못했어요" : "")
            }
        }
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === web { done(host: "", body: "", err: error.localizedDescription) }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === web {
            let ns = error as NSError
            if ns.code == NSURLErrorCancelled { return }   // 리다이렉트 중 취소는 무시
            done(host: "", body: "", err: error.localizedDescription)
        }
    }
    // 로그인 창 안의 새 창(팝업)은 같은 창에서 열기
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil { webView.load(action.request) }
        return nil
    }
}
