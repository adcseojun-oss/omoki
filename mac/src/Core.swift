import Cocoa
import JavaScriptCore

// core.js 를 돌리는 곳. JS 쪽에 native 기능을 넘겨 줌
final class Core {
    static let shared = Core()
    let ctx = JSContext()!
    private var core: JSValue?
    private var failed = false

    func start() {
        ctx.exceptionHandler = { _, ex in
            writeLog("JS 오류: \(ex?.toString() ?? "?") \(ex?.objectForKeyedSubscript("stack")?.toString() ?? "")")
        }
        let native = JSValue(newObjectIn: ctx)!
        func put<T>(_ name: String, _ block: T) { native.setObject(unsafeBitCast(block, to: AnyObject.self), forKeyedSubscript: name as NSString) }
        let app = App.shared

        let log: @convention(block) (String) -> Void = { writeLog($0) }
        let readFile: @convention(block) (String) -> String = { name in
            (try? String(contentsOf: Paths.data.appendingPathComponent(name), encoding: .utf8)) ?? ""
        }
        let writeFile: @convention(block) (String, String) -> Void = { name, s in
            do { try s.write(to: Paths.data.appendingPathComponent(name), atomically: true, encoding: .utf8) } catch { writeLog("저장 실패 \(name): \(error)") }
        }
        let bubble: @convention(block) (String, Double, String) -> Void = { t, s, u in app.bubble.show(t, seconds: s, url: u) }
        let alert: @convention(block) (Double) -> Void = { n in app.bird.startAlert(Int(n)) }
        let wake: @convention(block) () -> Void = { app.bird.wake() }
        let goHome: @convention(block) () -> Void = { app.bird.goHome() }
        let isHome: @convention(block) () -> Bool = { app.bird.home }
        let isHidden: @convention(block) () -> Bool = { app.bird.hidden }
        let setHidden: @convention(block) (Bool) -> Void = { h in app.setHidden(h) }
        let birdState: @convention(block) () -> String = { app.bird.state }
        let bubbleVisible: @convention(block) () -> Bool = { app.bubble.visible }
        let touch: @convention(block) () -> Void = { app.bird.lastUse = Date() }
        let showNotebook: @convention(block) () -> Void = { app.bird.wake(); app.notebook.open() }
        let hideNotebook: @convention(block) () -> Void = { app.notebook.hide() }
        let hideQuick: @convention(block) () -> Void = { app.quick.hide() }
        let sound: @convention(block) (String) -> Void = { n in Core.shared.playChirp(n) }
        let clipSet: @convention(block) (String) -> Bool = { Sys.shared.clipSet($0) }
        let open: @convention(block) (String) -> Bool = { Sys.shared.open($0) }
        let openBrowser: @convention(block) (String) -> Void = { Sys.shared.openBrowser($0) }
        let reveal: @convention(block) (String) -> Void = { Sys.shared.reveal($0) }
        let openDataDir: @convention(block) () -> Void = { NSWorkspace.shared.open(Paths.data) }
        let fetch: @convention(block) (String, String) -> Void = { url, key in Core.shared.fetch(url, key) }
        let idleMs: @convention(block) () -> Double = { Sys.shared.idleMs() }
        let sys: @convention(block) () -> String = { Sys.shared.sysJSON() }
        let capture: @convention(block) () -> Bool = {
            Sys.shared.capture { name in _ = Sys.shared.copyImage(Paths.shots.appendingPathComponent(name + ".png")); Core.shared.call("onCapture", [name]) }
        }
        let deleteShot: @convention(block) (String) -> Void = { n in try? FileManager.default.removeItem(at: Paths.shots.appendingPathComponent(n + ".png")) }
        let openShot: @convention(block) (String) -> Void = { n in NSWorkspace.shared.open(Paths.shots.appendingPathComponent(n + ".png")) }
        let copyShot: @convention(block) (String) -> Bool = { n in Sys.shared.copyImage(Paths.shots.appendingPathComponent(n + ".png")) }
        // 휴대폰 사진 메모를 캡처 폴더에 저장 (base64)
        let saveShot: @convention(block) (String, String) -> Bool = { n, b in
            guard let d = Data(base64Encoded: b, options: .ignoreUnknownCharacters) else { return false }
            try? FileManager.default.createDirectory(at: Paths.shots, withIntermediateDirectories: true)
            return (try? d.write(to: Paths.shots.appendingPathComponent(n + ".png"))) != nil
        }
        let makeZip: @convention(block) (String, String, String, Double) -> String = { d, n, f, k in Sys.shared.makeZip(dir: d, name: n, filesJSON: f, keep: Int(k)) }
        let pill: @convention(block) (String, String) -> Void = { t, m in app.bird.setPill(t, m) }
        let hearts: @convention(block) () -> Void = { app.bird.spawnHearts() }
        let seasonCheck: @convention(block) () -> Void = { app.applyLook(onlySeason: true) }
        let configChanged: @convention(block) () -> Void = { app.applyConfig() }
        let setHotkey: @convention(block) (Double, Double) -> Bool = { c, m in Hotkey.shared.register(code: UInt32(c), mods: UInt32(m)) }
        let setStartup: @convention(block) (Bool) -> Void = { Sys.shared.setStartup($0) }
        let isStartup: @convention(block) () -> Bool = { Sys.shared.isStartup() }
        let appList: @convention(block) () -> String = { Sys.shared.appList() }
        let secretGet: @convention(block) (String) -> String = { Sys.shared.secretGet($0) }
        let secretSet: @convention(block) (String, String) -> Void = { k, v in Sys.shared.secretSet(k, v) }
        let port: @convention(block) () -> Double = { Double(app.server.port) }
        let key: @convention(block) () -> String = { app.server.key }
        let ensureBridge: @convention(block) (String) -> String = { Sys.shared.ensureBridge($0) }
        let linkRun: @convention(block) (String, String) -> Void = { i, u in DispatchQueue.main.async { Link.shared.run(id: i, url: u) } }
        let openLogin: @convention(block) (String) -> Void = { u in DispatchQueue.main.async { Link.shared.openLogin(u) } }
        let closeLogin: @convention(block) () -> Void = { DispatchQueue.main.async { Link.shared.closeLogin() } }
        let uiVer: @convention(block) () -> String = {
            let a = (try? FileManager.default.attributesOfItem(atPath: Paths.ui.appendingPathComponent("index.html").path))?[.modificationDate] as? Date
            return String(Int((a ?? Date.distantPast).timeIntervalSince1970))
        }
        let dictate: @convention(block) () -> Void = { app.notebook.dictate() }
        let axTrusted: @convention(block) () -> Bool = { Sys.shared.axTrusted() }
        let askAx: @convention(block) () -> Void = { Sys.shared.askAx() }
        let screenTrusted: @convention(block) () -> Bool = { Sys.shared.screenTrusted() }
        let askScreen: @convention(block) () -> Void = { Sys.shared.askScreen() }
        let askAll: @convention(block) () -> Void = { Sys.shared.askAll() }
        let relaunch: @convention(block) () -> Void = { Updater.shared.relaunch() }
        let widgetShow: @convention(block) (String) -> Void = { md in DispatchQueue.main.async { Widget.shared.show(mode: md) } }
        let widgetHide: @convention(block) () -> Void = { DispatchQueue.main.async { Widget.shared.hide() } }
        let widgetMode: @convention(block) (String) -> Void = { md in DispatchQueue.main.async { Widget.shared.setMode(md) } }
        let noteShow: @convention(block) (String, String, String) -> Void = { i, t, m in DispatchQueue.main.async { Widget.shared.noteShow(i, t, m) } }
        let noteHide: @convention(block) (String) -> Void = { i in DispatchQueue.main.async { Widget.shared.noteHide(i) } }
        let noteDrop: @convention(block) (String) -> Void = { i in DispatchQueue.main.async { Widget.shared.noteDrop(i) } }
        let noteMode: @convention(block) (String, String) -> Void = { i, m in DispatchQueue.main.async { Widget.shared.noteMode(i, m) } }
        let noteTitle: @convention(block) (String, String) -> Void = { i, t in DispatchQueue.main.async { Widget.shared.noteTitle(i, t) } }
        let noteVisible: @convention(block) (String) -> Bool = { i in Widget.shared.noteVisible(i) }
        let panelFold: @convention(block) (String, Bool) -> Void = { i, on in DispatchQueue.main.async { if i.isEmpty { Widget.shared.fold(on) } else { Widget.shared.noteFold(i, on) } } }
        let panelToggleFold: @convention(block) (String) -> Void = { i in DispatchQueue.main.async { Widget.shared.toggleFold(i) } }
        let appVersion: @convention(block) () -> String = { Updater.shared.currentVersion }
        let updateState: @convention(block) () -> String = { Updater.shared.stateJSON() }
        let updateCheck: @convention(block) (Bool) -> Void = { m in Updater.shared.check(manual: m) }
        let resText: @convention(block) (String) -> String = { n in (try? String(contentsOf: Paths.res.appendingPathComponent(n), encoding: .utf8)) ?? "" }

        put("log", log); put("readFile", readFile); put("writeFile", writeFile); put("bubble", bubble); put("alert", alert)
        put("wake", wake); put("goHome", goHome); put("isHome", isHome); put("isHidden", isHidden); put("setHidden", setHidden)
        put("birdState", birdState); put("bubbleVisible", bubbleVisible); put("touch", touch); put("showNotebook", showNotebook)
        put("hideNotebook", hideNotebook); put("hideQuick", hideQuick); put("sound", sound); put("clipSet", clipSet); put("open", open)
        put("openBrowser", openBrowser); put("reveal", reveal); put("openDataDir", openDataDir); put("fetch", fetch); put("idleMs", idleMs)
        put("sys", sys); put("capture", capture); put("deleteShot", deleteShot); put("saveShot", saveShot); put("openShot", openShot); put("copyShot", copyShot)
        put("makeZip", makeZip); put("pill", pill); put("hearts", hearts); put("seasonCheck", seasonCheck); put("configChanged", configChanged)
        put("setHotkey", setHotkey); put("setStartup", setStartup); put("isStartup", isStartup); put("appList", appList)
        put("secretGet", secretGet); put("secretSet", secretSet); put("port", port); put("key", key); put("ensureBridge", ensureBridge); put("linkRun", linkRun); put("openLogin", openLogin); put("closeLogin", closeLogin)
        put("uiVer", uiVer); put("dictate", dictate); put("axTrusted", axTrusted); put("askAx", askAx); put("screenTrusted", screenTrusted); put("askScreen", askScreen); put("askAll", askAll); put("relaunch", relaunch); put("widgetShow", widgetShow); put("widgetHide", widgetHide); put("widgetMode", widgetMode); put("noteShow", noteShow); put("noteHide", noteHide); put("noteDrop", noteDrop); put("noteMode", noteMode); put("noteTitle", noteTitle); put("noteVisible", noteVisible); put("panelFold", panelFold); put("panelToggleFold", panelToggleFold); put("resText", resText); put("appVersion", appVersion); put("updateState", updateState); put("updateCheck", updateCheck)
        ctx.setObject(native, forKeyedSubscript: "native" as NSString)

        guard let src = try? String(contentsOf: Paths.res.appendingPathComponent("core.js"), encoding: .utf8) else {
            writeLog("core.js 를 찾지 못했어요"); failed = true; return
        }
        ctx.evaluateScript(src)
        core = ctx.objectForKeyedSubscript("core")
        if core == nil || core!.isUndefined { writeLog("core.js 를 불러오지 못했어요"); failed = true }
    }

    @discardableResult
    func call(_ name: String, _ args: [Any] = []) -> JSValue? {
        guard let c = core, !failed else { return nil }
        return c.invokeMethod(name, withArguments: args)
    }
    func str(_ name: String, _ args: [Any] = []) -> String {
        guard let v = call(name, args), !v.isUndefined, !v.isNull else { return "" }
        return v.toString() ?? ""
    }
    func bool(_ name: String) -> Bool { return call(name)?.toBool() ?? false }

    func api(_ path: String, _ body: String) -> String {
        let s = str("api", [path, body])
        return s.isEmpty ? "{\"ok\":false}" : s
    }
    func bridgePop() -> String { return str("bridgePop") }

    // 효과음 (짹짹): res/sounds/chirp_<이름>.wav
    private var sounds: [String: NSSound] = [:]
    func playChirp(_ n: String) {
        let url = Paths.res.appendingPathComponent("sounds/chirp_\(n).wav")
        if let s = sounds[n] ?? NSSound(contentsOf: url, byReference: false) {
            sounds[n] = s
            if s.isPlaying { s.stop() }
            s.play()
        } else {
            NSSound(named: n == "oops" ? "Basso" : "Glass")?.play()
        }
    }
    func quickPreview(_ text: String, _ kind: String) -> String { return str("quickPreview", [text, kind]) }
    func quickSubmit(_ text: String, _ kind: String) -> String { return str("quickSubmit", [text, kind]) }
    func bubbleClick(_ url: String) { call("bubbleClick", [url]) }
    func config() -> [String: Any] { return jsonObject(str("config")) }

    // 웹에서 받아오기 (날씨·환율)
    func fetch(_ url: String, _ key: String) {
        guard let u = URL(string: url) else { call("onFetch", [key, false, "bad url"]); return }
        var req = URLRequest(url: u, timeoutInterval: 20)
        req.setValue("Omoki/3 (Mac)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, resp, err in
            let ok = err == nil && ((resp as? HTTPURLResponse)?.statusCode ?? 0) == 200 && data != nil
            let text = ok ? (String(data: data!, encoding: .utf8) ?? "") : (err?.localizedDescription ?? "HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)")
            DispatchQueue.main.async { Core.shared.call("onFetch", [key, ok, text]) }
        }.resume()
    }
}
