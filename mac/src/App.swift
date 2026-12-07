import Cocoa

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let shared = App()
    let bird = Bird()
    let bubble = Bubble()
    let quick = Quick()
    let notebook = Notebook()
    let server = Server()
    let menu = NSMenu()
    var status: NSStatusItem!
    var animTimer: Timer?, coreTimer: Timer?, clipTimer: Timer?
    var focusing = false, focusRunning = false
    var lastHotkey = Date.distantPast
    var look: (scale: CGFloat, opacity: CGFloat, seasonal: Bool) = (1, 1, true)
    var hotkeyLabel = "⌥ Space"

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // 이미 켜져 있으면 그쪽 수첩만 열고 끝
        let me = ProcessInfo.processInfo.processIdentifier
        if let bid = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bid).contains(where: { $0.processIdentifier != me }) {
            NSApp.terminate(nil); return
        }
        Core.shared.start()
        applyConfig()
        bird.start()
        buildMenu()
        Hotkey.shared.onPress = { [weak self] in self?.onHotkey() }
        let cfg = Core.shared.config()
        if let hk = cfg["hotkey"] as? [String: Any] {
            let code = (hk["code"] as? NSNumber)?.uint32Value ?? 49
            let mods = (hk["mods"] as? NSNumber)?.uint32Value ?? 2048
            hotkeyLabel = (hk["label"] as? String) ?? "⌥ Space"
            if !Hotkey.shared.register(code: code, mods: mods) {
                bubble.show("단축키(\(hotkeyLabel))를 등록하지 못했어요.\n수첩 설정에서 다른 단축키로 바꿔 주세요.", seconds: 8, url: "")
            }
        }
        server.onReady = { [weak self] in
            guard let self = self else { return }
            if self.notebook.win == nil { self.notebook.prepare(port: self.server.port, key: self.server.key) }
            let c = Core.shared.config()
            if (c["widgetOn"] as? Bool) == true { Widget.shared.show(mode: (c["widgetMode"] as? String) ?? "desk") }   // 지난번에 띄워 둔 메모 위젯
            Core.shared.call("reopenNotes")
        }
        server.start()
        Updater.shared.start()

        animTimer = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in self?.onAnim() }
        coreTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.onSecond() }
        clipTimer = Timer(timeInterval: 0.5, repeats: true) { _ in
            if let t = Sys.shared.pollClipboard() { Core.shared.call("onClip", [t]) }
        }
        for t in [animTimer!, coreTimer!, clipTimer!] { RunLoop.main.add(t, forMode: .common) }

        let gas = (cfg["gas"] as? Bool) ?? false
        bubble.show(gas ? "삐요! 오목이 출근했어요." : "삐요! 오목이 출근했어요.\n저를 누르면 수첩이 열려요. 빠른 입력은 \(hotkeyLabel)", seconds: 6, url: "")
        bird.startAlert(40)
        Core.shared.call("chirp", ["hello"])
        writeLog("오목이 시작 (맥)")
    }

    func onAnim() {
        bird.step(quickOpen: quick.visible, focusing: focusing)
        bubble.tick()
        quick.tick()
        if bird.pill.isVisible { bird.placePill() }
        if bird.tick % 25 == 0 { bird.checkIdleHome(quickOpen: quick.visible, notebookOpen: notebook.visible, focusRunning: focusRunning) }
    }
    func onSecond() {
        Core.shared.call("tick")
        focusing = Core.shared.bool("focusOn")
        focusRunning = Core.shared.bool("focusRunning")
        if focusing && ["walk", "fly"].contains(bird.state) { bird.state = "idle"; bird.wait = 200 }
    }

    func onHotkey() {
        bird.wake()
        let now = Date()
        if now.timeIntervalSince(lastHotkey) < 0.45 {
            lastHotkey = .distantPast
            quick.hide()
            notebook.open()
            return
        }
        lastHotkey = now
        quick.open()
    }

    // 설정이 바뀌면 다시 읽기
    func applyConfig() {
        let c = Core.shared.config()
        bird.wander = (c["wander"] as? Bool) ?? true
        if !bird.wander && ["walk", "fly"].contains(bird.state) { bird.state = "idle"; bird.wait = 200 }
        if let hk = c["hotkey"] as? [String: Any], let l = hk["label"] as? String { hotkeyLabel = l }
        let sc = CGFloat((c["scale"] as? NSNumber)?.doubleValue ?? 1)
        let op = CGFloat((c["opacity"] as? NSNumber)?.doubleValue ?? 1)
        let se = (c["seasonal"] as? Bool) ?? true
        if bird.frames.isEmpty || sc != look.scale || op != look.opacity || se != look.seasonal {
            look = (sc, op, se)
            bird.loadLook(scale: sc, opacity: op, seasonal: se)
        }
    }
    func applyLook(onlySeason: Bool) { bird.seasonCheck(seasonal: look.seasonal, scale: look.scale, opacity: look.opacity) }

    func setHidden(_ h: Bool) { bird.setHidden(h) }

    // ---- 메뉴 (메뉴 막대 + 오목이 오른쪽 클릭) ----
    func buildMenu() {
        menu.delegate = self
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let img = loadImage(Paths.sprites.appendingPathComponent("icon.png")) ?? bird.frames["blink1"] {
            let small = NSImage(size: NSSize(width: 20, height: 20))
            small.lockFocus()
            NSGraphicsContext.current?.imageInterpolation = .high
            img.draw(in: NSRect(x: 0, y: 0, width: 20, height: 20), from: .zero, operation: .sourceOver, fraction: 1)
            small.unlockFocus()
            status.button?.image = small
        } else { status.button?.title = "오목" }
        status.menu = menu
        rebuildMenu()
    }
    func item(_ t: String, _ a: Selector, _ on: Bool? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: a, keyEquivalent: "")
        i.target = self
        if let o = on { i.state = o ? .on : .off }
        return i
    }
    func rebuildMenu() {
        menu.removeAllItems()
        let cfg = Core.shared.config()
        menu.addItem(item("수첩 열기", #selector(mOpen)))
        menu.addItem(item("할 일 보기", #selector(mTodo)))
        menu.addItem(item("빠른 입력 (\(hotkeyLabel))", #selector(mQuick)))
        menu.addItem(item("일정·메일 지금 확인", #selector(mSync)))
        menu.addItem(item(focusRunning ? "집중 타이머 끄기" : "집중 타이머 시작 (\((cfg["focusMin"] as? NSNumber)?.intValue ?? 25)분)", #selector(mFocus)))
        menu.addItem(item(Core.shared.bool("dndActive") ? "방해 금지 끄기" : "1시간 동안 조용히", #selector(mDnd)))
        menu.addItem(item("화면 캡처해서 메모", #selector(mCapture)))
        menu.addItem(item(Widget.shared.visible ? "바탕화면 메모 숨기기" : "바탕화면 메모 띄우기", #selector(mWidget)))
        menu.addItem(item("업데이트 확인", #selector(mUpdate)))
        menu.addItem(.separator())
        menu.addItem(item("돌아다니기", #selector(mWander), (cfg["wander"] as? Bool) ?? true))
        menu.addItem(item("가끔 말 걸기", #selector(mChatter), (cfg["chatter"] as? Bool) ?? true))
        menu.addItem(item("로그인 시 자동 실행", #selector(mStartup), Sys.shared.isStartup()))
        menu.addItem(item(bird.home ? "집에서 나오기" : "집에 가서 쉬기", #selector(mHome)))
        menu.addItem(item(bird.hidden ? "오목이 보이기" : "오목이 숨기기", #selector(mHide)))
        menu.addItem(item("설정...", #selector(mSet)))
        menu.addItem(.separator())
        menu.addItem(item("종료", #selector(mQuit)))
    }
    func menuNeedsUpdate(_ m: NSMenu) { rebuildMenu() }

    @objc func mOpen() { bird.wake(); notebook.open() }
    @objc func mTodo() { Core.shared.call("openNotebook", ["todo"]) }
    @objc func mQuick() { bird.wake(); quick.open() }
    @objc func mSync() { Core.shared.call("sync") }
    @objc func mFocus() { Core.shared.call("toggleFocus") }
    @objc func mDnd() { Core.shared.call("dndMenu") }
    @objc func mCapture() { Core.shared.call("capture") }
    @objc func mWidget() { Core.shared.call("toggleWidget") }
    @objc func mUpdate() { Updater.shared.check(manual: true); bubble.show("새 버전이 있는지 확인할게요!", seconds: 3, url: "") }
    @objc func mWander() { let v = !((Core.shared.config()["wander"] as? Bool) ?? true); Core.shared.call("setBool", ["wander", v]); applyConfig() }
    @objc func mChatter() { let v = !((Core.shared.config()["chatter"] as? Bool) ?? true); Core.shared.call("setBool", ["chatter", v]) }
    @objc func mStartup() {
        let on = !Sys.shared.isStartup()
        Sys.shared.setStartup(on)
        bubble.show(on ? "이제 맥을 켜면 제가 먼저 출근할게요!" : "자동 실행을 껐어요.", seconds: 4, url: "")
    }
    @objc func mHome() { if bird.home { bird.wake() } else { bird.goHome() } }
    @objc func mHide() { setHidden(!bird.hidden) }
    @objc func mSet() { Core.shared.call("openNotebook", ["set"]) }
    @objc func mQuit() { NSApp.terminate(nil) }
}
