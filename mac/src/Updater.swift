import Cocoa
import CryptoKit

// 맥 자동 업데이트
//  1) 화면·기능 파일(core.js, ui, 그림)이 바뀌면: 받아서 ~/Library/Application Support/Omoki/app 에 넣고 다시 켜기
//  2) 앱 뼈대(Swift)가 바뀌면: 소스를 받아서 맥에서 조용히 다시 빌드 → 성공하면 새 앱으로 교체
final class Updater {
    static let shared = Updater()
    static let shellVersion = 1          // Swift 코드가 바뀌면 이 숫자를 올려요
    let base = "https://raw.githubusercontent.com/adcseojun-oss/omoki/main/"
    var status = ""
    var latest = ""
    var lastCheck: Date?
    var busy = false
    private var manual = false
    private var timer: Timer?

    var appDir: URL { return Paths.data.appendingPathComponent("app", isDirectory: true) }
    var appReady: Bool {
        guard let s = try? String(contentsOf: appDir.appendingPathComponent("SHELL"), encoding: .utf8) else { return false }
        return Int(s.trimmingCharacters(in: .whitespacesAndNewlines)) == Updater.shellVersion
            && FileManager.default.fileExists(atPath: appDir.appendingPathComponent("core.js").path)
    }
    var bundleVersion: String { return (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0" }
    var currentVersion: String {
        if appReady, let v = try? String(contentsOf: appDir.appendingPathComponent("VERSION"), encoding: .utf8) {
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if Updater.verNum(t) > Updater.verNum(bundleVersion) { return t }
        }
        return bundleVersion
    }
    static func verNum(_ v: String) -> Int {
        return v.split(separator: ".").prefix(3).reduce(0) { $0 * 1000 + (Int($1) ?? 0) }
    }
    static func sha(_ d: Data) -> String { return SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    func start() {
        timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
        DispatchQueue.main.asyncAfter(deadline: .now() + 120) { [weak self] in self?.autoCheck() }
    }
    private var nextAuto = Date().addingTimeInterval(6 * 3600)
    private func tick() { if Date() >= nextAuto { nextAuto = Date().addingTimeInterval(6 * 3600); autoCheck() } }
    private func autoCheck() {
        if (Core.shared.config()["autoUpdate"] as? Bool) ?? true { check(manual: false) }
    }

    func stateJSON() -> String {
        var o: [String: Any] = ["status": status, "latest": latest]
        if let l = lastCheck { let f = DateFormatter(); f.dateFormat = "M/d HH:mm"; o["lastCheck"] = f.string(from: l) }
        return jsonString(o)
    }

    // ---- 확인 ----
    func check(manual: Bool) {
        if busy { return }
        busy = true; self.manual = manual; status = "확인하는 중..."
        get(base + "version.json?t=\(Int(Date().timeIntervalSince1970))") { [weak self] data in
            guard let self = self else { return }
            self.lastCheck = Date()
            guard let d = data, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let mac = o["mac"] as? [String: Any] else {
                self.fail("업데이트 서버에 연결하지 못했어요"); return
            }
            self.latest = (mac["version"] as? String) ?? ""
            let notes = (o["notes"] as? String) ?? ""
            let shell = (mac["shell"] as? NSNumber)?.intValue ?? Updater.shellVersion
            if shell > Updater.shellVersion {
                self.rebuild(mac: mac, notes: notes)
            } else {
                self.resUpdate(mac: mac, notes: notes)
            }
        }
    }
    private func fail(_ msg: String) {
        busy = false; status = msg
        writeLog("업데이트: \(msg)")
        if manual { App.shared.bubble.show(msg, seconds: 5, url: "") }
    }

    // ---- 1) 화면·기능 파일 ----
    private func resUpdate(mac: [String: Any], notes: String) {
        let files = (mac["res"] as? [[String: Any]]) ?? []
        var need: [(path: String, sha: String)] = []
        for f in files {
            guard let p = f["path"] as? String, let h = f["sha256"] as? String, !p.contains(".."), !p.hasPrefix("/") else { continue }
            let local = Paths.res.appendingPathComponent(p)
            let cur = (try? Data(contentsOf: local)).map { Updater.sha($0) } ?? ""
            if cur != h.lowercased() { need.append((path: p, sha: h.lowercased())) }
        }
        if need.isEmpty {
            busy = false; status = "최신 버전이에요"
            if manual { App.shared.bubble.show("최신 버전이에요! (v\(currentVersion))", seconds: 4, url: "") }
            return
        }
        status = "새 버전 v\(latest) 받는 중... (\(need.count)개 파일)"
        let stage = FileManager.default.temporaryDirectory.appendingPathComponent("omoki_upd_" + String(randomKey().prefix(10)))
        download(need, prefix: "mac/res/", into: stage) { [weak self] ok in
            guard let self = self else { return }
            if !ok { self.fail("업데이트 파일을 받지 못했어요"); return }
            do {
                let fm = FileManager.default
                // 처음이면 지금 쓰는 파일 전체를 app 폴더로 복사해 두고 그 위에 덮어쓰기
                if !self.appReady {
                    try? fm.removeItem(at: self.appDir)
                    try fm.createDirectory(at: self.appDir, withIntermediateDirectories: true)
                    let src = Bundle.main.resourceURL!
                    for n in ["core.js", "ui", "sprites"] {
                        let s = src.appendingPathComponent(n)
                        if fm.fileExists(atPath: s.path) { try fm.copyItem(at: s, to: self.appDir.appendingPathComponent(n)) }
                    }
                }
                for f in need {
                    let s = stage.appendingPathComponent(f.path), d = self.appDir.appendingPathComponent(f.path)
                    try fm.createDirectory(at: d.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try? fm.removeItem(at: d)
                    try fm.copyItem(at: s, to: d)
                }
                try "\(Updater.shellVersion)".write(to: self.appDir.appendingPathComponent("SHELL"), atomically: true, encoding: .utf8)
                try self.latest.write(to: self.appDir.appendingPathComponent("VERSION"), atomically: true, encoding: .utf8)
                try? fm.removeItem(at: stage)
                Core.shared.call("noteUpdate", [notes])
                writeLog("업데이트 적용 (맥): v\(self.latest), \(need.count)개 파일")
                self.status = "v\(self.latest) 로 바꿨어요. 다시 켜는 중..."
                self.relaunch()
            } catch {
                self.fail("업데이트를 넣지 못했어요: \(error.localizedDescription)")
            }
        }
    }

    // ---- 2) 앱 뼈대: 다시 빌드 ----
    private func rebuild(mac: [String: Any], notes: String) {
        let files = (mac["src"] as? [[String: Any]]) ?? []
        var list: [(path: String, sha: String)] = []
        for f in files {
            guard let p = f["path"] as? String, let h = f["sha256"] as? String, !p.contains(".."), !p.hasPrefix("/") else { continue }
            list.append((path: p, sha: h.lowercased()))
        }
        if list.isEmpty { fail("업데이트 정보가 비어 있어요"); return }
        status = "새 버전 v\(latest) 준비 중... (앱을 다시 만들어요)"
        let dir = Paths.data.appendingPathComponent("build/src-\(latest)", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        download(list, prefix: "mac/", into: dir) { [weak self] ok in
            guard let self = self else { return }
            if !ok { self.fail("새 버전 소스를 받지 못했어요"); return }
            Core.shared.call("noteUpdate", [notes])
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [dir.appendingPathComponent("install.command").path, "--auto"]
            p.currentDirectoryURL = dir
            let log = Paths.data.appendingPathComponent("build/auto_build.log")
            FileManager.default.createFile(atPath: log.path, contents: nil)
            if let h = try? FileHandle(forWritingTo: log) { p.standardOutput = h; p.standardError = h }
            p.terminationHandler = { proc in
                DispatchQueue.main.async {
                    // 성공하면 설치 스크립트가 이 앱을 끄고 새 앱을 켜요. 여기까지 왔다면 실패한 것
                    if proc.terminationStatus != 0 { self.fail("새 버전을 만들지 못했어요. 지금 버전을 계속 쓸게요. (build/auto_build.log)") }
                }
            }
            do { try p.run(); self.status = "새 버전 v\(self.latest) 만드는 중... (1~2분)" }
            catch { self.fail("빌드를 시작하지 못했어요: \(error.localizedDescription)") }
        }
    }

    // ---- 도우미 ----
    private func get(_ url: String, done: @escaping (Data?) -> Void) {
        guard let u = URL(string: url) else { done(nil); return }
        var req = URLRequest(url: u, timeoutInterval: 30)
        req.setValue("Omoki-Updater (Mac)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { d, r, e in
            let ok = e == nil && ((r as? HTTPURLResponse)?.statusCode ?? 0) == 200
            DispatchQueue.main.async { done(ok ? d : nil) }
        }.resume()
    }
    private func download(_ list: [(path: String, sha: String)], prefix: String, into dir: URL, done: @escaping (Bool) -> Void) {
        var i = 0
        func next() {
            if i >= list.count { done(true); return }
            let f = list[i]; i += 1
            let enc = f.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? f.path
            get(base + prefix + enc + "?v=" + String(f.sha.prefix(12))) { data in
                guard let d = data, Updater.sha(d) == f.sha else { writeLog("업데이트 파일 확인 실패: \(f.path)"); done(false); return }
                let dst = dir.appendingPathComponent(f.path)
                do {
                    try FileManager.default.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try d.write(to: dst)
                } catch { done(false); return }
                next()
            }
        }
        next()
    }
    private func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 2; /usr/bin/open \"\(Bundle.main.bundlePath)\""]
        try? p.run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
    }
}
