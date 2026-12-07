import Cocoa
import WebKit

// 위젯·메모장 창 공통 (WKWebView 가 든 작은 창). 모드: desk 바탕화면에 붙이기 / normal 일반 / top 항상 위
final class PanelWin: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
    let win: NSPanel
    let web: WKWebView
    var mode = "desk"
    var onClose: () -> Void = {}
    var visible: Bool { return win.isVisible }

    init(title: String, query: String, autosave: String, size: NSSize, cascade: Int) {
        let app = App.shared
        win = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                      styleMask: [.titled, .closable, .resizable, .utilityWindow, .fullSizeContentView], backing: .buffered, defer: false)
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: size.width, height: size.height - 28), configuration: cfg)
        super.init()
        win.title = title
        win.titlebarAppearsTransparent = true
        win.hidesOnDeactivate = false
        win.becomesKeyOnlyIfNeeded = false
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 220, height: 200)
        win.backgroundColor = NSColor(calibratedRed: 21 / 255, green: 23 / 255, blue: 28 / 255, alpha: 1)
        win.appearance = NSAppearance(named: .darkAqua)
        win.delegate = self
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        web.uiDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        let box = NSView(frame: NSRect(origin: .zero, size: size))
        box.autoresizingMask = [.width, .height]
        box.addSubview(web)
        win.contentView = box
        if !win.setFrameUsingName(autosave) {
            let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            let off = CGFloat(cascade) * 28
            let extra: CGFloat = cascade > 0 ? 360 : 0
            win.setFrame(NSRect(x: vf.maxX - size.width - 24 - extra - off, y: vf.maxY - size.height - 24 - off, width: size.width, height: size.height), display: false)
        }
        win.setFrameAutosaveName(autosave)
        if let u = URL(string: "http://127.0.0.1:\(app.server.port)/?k=\(app.server.key)&host=wv&" + query) { web.load(URLRequest(url: u)) }
    }

    func show(mode md: String) {
        setMode(md)
        win.orderFrontRegardless()
        if mode != "desk" { win.makeKey() }
    }
    func hide() { win.orderOut(nil) }
    func setMode(_ md: String) {
        mode = ["desk", "normal", "top"].contains(md) ? md : "desk"
        switch mode {
        case "top":
            win.level = .floating; win.isFloatingPanel = true
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        case "normal":
            win.level = .normal; win.isFloatingPanel = false
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        default:
            win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1); win.isFloatingPanel = false
            win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
        if win.isVisible { win.orderFrontRegardless() }
    }

    // 닫기 버튼 = 숨기기
    func windowShouldClose(_ sender: NSWindow) -> Bool { hide(); onClose(); return false }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = action.request.url, let h = u.host, h != "127.0.0.1" && h != "localhost", action.navigationType == .linkActivated {
            NSWorkspace.shared.open(u); decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: "확인"); a.addButton(withTitle: "취소")
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }
}

// 바탕화면 메모 위젯 + 메모장 창 여러 개
final class Widget {
    static let shared = Widget()
    var main: PanelWin?
    var notes: [String: PanelWin] = [:]
    var visible: Bool { return main?.visible ?? false }

    func show(mode: String) {
        if main == nil {
            main = PanelWin(title: "오목이 메모", query: "mode=widget", autosave: "OmokiWidget", size: NSSize(width: 340, height: 520), cascade: 0)
            main?.onClose = { Core.shared.call("onWidgetClosed") }
        }
        main?.show(mode: mode)
    }
    func hide() { main?.hide() }
    func setMode(_ md: String) { main?.setMode(md) }

    func noteShow(_ id: String, _ title: String, _ mode: String) {
        if notes[id] == nil {
            let p = PanelWin(title: "메모장 · " + title, query: "mode=note&id=" + id, autosave: "OmokiNote-" + id, size: NSSize(width: 300, height: 320), cascade: notes.count + 1)
            p.onClose = { Core.shared.call("onNoteClosed", [id]) }
            notes[id] = p
        }
        notes[id]?.show(mode: mode)
    }
    func noteHide(_ id: String) { notes[id]?.hide() }
    func noteDrop(_ id: String) { notes[id]?.hide(); notes[id] = nil }
    func noteMode(_ id: String, _ md: String) { notes[id]?.setMode(md) }
    func noteTitle(_ id: String, _ t: String) { notes[id]?.win.title = "메모장 · " + t }
    func noteVisible(_ id: String) -> Bool { return notes[id]?.visible ?? false }
}
