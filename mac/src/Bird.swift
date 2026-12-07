import Cocoa

// ---------------- 다른 창 위에 앉기 (창 목록) ----------------
enum WinList {
    // 앞쪽 창부터, 맥 좌표로 바꾼 일반 창들
    static func windows() -> [(id: CGWindowID, rect: NSRect)] {
        guard let arr = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        let H = mainScreenHeight
        var out: [(id: CGWindowID, rect: NSRect)] = []
        for w in arr {
            guard (w[kCGWindowLayer as String] as? Int) == 0 else { continue }
            if let pid = w[kCGWindowOwnerPID as String] as? Int32, pid == me { continue }
            if let a = w[kCGWindowAlpha as String] as? Double, a < 0.1 { continue }
            guard let bd = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: bd as CFDictionary) else { continue }
            if r.width < 120 || r.height < 60 { continue }
            let id = (w[kCGWindowNumber as String] as? Int).map { CGWindowID($0) } ?? 0
            out.append((id: id, rect: NSRect(x: r.minX, y: H - r.maxY, width: r.width, height: r.height)))
        }
        return out
    }
    static func isMaximized(_ r: NSRect) -> Bool {
        let s = screenFor(point: NSPoint(x: r.midX, y: r.midY))
        return r.width >= s.visibleFrame.width * 0.95 && r.height >= s.visibleFrame.height * 0.92
    }
    // 떨어지는 길에 있는 창 윗변 찾기
    static func findLanding(cx: CGFloat, fromFeet: CGFloat, toFeet: CGFloat) -> CGWindowID {
        let ws = windows()
        for (i, w) in ws.enumerated() {
            let top = w.rect.maxY
            if top > fromFeet + 6 || top < toFeet { continue }
            if cx < w.rect.minX + 10 || cx > w.rect.maxX - 10 { continue }
            if isMaximized(w.rect) { continue }
            let p = NSPoint(x: cx, y: top - 2)
            var covered = false
            for j in 0..<i where ws[j].rect.contains(p) { covered = true; break }
            if !covered { return w.id }
        }
        return 0
    }
    // 앉은 창의 위치 (없어졌거나 가려졌으면 nil)
    static func perch(_ id: CGWindowID, cx: CGFloat) -> NSRect? {
        let ws = windows()
        guard let i = ws.firstIndex(where: { $0.id == id }) else { return nil }
        let r = ws[i].rect
        if isMaximized(r) { return nil }
        let p = NSPoint(x: max(r.minX + 2, min(cx, r.maxX - 2)), y: r.maxY - 2)
        for j in 0..<i where ws[j].rect.contains(p) { return nil }
        return r
    }
}

// ---------------- 오목이 그림 ----------------
final class BirdView: NSView {
    var image: NSImage?
    var flip = false
    weak var bird: Bird?
    var onClick: (() -> Void)?
    override var isFlipped: Bool { return false }
    override func draw(_ dirtyRect: NSRect) {
        guard let img = image else { return }
        NSGraphicsContext.current?.imageInterpolation = .none
        if flip {
            NSGraphicsContext.saveGraphicsState()
            let t = NSAffineTransform(); t.translateX(by: bounds.width, yBy: 0); t.scaleX(by: -1, yBy: 1); t.concat()
            img.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
        } else {
            img.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1)
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
    }
    override func mouseDown(with e: NSEvent) { bird?.mouseDown(e) }
    override func mouseDragged(with e: NSEvent) { bird?.mouseDragged(e) }
    override func mouseUp(with e: NSEvent) { if let b = bird { b.mouseUp(e) } else { onClick?() } }
    override func mouseMoved(with e: NSEvent) { bird?.mouseMoved(e) }
    override func rightMouseDown(with e: NSEvent) { NSMenu.popUpContextMenu(App.shared.menu, with: e, for: self) }
}

final class ImageWin {
    let win: FloatPanel
    let view = BirdView()
    init(level: NSWindow.Level) {
        win = FloatPanel(size: NSSize(width: 10, height: 10), level: level)
        win.contentView = view
    }
}

// ---------------- 오목이 ----------------
final class Bird {
    let win: FloatPanel
    let view = BirdView()
    var frames: [String: NSImage] = [:]
    var frameDir = ""
    let flapSeq = ["flap1", "flap2", "flap3", "flap4", "flap5", "flap6", "flap7", "flap8"]
    let blinkSeq = ["blink2", "blink3", "blink3", "blink2"]
    var size = NSSize(width: 147, height: 135)

    var state = "idle"
    var dir: CGFloat = 1
    var x: CGFloat = 0, y: CGFloat = 0, vy: CGFloat = 0
    var wait = 60, tick = 0, anim = 0
    var hop: CGFloat = 0
    var blinkCd = 80, blinkIdx = -1
    var flyT = 0, flyLen = 40
    var down = false, moved = false
    var downPt = NSPoint.zero, off = NSPoint.zero
    var perchID: CGWindowID = 0
    var perchLeft: CGFloat? = nil
    var hidden = false
    var home = false
    var homeAnim = 0
    var goFrom = NSPoint.zero, goT = 0
    var lastUse = Date()
    var wander = true

    // 둥지 · 하트 · 집중 표시
    let nest = ImageWin(level: .normal)
    var nestImgs: [String: NSImage] = [:]
    var hearts: [(w: ImageWin, life: Int, x: CGFloat, y: CGFloat, vx: CGFloat)] = []
    let pill: FloatPanel
    let pillLabel = NSTextField(labelWithString: "")
    // 쓰다듬기
    var petLastX: CGFloat = 0, petDir: CGFloat = 0, petFlips = 0, petT0 = Date.distantPast, petCd = Date.distantPast

    init() {
        win = FloatPanel(size: NSSize(width: 147, height: 135), level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1))
        pill = FloatPanel(size: NSSize(width: 92, height: 24), level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1))
        win.contentView = view
        view.bird = self
        let pv = NSView(frame: NSRect(x: 0, y: 0, width: 92, height: 24))
        pv.wantsLayer = true
        pv.layer?.cornerRadius = 12
        pv.layer?.backgroundColor = NSColor(calibratedRed: 59 / 255, green: 82 / 255, blue: 196 / 255, alpha: 1).cgColor
        pillLabel.frame = NSRect(x: 0, y: 3, width: 92, height: 17)
        pillLabel.alignment = .center
        pillLabel.textColor = .white
        pillLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .bold)
        pv.addSubview(pillLabel)
        pill.contentView = pv
        nest.view.onClick = { [weak self] in
            guard let self = self else { return }
            if self.home { self.wake() } else { self.lastUse = Date(); self.goHome() }
        }
        let heart = Bird.heartImage()
        for _ in 0..<3 {
            let h = ImageWin(level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1))
            h.view.image = heart
            h.win.setContentSize(NSSize(width: 27, height: 24))
            h.win.ignoresMouseEvents = true
            hearts.append((w: h, life: 0, x: 0, y: 0, vx: 0))
        }
    }

    static func heartImage() -> NSImage {
        let pat = [".XX...XX.", "XXXX.XXXX", "XWXXXXXXX", "XXXXXXXXX", ".XXXXXXX.", "..XXXXX..", "...XXX...", "....X...."]
        let img = NSImage(size: NSSize(width: 27, height: 24))
        img.lockFocus()
        for (r, row) in pat.enumerated() {
            for (c, ch) in row.enumerated() {
                if ch == "." { continue }
                (ch == "W" ? NSColor(calibratedRed: 1, green: 0.92, blue: 0.94, alpha: 1) : NSColor(calibratedRed: 1, green: 99 / 255, blue: 125 / 255, alpha: 1)).setFill()
                NSRect(x: c * 3, y: 24 - (r + 1) * 3, width: 3, height: 3).fill()
            }
        }
        img.unlockFocus()
        return img
    }

    // ---- 그림 불러오기 ----
    func seasonDir(seasonal: Bool) -> URL {
        let m = Calendar.current.component(.month, from: Date())
        let x = Paths.sprites.appendingPathComponent("xmas", isDirectory: true)
        if seasonal && m == 12 && FileManager.default.fileExists(atPath: x.appendingPathComponent("blink1.png").path) { return x }
        return Paths.sprites
    }
    func loadLook(scale: CGFloat, opacity: CGFloat, seasonal: Bool) {
        let dir = seasonDir(seasonal: seasonal)
        frameDir = dir.path
        for n in ["blink1", "blink2", "blink3", "blink4"] + flapSeq {
            frames[n] = loadImage(dir.appendingPathComponent(n + ".png")) ?? loadImage(Paths.sprites.appendingPathComponent(n + ".png"))
        }
        for n in ["nest_empty", "nest_sleep1", "nest_sleep2"] { nestImgs[n] = loadImage(Paths.sprites.appendingPathComponent(n + ".png")) }
        let sc = max(0.5, min(1.6, scale))
        let base = frames["blink1"]?.size ?? NSSize(width: 147, height: 135)
        size = NSSize(width: (base.width * sc).rounded(), height: (base.height * sc).rounded())
        win.setContentSize(size)
        win.alphaValue = max(0.3, min(1, opacity))
        if let ne = nestImgs["nest_empty"] {
            nest.win.setContentSize(NSSize(width: (ne.size.width * sc).rounded(), height: (ne.size.height * sc).rounded()))
            nest.view.image = home ? nestImgs["nest_sleep1"] : ne
            nest.view.needsDisplay = true
            placeNest()
        }
        setFrame("blink1")
        if home { let s = nestSeat(); x = s.x; y = s.y; win.setFrameOrigin(NSPoint(x: x, y: y)) }
    }
    func seasonCheck(seasonal: Bool, scale: CGFloat, opacity: CGFloat) {
        if seasonDir(seasonal: seasonal).path != frameDir { loadLook(scale: scale, opacity: opacity, seasonal: seasonal) }
    }

    func setFrame(_ n: String) {
        let img = frames[n]
        let f = dir < 0
        if view.image !== img || view.flip != f { view.image = img; view.flip = f; view.needsDisplay = true }
    }

    // ---- 시작 ----
    func start() {
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        x = vf.maxX - size.width - 140
        y = vf.minY - 2
        win.setFrameOrigin(NSPoint(x: x, y: y))
        win.orderFrontRegardless()
        placeNest()
        nest.win.orderFrontRegardless()
    }

    // ---- 움직임 ----
    func screenVF() -> NSRect { return screenFor(point: NSPoint(x: x + size.width / 2, y: y + size.height / 2)).visibleFrame }
    func startAlert(_ ticks: Int) {
        if home || ["drag", "fall", "gohome", "home"].contains(state) { return }
        state = "alert"; wait = ticks; anim = 0
    }
    func pickNext(quickOpen: Bool, focusing: Bool) {
        anim = 0
        if quickOpen || focusing || !wander { state = "idle"; wait = wander ? 60 : 200; return }
        let r = Int.random(in: 0..<100)
        if r < 55 { state = "walk"; wait = Int.random(in: 50..<160); dir = Bool.random() ? -1 : 1 }
        else if r < 70 { state = "fly"; flyT = 0; flyLen = Int.random(in: 30..<55); dir = Bool.random() ? -1 : 1 }
        else { state = "idle"; wait = Int.random(in: 60..<220) }
    }

    func step(quickOpen: Bool, focusing: Bool) {
        tick += 1
        if home || state == "gohome" { tickHome(); tickHearts(); return }
        let vf = screenVF()
        var ground = vf.minY - 2
        var minX = vf.minX, maxX = vf.maxX - size.width
        if perchID != 0 && state != "drag" {
            var pr: NSRect? = nil
            if tick % 3 == 0 || perchLeft == nil { pr = WinList.perch(perchID, cx: x + size.width / 2); lastPerch = pr }
            else { pr = lastPerch }
            if let r = pr {
                if let pl = perchLeft { let dx = r.minX - pl; if dx != 0 { x += dx } }
                perchLeft = r.minX
                ground = r.maxY - 3
                minX = r.minX - size.width * 0.3; maxX = max(minX, r.maxX - size.width * 0.7)
            } else {
                perchID = 0; perchLeft = nil; lastPerch = nil
                if state != "fall" { state = "fall"; vy = 0; anim = 0 }
            }
        }
        switch state {
        case "idle":
            y = ground
            if blinkIdx >= 0 {
                anim += 1
                if anim % 3 == 0 { blinkIdx += 1 }
                if blinkIdx >= blinkSeq.count { blinkIdx = -1; setFrame("blink1") } else { setFrame(blinkSeq[blinkIdx]) }
            } else {
                setFrame("blink1")
                blinkCd -= 1
                if blinkCd <= 0 { blinkIdx = 0; anim = 0; blinkCd = Int.random(in: 50..<150) }
            }
            wait -= 1
            if wait <= 0 && blinkIdx < 0 { pickNext(quickOpen: quickOpen, focusing: focusing) }
        case "walk":
            x += dir * 1.8
            hop += 0.32
            y = ground + abs(sin(hop)) * 8
            if x <= minX { x = minX; dir = 1 }
            if x >= maxX { x = maxX; dir = -1 }
            setFrame(abs(sin(hop)) > 0.5 ? "blink4" : "blink1")
            wait -= 1
            if wait <= 0 { state = "idle"; wait = Int.random(in: 40..<160); y = ground }
        case "fly":
            flyT += 1
            let p = CGFloat(flyT) / CGFloat(flyLen)
            x += dir * 4
            if x <= minX { x = minX; dir = 1 }
            if x >= maxX { x = maxX; dir = -1 }
            y = ground + sin(.pi * min(1, p)) * 70
            setFrame(flapSeq[(flyT / 2) % flapSeq.count])
            if flyT >= flyLen { state = "idle"; wait = Int.random(in: 40..<120); y = ground }
        case "alert":
            anim += 1
            y = ground + abs(sin(CGFloat(anim) * 0.3)) * 10
            setFrame(flapSeq[(anim / 2) % flapSeq.count])
            wait -= 1
            if wait <= 0 { state = "idle"; wait = 120; y = ground }
        case "drag":
            anim += 1
            setFrame(flapSeq[(anim / 2) % flapSeq.count])
        case "fall":
            let prevFeet = y
            vy -= 1.4
            y += vy
            anim += 1
            setFrame(flapSeq[(anim / 2) % flapSeq.count])
            if perchID == 0 && vy < 0 {
                let hit = WinList.findLanding(cx: x + size.width / 2, fromFeet: prevFeet + 6, toFeet: y - 2)
                if hit != 0, let r = WinList.perch(hit, cx: x + size.width / 2) {
                    perchID = hit; perchLeft = r.minX; lastPerch = r
                    y = r.maxY - 3; vy = 0; state = "idle"; wait = 80
                    break
                }
            }
            if y <= ground { y = ground; vy = 0; state = "idle"; wait = 80 }
        default: break
        }
        if x < minX { x = minX }
        if x > maxX { x = maxX }
        if state != "drag" { win.setFrameOrigin(NSPoint(x: x, y: y)) }
        tickHearts()
    }
    var lastPerch: NSRect? = nil

    // ---- 마우스 ----
    func mouseDown(_ e: NSEvent) {
        lastUse = Date()
        down = true; moved = false
        downPt = NSEvent.mouseLocation
        off = NSPoint(x: downPt.x - win.frame.minX, y: downPt.y - win.frame.minY)
    }
    func mouseDragged(_ e: NSEvent) {
        guard down else { return }
        let c = NSEvent.mouseLocation
        if !moved && abs(c.x - downPt.x) + abs(c.y - downPt.y) > 5 {
            moved = true; state = "drag"; anim = 0; perchID = 0; perchLeft = nil
        }
        if moved {
            x = c.x - off.x; y = c.y - off.y
            win.setFrameOrigin(NSPoint(x: x, y: y))
        }
    }
    func mouseUp(_ e: NSEvent) {
        down = false
        if moved { state = "fall"; vy = 0; moved = false; return }
        if App.shared.bubble.sticky { App.shared.bubble.hide(); return }
        App.shared.notebook.toggle()
        startAlert(20)
    }
    func mouseMoved(_ e: NSEvent) {
        if down || home || ["drag", "fall", "gohome"].contains(state) { return }
        let c = NSEvent.mouseLocation
        let dx = c.x - petLastX
        if abs(dx) < 4 { return }
        let d: CGFloat = dx > 0 ? 1 : -1
        let now = Date()
        if now.timeIntervalSince(petT0) > 1.6 { petFlips = 0; petT0 = now }
        if petDir != 0 && d != petDir { petFlips += 1 }
        petDir = d; petLastX = c.x
        if petFlips >= 5 && now > petCd {
            petFlips = 0; petCd = now.addingTimeInterval(4)
            lastUse = now
            Core.shared.call("pet")
        }
    }

    // ---- 하트 ----
    func spawnHearts() {
        for i in 0..<hearts.count {
            hearts[i].life = 28 + i * 5
            hearts[i].x = win.frame.minX + size.width * (0.35 + 0.15 * CGFloat(i)) + CGFloat.random(in: -6...6)
            hearts[i].y = win.frame.minY + size.height * 0.7 - CGFloat(i) * 6
            hearts[i].vx = CGFloat.random(in: -0.5...0.5)
            hearts[i].w.win.setFrameOrigin(NSPoint(x: hearts[i].x, y: hearts[i].y))
            hearts[i].w.win.orderFrontRegardless()
        }
    }
    func tickHearts() {
        for i in 0..<hearts.count where hearts[i].life > 0 {
            hearts[i].life -= 1
            hearts[i].y += 1.6; hearts[i].x += hearts[i].vx
            hearts[i].w.win.setFrameOrigin(NSPoint(x: hearts[i].x, y: hearts[i].y))
            if hearts[i].life <= 0 { hearts[i].w.win.orderOut(nil) }
        }
    }

    // ---- 집중 표시 ----
    func setPill(_ text: String, _ mode: String) {
        if text.isEmpty || hidden || home { pill.orderOut(nil); return }
        pillLabel.stringValue = text
        pill.contentView?.layer?.backgroundColor = (mode == "focus" ? NSColor(calibratedRed: 59 / 255, green: 82 / 255, blue: 196 / 255, alpha: 1) : NSColor(calibratedRed: 15 / 255, green: 140 / 255, blue: 112 / 255, alpha: 1)).cgColor
        placePill()
        if !pill.isVisible { pill.orderFrontRegardless() }
    }
    func placePill() {
        if !pill.isVisible && pillLabel.stringValue.isEmpty { return }
        let f = win.frame
        var p = NSPoint(x: f.midX - 46, y: f.maxY - 28)
        if App.shared.bubble.visible { p = NSPoint(x: f.maxX - 20, y: f.minY + f.height * 0.6) }
        pill.setFrameOrigin(p)
    }

    // ---- 둥지 ----
    func placeNest() {
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let s = nest.win.frame.size
        nest.win.setFrameOrigin(NSPoint(x: vf.maxX - s.width - 16, y: vf.minY - 6))
    }
    func nestSeat() -> NSPoint {
        let n = nest.win.frame
        return NSPoint(x: n.midX - size.width / 2, y: n.maxY - n.height * 0.62 - 10)
    }
    func goHome() {
        if home || state == "gohome" || nestImgs["nest_sleep1"] == nil { return }
        perchID = 0; perchLeft = nil
        goFrom = NSPoint(x: x, y: y); goT = 0
        dir = nestSeat().x >= x ? 1 : -1
        state = "gohome"; anim = 0
        if !App.shared.bubble.visible { App.shared.bubble.show("조금 쉬러 갈게요. 삐요...", seconds: 3, url: "") }
    }
    func arriveHome() {
        home = true; state = "home"; homeAnim = 0
        let s = nestSeat(); x = s.x; y = s.y
        win.setFrameOrigin(s)
        win.orderOut(nil)
        pill.orderOut(nil)
        nest.view.image = nestImgs["nest_sleep1"]; nest.view.needsDisplay = true
    }
    func wake() {
        lastUse = Date()
        if !home { return }
        home = false
        nest.view.image = nestImgs["nest_empty"]; nest.view.needsDisplay = true
        let s = nestSeat(); x = s.x; y = s.y
        dir = -1
        win.setFrameOrigin(s)
        if !hidden { win.orderFrontRegardless() }
        state = "fall"; vy = 14; anim = 0
        x -= 40
    }
    func tickHome() {
        if home {
            homeAnim += 1
            if homeAnim % 20 == 0 {
                nest.view.image = (homeAnim / 20) % 2 == 0 ? nestImgs["nest_sleep1"] : nestImgs["nest_sleep2"]
                nest.view.needsDisplay = true
            }
            return
        }
        if state == "gohome" {
            goT += 1
            let s = nestSeat()
            let p = min(1, CGFloat(goT) / 45)
            let e = p * p * (3 - 2 * p)
            x = goFrom.x + (s.x - goFrom.x) * e
            y = goFrom.y + (s.y - goFrom.y) * e + sin(.pi * p) * 90
            setFrame(flapSeq[(goT / 2) % flapSeq.count])
            win.setFrameOrigin(NSPoint(x: x, y: y))
            if p >= 1 { arriveHome() }
        }
    }
    // 10분 (밤엔 3분) 동안 안 쓰면 집으로
    func checkIdleHome(quickOpen: Bool, notebookOpen: Bool, focusRunning: Bool) {
        if home || hidden || quickOpen || notebookOpen || focusRunning || App.shared.bubble.sticky { return }
        if !["idle", "walk"].contains(state) { return }
        let h = Calendar.current.component(.hour, from: Date())
        let limit: TimeInterval = (h >= 22 || h < 6) ? 180 : 600
        if Date().timeIntervalSince(lastUse) >= limit { goHome() }
    }

    func setHidden(_ h: Bool) {
        hidden = h
        if h { win.orderOut(nil); App.shared.bubble.hide(); nest.win.orderOut(nil); pill.orderOut(nil) }
        else { nest.win.orderFrontRegardless(); if !home { win.orderFrontRegardless() } }
    }
}
