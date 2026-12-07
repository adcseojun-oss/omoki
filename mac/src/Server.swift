import Cocoa
import Network

// 수첩 화면과 구글 연결 도우미가 쓰는 아주 작은 로컬 웹서버 (127.0.0.1 전용)
final class Server {
    var port: UInt16 = 0
    let key: String
    var onReady: (() -> Void)?
    private var listener: NWListener?
    private var ports: [UInt16] = [47831, 47832, 47833, 47834, 47835]
    private var holds: [(c: NWConnection, at: Date)] = []
    private var holdTimer: Timer?

    init() {
        let f = Paths.data.appendingPathComponent("ui.key")
        if let s = try? String(contentsOf: f, encoding: .utf8), s.trimmingCharacters(in: .whitespacesAndNewlines).count >= 32 {
            key = s.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            key = randomKey()
            try? key.write(to: f, atomically: true, encoding: .utf8)
        }
    }

    func start() {
        guard !ports.isEmpty else { writeLog("수첩 서버 포트를 열지 못했어요"); return }
        let p = ports.removeFirst()
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host("127.0.0.1"), port: NWEndpoint.Port(rawValue: p)!)
        do {
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.stateUpdateHandler = { [weak self] st in
                guard let self = self else { return }
                switch st {
                case .ready:
                    self.port = p
                    self.onReady?()
                case .failed(let e):
                    writeLog("포트 \(p) 실패: \(e)")
                    l.cancel()
                    self.start()
                default: break
                }
            }
            l.start(queue: .main)
            listener = l
        } catch {
            writeLog("서버 시작 실패: \(error)")
            start()
        }
        if holdTimer == nil {
            holdTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.pumpHolds() }
            RunLoop.main.add(holdTimer!, forMode: .common)
        }
    }

    private func accept(_ c: NWConnection) {
        c.start(queue: .main)
        receive(c, Data())
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self = self else { return }
            if !self.holds.contains(where: { $0.c === c }) { c.cancel() }
        }
    }

    private func receive(_ c: NWConnection, _ buf: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, err in
            guard let self = self else { return }
            var b = buf
            if let d = data { b.append(d) }
            if let req = Request.parse(b) {
                self.handle(req, c)
            } else if done || err != nil || b.count > 2_000_000 {
                c.cancel()
            } else {
                self.receive(c, b)
            }
        }
    }

    private func send(_ c: NWConnection, _ code: Int, _ type: String, _ body: Data) {
        let reason = code == 200 ? "OK" : code == 403 ? "Forbidden" : code == 404 ? "Not Found" : "Error"
        var head = "HTTP/1.1 \(code) \(reason)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        var out = head.data(using: .utf8)!
        out.append(body)
        c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
    }
    private func sendText(_ c: NWConnection, _ code: Int, _ s: String) { send(c, code, "text/plain; charset=utf-8", s.data(using: .utf8)!) }
    private func sendJSON(_ c: NWConnection, _ s: String) { send(c, 200, "application/json; charset=utf-8", s.data(using: .utf8)!) }

    private func handle(_ r: Request, _ c: NWConnection) {
        let host = r.headers["host"] ?? ""
        guard host == "127.0.0.1:\(port)" || host == "localhost:\(port)" else { sendText(c, 403, "forbidden"); return }
        let path = r.path
        if r.method == "GET" && ["/", "/index.html", "/quick", "/bridge"].contains(path) {
            if let d = try? Data(contentsOf: Paths.ui.appendingPathComponent("index.html")) { send(c, 200, "text/html; charset=utf-8", d) }
            else { sendText(c, 404, "not found") }
            return
        }
        if r.method == "GET", path.hasPrefix("/img/"), path.hasSuffix(".png") {
            let name = String(path.dropFirst(5).dropLast(4))
            if name.range(of: "^[a-z0-9]+$", options: .regularExpression) != nil,
               let d = try? Data(contentsOf: Paths.sprites.appendingPathComponent(name + ".png")) { send(c, 200, "image/png", d); return }
            sendText(c, 404, "not found"); return
        }
        if r.method == "GET", path.hasPrefix("/shot/"), path.hasSuffix(".png") {
            guard r.query == "k=" + key else { sendText(c, 403, "forbidden"); return }
            let name = String(path.dropFirst(6).dropLast(4))
            if name.range(of: "^\\d{8}_\\d{6}$", options: .regularExpression) != nil,
               let d = try? Data(contentsOf: Paths.shots.appendingPathComponent(name + ".png")) { send(c, 200, "image/png", d); return }
            sendText(c, 404, "not found"); return
        }
        if path.hasPrefix("/api/") {
            guard r.headers["x-omoki-key"] == key else { sendText(c, 403, "forbidden"); return }
            let out = Core.shared.api(path, r.body)
            if out.contains("\"__hold\":true") {
                holds.append((c: c, at: Date()))
                return
            }
            sendJSON(c, out)
            return
        }
        sendText(c, 404, "not found")
    }

    // 연결 도우미 롱폴: 보낼 명령이 생기거나 20초가 지나면 응답
    private func pumpHolds() {
        if holds.isEmpty { return }
        var keep: [(c: NWConnection, at: Date)] = []
        for h in holds {
            let cmd = Core.shared.bridgePop()
            if !cmd.isEmpty { sendJSON(h.c, cmd) }
            else if Date().timeIntervalSince(h.at) > 20 { sendJSON(h.c, "{\"cmd\":null}") }
            else { keep.append(h) }
        }
        holds = keep
    }
}

struct Request {
    var method = ""
    var path = ""
    var query = ""
    var headers: [String: String] = [:]
    var body = ""

    static func parse(_ b: Data) -> Request? {
        guard let sep = b.range(of: Data([13, 10, 13, 10])) else { return nil }
        guard let head = String(data: b.subdata(in: 0..<sep.lowerBound), encoding: .utf8) else { return Request(method: "BAD") }
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].components(separatedBy: " ")
        if first.count < 2 { return Request(method: "BAD") }
        var r = Request()
        r.method = first[0]
        var target = first[1]
        if let q = target.firstIndex(of: "?") { r.query = String(target[target.index(after: q)...]); target = String(target[..<q]) }
        r.path = target
        for ln in lines.dropFirst() {
            if let i = ln.firstIndex(of: ":") {
                r.headers[ln[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = ln[ln.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let len = Int(r.headers["content-length"] ?? "0") ?? 0
        let start = sep.upperBound
        if b.count - start < len { return nil }
        if len > 0 { r.body = String(data: b.subdata(in: start..<(start + len)), encoding: .utf8) ?? "" }
        return r
    }
}
