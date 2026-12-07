import Cocoa

// 경로 / 기록
enum Paths {
    static let data: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let u = base.appendingPathComponent("Omoki", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    // 자동 업데이트로 받은 파일이 있으면 그쪽을 먼저 써요
    static var res: URL { return Updater.shared.appReady ? Updater.shared.appDir : (Bundle.main.resourceURL ?? URL(fileURLWithPath: ".")) }
    static var sprites: URL { return res.appendingPathComponent("sprites", isDirectory: true) }
    static var ui: URL { return res.appendingPathComponent("ui", isDirectory: true) }
    static var shots: URL {
        let u = data.appendingPathComponent("shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func expand(_ p: String) -> String { return (p as NSString).expandingTildeInPath }
}

func writeLog(_ msg: String) {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    let line = "[\(f.string(from: Date()))] \(msg)\n"
    let url = Paths.data.appendingPathComponent("error.log")
    if let h = try? FileHandle(forWritingTo: url) {
        h.seekToEndOfFile()
        h.write(line.data(using: .utf8)!)
        h.closeFile()
    } else {
        try? line.data(using: .utf8)!.write(to: url)
    }
}

func randomKey() -> String {
    var s = ""
    for _ in 0..<64 { s += String(format: "%x", Int.random(in: 0..<16)) }
    return s
}

func loadImage(_ url: URL) -> NSImage? {
    guard let data = try? Data(contentsOf: url) else { return nil }
    return NSImage(data: data)
}

func jsonObject(_ s: String) -> [String: Any] {
    guard let d = s.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
    return o
}

func jsonString(_ o: Any) -> String {
    guard JSONSerialization.isValidJSONObject(o), let d = try? JSONSerialization.data(withJSONObject: o) else { return "{}" }
    return String(data: d, encoding: .utf8) ?? "{}"
}

// 투명하고 포커스를 뺏지 않는 떠 있는 창
class FloatPanel: NSPanel {
    var allowKey = false
    override var canBecomeKey: Bool { return allowKey }
    override var canBecomeMain: Bool { return false }

    init(size: NSSize, level: NSWindow.Level = .floating, key: Bool = false) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        allowKey = key
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        self.level = level
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        acceptsMouseMovedEvents = true
    }
}

// 화면 도우미 (맥 좌표: 왼쪽 아래가 0)
func screenFor(point p: NSPoint) -> NSScreen {
    for s in NSScreen.screens where s.frame.contains(p) { return s }
    return NSScreen.main ?? NSScreen.screens[0]
}
var mainScreenHeight: CGFloat { return NSScreen.screens.first?.frame.height ?? 900 }
