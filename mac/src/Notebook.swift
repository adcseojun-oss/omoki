import Cocoa
import WebKit

// 오목이 수첩 (오른쪽 아래, 다크 모드, 제목줄 없음)
final class Notebook: NSObject, WKNavigationDelegate, WKUIDelegate {
    var win: FloatPanel!
    var web: WKWebView!
    var loaded = false
    var visible: Bool { return win != nil && win.isVisible }
    let W: CGFloat = 440, H: CGFloat = 720

    func prepare(port: UInt16, key: String) {
        win = FloatPanel(size: NSSize(width: W, height: H), level: .floating, key: true)
        win.hasShadow = true
        let box = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        box.wantsLayer = true
        box.layer?.cornerRadius = 14
        box.layer?.masksToBounds = true
        box.layer?.backgroundColor = NSColor(calibratedRed: 21 / 255, green: 23 / 255, blue: 28 / 255, alpha: 1).cgColor
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        web = WKWebView(frame: box.bounds, configuration: cfg)
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.uiDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        box.addSubview(web)
        win.contentView = box
        if let u = URL(string: "http://127.0.0.1:\(port)/?k=\(key)&host=wv") { web.load(URLRequest(url: u)) }
    }

    func open(_ tab: String = "") {
        guard win != nil else { return }
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let h = min(H, vf.height - 24)
        win.setFrame(NSRect(x: vf.maxX - W - 12, y: vf.minY + 12, width: W, height: h), display: true)
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
        win.makeFirstResponder(web)
        web.evaluateJavaScript("try{refresh()}catch(e){}", completionHandler: nil)
    }
    func hide() { win?.orderOut(nil) }
    func toggle() { if visible && win.isKeyWindow { hide() } else { open() } }

    func dictate() {
        guard visible else { return }
        win.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
        }
    }

    // 수첩 안의 바깥 링크는 브라우저로
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = action.request.url, let h = u.host, h != "127.0.0.1" && h != "localhost", action.navigationType == .linkActivated {
            NSWorkspace.shared.open(u)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = action.request.url { NSWorkspace.shared.open(u) }
        return nil
    }
    func webViewDidClose(_ webView: WKWebView) { hide() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { writeLog("수첩 화면 오류: \(error)") }
}
