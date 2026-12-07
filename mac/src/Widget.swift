import Cocoa
import WebKit

// 바탕화면 메모 위젯: 할 일 · 메모 · 메모장 (오목이와 실시간 연동)
final class Widget: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    static let shared = Widget()
    var win: NSPanel?
    var web: WKWebView?
    var visible: Bool { return win?.isVisible ?? false }

    private func make() {
        let app = App.shared
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 520),
                        styleMask: [.titled, .closable, .resizable, .utilityWindow, .fullSizeContentView], backing: .buffered, defer: false)
        p.title = "오목이 메모"
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = false
        p.hidesOnDeactivate = false
        p.becomesKeyOnlyIfNeeded = false
        p.isReleasedWhenClosed = false
        p.minSize = NSSize(width: 260, height: 300)
        p.backgroundColor = NSColor(calibratedRed: 21 / 255, green: 23 / 255, blue: 28 / 255, alpha: 1)
        p.appearance = NSAppearance(named: .darkAqua)
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let w = WKWebView(frame: NSRect(x: 0, y: 0, width: 340, height: 492), configuration: cfg)
        w.autoresizingMask = [.width, .height]
        w.navigationDelegate = self
        w.uiDelegate = self
        w.setValue(false, forKey: "drawsBackground")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 520))
        box.autoresizingMask = [.width, .height]
        w.frame = NSRect(x: 0, y: 0, width: 340, height: 492)
        box.addSubview(w)
        p.contentView = box
        if !p.setFrameUsingName("OmokiWidget") {
            let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            p.setFrame(NSRect(x: vf.maxX - 364, y: vf.maxY - 544, width: 340, height: 520), display: false)
        }
        p.setFrameAutosaveName("OmokiWidget")
        if let u = URL(string: "http://127.0.0.1:\(app.server.port)/?k=\(app.server.key)&mode=widget&host=wv") { w.load(URLRequest(url: u)) }
        win = p; web = w
    }

    var mode = "desk"
    func show(mode md: String) {
        if win == nil { make() }
        setMode(md)
        win?.orderFrontRegardless()
        if mode != "desk" { win?.makeKey() }
    }
    func hide() { win?.orderOut(nil) }
    // desk: 바탕화면 아이콘 바로 위 (다른 창들 뒤) / normal: 일반 창 / top: 항상 위
    func setMode(_ md: String) {
        mode = ["desk", "normal", "top"].contains(md) ? md : "desk"
        guard let p = win else { return }
        switch mode {
        case "top":
            p.level = .floating; p.isFloatingPanel = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        case "normal":
            p.level = .normal; p.isFloatingPanel = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        default:
            p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1); p.isFloatingPanel = false
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
        if p.isVisible { p.orderFrontRegardless() }
    }

    // 닫기 버튼 = 숨기기
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        Core.shared.call("onWidgetClosed")
        return false
    }

    // 위젯 안 바깥 링크는 브라우저로
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = action.request.url, let h = u.host, h != "127.0.0.1" && h != "localhost", action.navigationType == .linkActivated {
            NSWorkspace.shared.open(u); decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    // confirm() 창 (메모 지우기 확인)
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: "확인"); a.addButton(withTitle: "취소")
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }
}
