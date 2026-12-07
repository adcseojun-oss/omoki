import Cocoa

// 빠른 입력 말풍선 (오목이 위에 뜨는 작은 입력창)
final class QuickView: NSView {
    var tail: CGFloat = 190
    static let W: CGFloat = 380, cardH: CGFloat = 108, tailH: CGFloat = 12
    override var isFlipped: Bool { return true }
    func path() -> NSBezierPath {
        let r: CGFloat = 14, x: CGFloat = 1.5, y: CGFloat = 1.5, w = QuickView.W - 3, h = QuickView.cardH - 3
        let p = NSBezierPath()
        p.move(to: NSPoint(x: x + r, y: y))
        p.line(to: NSPoint(x: x + w - r, y: y))
        p.appendArc(withCenter: NSPoint(x: x + w - r, y: y + r), radius: r, startAngle: 270, endAngle: 360)
        p.line(to: NSPoint(x: x + w, y: y + h - r))
        p.appendArc(withCenter: NSPoint(x: x + w - r, y: y + h - r), radius: r, startAngle: 0, endAngle: 90)
        p.line(to: NSPoint(x: tail + 11, y: y + h))
        p.line(to: NSPoint(x: tail, y: y + h + QuickView.tailH - 1))
        p.line(to: NSPoint(x: tail - 11, y: y + h))
        p.line(to: NSPoint(x: x + r, y: y + h))
        p.appendArc(withCenter: NSPoint(x: x + r, y: y + h - r), radius: r, startAngle: 90, endAngle: 180)
        p.line(to: NSPoint(x: x, y: y + r))
        p.appendArc(withCenter: NSPoint(x: x + r, y: y + r), radius: r, startAngle: 180, endAngle: 270)
        p.close()
        return p
    }
    override func draw(_ dirtyRect: NSRect) {
        let p = path()
        NSColor.white.setFill(); p.fill()
        inkColor.setStroke(); p.lineWidth = 2; p.stroke()
        let seg = NSBezierPath(roundedRect: NSRect(x: 14, y: 52, width: 150, height: 26), xRadius: 8, yRadius: 8)
        trackColor.setFill(); seg.fill()
    }
}

final class ClickLabel: NSTextField {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }
}

final class RoundButton: NSView {
    var kind = "add"
    var onClick: (() -> Void)?
    override var isFlipped: Bool { return true }
    override func draw(_ dirtyRect: NSRect) {
        let circle = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.5, dy: 0.5))
        (kind == "add" ? accentColor : trackColor).setFill(); circle.fill()
        let fg = kind == "add" ? NSColor.white : inkColor
        fg.setStroke()
        let p = NSBezierPath(); p.lineWidth = 2.2; p.lineCapStyle = .round
        if kind == "add" {
            p.move(to: NSPoint(x: 17, y: 10)); p.line(to: NSPoint(x: 17, y: 24))
            p.move(to: NSPoint(x: 10, y: 17)); p.line(to: NSPoint(x: 24, y: 17))
            p.stroke()
        } else {
            let mic = NSBezierPath(roundedRect: NSRect(x: 13, y: 7, width: 8, height: 13), xRadius: 4, yRadius: 4)
            mic.lineWidth = 2.2; mic.stroke()
            p.appendArc(withCenter: NSPoint(x: 17, y: 16), radius: 7, startAngle: 0, endAngle: 180, clockwise: false)
            p.move(to: NSPoint(x: 17, y: 23)); p.line(to: NSPoint(x: 17, y: 27))
            p.stroke()
        }
    }
    override func mouseUp(with event: NSEvent) { onClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }
}

final class Quick: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    let win: FloatPanel
    let view = QuickView(frame: NSRect(x: 0, y: 0, width: QuickView.W, height: QuickView.cardH + QuickView.tailH))
    let field = NSTextField()
    let preview = NSTextField(labelWithString: "")
    let foot = NSTextField(labelWithString: "")
    var kindLabels: [String: ClickLabel] = [:]
    var kind = ""            // 사용자가 직접 고른 종류 ("" = 자동)
    var isAction = false
    var closeAt: Date? = nil
    var idleAt = Date.distantFuture
    var prevApp: NSRunningApplication?
    let defFoot = "Enter 등록 · Esc 닫기 · / 명령 목록 · = 계산"
    let slash = SlashMenu()
    var visible: Bool { return win.isVisible }

    override init() {
        win = FloatPanel(size: NSSize(width: QuickView.W, height: QuickView.cardH + QuickView.tailH), level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3), key: true)
        super.init()
        win.contentView = view
        win.delegate = self
        field.frame = NSRect(x: 18, y: 15, width: 262, height: 26)
        field.isBordered = false; field.drawsBackground = false; field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 15)
        field.textColor = inkColor
        field.placeholderString = "무엇이든 말해 보세요 · 카톡 켜줘 · 오늘 일정 뭐야"
        field.delegate = self
        field.cell?.usesSingleLineMode = true
        field.cell?.isScrollable = true
        view.addSubview(field)
        let mic = RoundButton(frame: NSRect(x: 288, y: 12, width: 34, height: 34)); mic.kind = "mic"
        mic.onClick = { [weak self] in self?.dictate() }
        let add = RoundButton(frame: NSRect(x: 330, y: 12, width: 34, height: 34)); add.kind = "add"
        add.onClick = { [weak self] in self?.submit() }
        view.addSubview(mic); view.addSubview(add)
        var kx: CGFloat = 17
        for (k, t) in [("todo", "할 일"), ("event", "일정"), ("memo", "메모")] {
            let l = ClickLabel(labelWithString: t)
            l.frame = NSRect(x: kx, y: 55, width: 46, height: 20)
            l.alignment = .center
            l.font = NSFont.systemFont(ofSize: 11.5)
            l.textColor = mutedColor
            l.drawsBackground = true
            l.backgroundColor = trackColor
            l.wantsLayer = true; l.layer?.cornerRadius = 6
            l.onClick = { [weak self] in self?.kind = k; self?.updatePreview(); self?.win.makeFirstResponder(self?.field) }
            kindLabels[k] = l
            view.addSubview(l)
            kx += 48
        }
        preview.frame = NSRect(x: 172, y: 57, width: 196, height: 18)
        preview.font = NSFont.boldSystemFont(ofSize: 11.5)
        preview.lineBreakMode = .byTruncatingTail
        view.addSubview(preview)
        foot.frame = NSRect(x: 14, y: 84, width: 352, height: 16)
        foot.font = NSFont.systemFont(ofSize: 11)
        foot.alignment = .center
        foot.textColor = mutedColor
        foot.stringValue = defFoot
        view.addSubview(foot)
        slash.onPick = { [weak self] it in self?.pickSlash(it) }
    }
    func pickSlash(_ it: SlashItem) {
        slash.hide()
        field.stringValue = it.s
        win.makeFirstResponder(field)
        field.currentEditor()?.selectedRange = NSRange(location: (it.s as NSString).length, length: 0)
        updatePreview()
        if !it.s.hasSuffix(" ") { submit() }
    }

    // ---- 위치 ----
    func place() {
        let b = App.shared.bird.win.frame
        let vf = screenFor(point: NSPoint(x: b.midX, y: b.midY)).visibleFrame
        let W = QuickView.W, H = QuickView.cardH + QuickView.tailH
        let px = max(vf.minX + 4, min(b.midX - W / 2, vf.maxX - W - 4))
        let py = min(vf.maxY - H - 4, b.maxY - 8)
        let tail = max(28, min(W - 28, b.midX - px))
        if tail != view.tail { view.tail = tail; view.needsDisplay = true }
        if win.frame.origin != NSPoint(x: px, y: py) { win.setFrameOrigin(NSPoint(x: px, y: py)) }
        if slash.open { slash.place(win.frame) }
    }

    func open() {
        if !win.isVisible {
            let front = NSWorkspace.shared.frontmostApplication
            prevApp = (front?.processIdentifier == ProcessInfo.processInfo.processIdentifier) ? nil : front
            field.stringValue = ""; kind = ""; isAction = false
            foot.textColor = mutedColor; foot.stringValue = defFoot
            updatePreview()
        }
        place()
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
        win.makeFirstResponder(field)
        closeAt = nil
        idleAt = Date().addingTimeInterval(90)
    }
    func hide() { closeAt = nil; slash.hide(); win.orderOut(nil) }

    func tick() {
        guard win.isVisible else { return }
        place()
        if let c = closeAt, Date() >= c { hide(); return }
        if field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty && Date() >= idleAt { hide() }
    }

    // ---- 미리보기 ----
    func updatePreview() {
        let text = field.stringValue
        let r = jsonObject(Core.shared.quickPreview(text, kind))
        isAction = (r["action"] as? Bool) ?? false
        let k = isAction ? "" : ((r["kind"] as? String) ?? "todo")
        for (key, l) in kindLabels {
            if key == k && !text.trimmingCharacters(in: .whitespaces).isEmpty || (key == "todo" && k.isEmpty && !isAction && text.isEmpty) {
                l.backgroundColor = .white; l.textColor = inkColor; l.font = NSFont.boldSystemFont(ofSize: 11.5)
            } else {
                l.backgroundColor = trackColor; l.textColor = mutedColor; l.font = NSFont.systemFont(ofSize: 11.5)
            }
        }
        preview.stringValue = (r["label"] as? String) ?? ""
        preview.textColor = ((r["color"] as? String) == "muted") ? mutedColor : accentColor
        if closeAt == nil {
            foot.textColor = mutedColor
            let hint = (r["hint"] as? String) ?? ""
            foot.stringValue = (isAction && !hint.isEmpty) ? hint : defFoot
        }
    }
    func controlTextDidChange(_ obj: Notification) {
        idleAt = Date().addingTimeInterval(90)
        updatePreview()
        slash.update(field.stringValue, anchor: win.frame)
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if slash.open {
            if sel == #selector(NSResponder.moveDown(_:)) { slash.move(1); return true }
            if sel == #selector(NSResponder.moveUp(_:)) { slash.move(-1); return true }
            if sel == #selector(NSResponder.pageDown(_:)) || sel == #selector(NSResponder.scrollPageDown(_:)) { slash.move(6); return true }
            if sel == #selector(NSResponder.pageUp(_:)) || sel == #selector(NSResponder.scrollPageUp(_:)) { slash.move(-6); return true }
            if sel == #selector(NSResponder.insertNewline(_:)) || sel == #selector(NSResponder.insertTab(_:)) { if let it = slash.current() { pickSlash(it) }; return true }
            if sel == #selector(NSResponder.cancelOperation(_:)) { slash.dismissed = field.stringValue; slash.hide(); return true }
        }
        if sel == #selector(NSResponder.insertNewline(_:)) { submit(); return true }
        if sel == #selector(NSResponder.cancelOperation(_:)) { hide(); return true }
        return false
    }
    func windowDidResignKey(_ notification: Notification) {
        // 다른 곳을 누르면 (입력 중이 아닐 때) 조용히 닫기
        if field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty { hide() }
    }

    // ---- 등록 ----
    func submit() {
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return }
        let r = jsonObject(Core.shared.quickSubmit(text, kind))
        let msg = (r["message"] as? String) ?? ""
        if (r["fail"] as? Bool) == true { foot.textColor = errColor; foot.stringValue = msg; return }
        field.stringValue = ""; kind = ""
        if let form = r["form"] as? [String: Any] {
            hide()
            _ = Core.shared.api("/api/open", jsonString(["what": "notebook-event", "form": form]))
            return
        }
        if (r["hide"] as? Bool) == true {
            let paste = (r["paste"] as? Bool) == true
            hide()
            if paste { pasteToPrev() }
            else if !msg.isEmpty { App.shared.bubble.show(msg, seconds: 3, url: "") }
            return
        }
        updatePreview()
        foot.textColor = okColor
        foot.stringValue = msg
        closeAt = Date().addingTimeInterval(isAction ? 1.6 : 1.1)
    }

    func pasteToPrev() {
        let app = prevApp
        app?.activate(options: [])
        if !Sys.shared.axTrusted() {
            App.shared.bubble.show("상용구를 복사해 뒀어요. ⌘V 로 붙여 넣으세요.\n(바로 붙여넣기는 설정에서 손쉬운 사용 권한을 켜면 돼요)", seconds: 5, url: "")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { Sys.shared.pasteCmdV() }
    }

    func dictate() {
        win.makeKeyAndOrderFront(nil)
        win.makeFirstResponder(field)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
        }
    }
}

// ---------- / 를 치면 뜨는 명령 목록 ----------
struct SlashItem { let g: String; let t: String; let s: String; let d: String }
struct SlashRow { let head: Bool; let text: String; let sub: String; let idx: Int }

final class SlashView: NSView {
    static let rowH: CGFloat = 32, headH: CGFloat = 22, footH: CGFloat = 30
    var rows: [SlashRow] = []
    var sel = 0
    var hover = -1
    var top: CGFloat = 0
    var onPick: ((Int) -> Void)?
    let faint = NSColor(calibratedRed: 150 / 255, green: 156 / 255, blue: 170 / 255, alpha: 1)
    let soft = NSColor(calibratedRed: 236 / 255, green: 241 / 255, blue: 255 / 255, alpha: 1)
    override var isFlipped: Bool { return true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    var totalH: CGFloat { return rows.reduce(CGFloat(0)) { $0 + ($1.head ? SlashView.headH : SlashView.rowH) } }
    var viewH: CGFloat { return bounds.height - SlashView.footH }

    override func draw(_ dirtyRect: NSRect) {
        let p = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 12, yRadius: 12)
        NSColor.white.setFill(); p.fill()
        inkColor.setStroke(); p.lineWidth = 2; p.stroke()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: 2, y: 6, width: bounds.width - 4, height: max(0, viewH - 6))).addClip()
        var y: CGFloat = 6 - top
        let ps = NSMutableParagraphStyle(); ps.lineBreakMode = .byTruncatingTail
        for r in rows {
            let h = r.head ? SlashView.headH : SlashView.rowH
            if y + h >= 0 && y <= viewH {
                if r.head {
                    (r.text as NSString).draw(at: NSPoint(x: 16, y: y + 6), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 10.5), .foregroundColor: faint])
                } else {
                    if r.idx == sel || r.idx == hover {
                        soft.setFill()
                        NSBezierPath(roundedRect: NSRect(x: 8, y: y + 2, width: bounds.width - 16, height: h - 4), xRadius: 8, yRadius: 8).fill()
                    }
                    let on = r.idx == sel
                    let ta: [NSAttributedString.Key: Any] = [.font: on ? NSFont.boldSystemFont(ofSize: 13) : NSFont.systemFont(ofSize: 13), .foregroundColor: on ? accentColor : inkColor]
                    let ts = r.text as NSString
                    ts.draw(at: NSPoint(x: 18, y: y + 7), withAttributes: ta)
                    let tw = ts.size(withAttributes: ta).width
                    let sa: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: mutedColor, .paragraphStyle: ps]
                    (r.sub as NSString).draw(in: NSRect(x: 26 + tw, y: y + 9, width: max(0, bounds.width - 44 - tw), height: 16), withAttributes: sa)
                }
            }
            y += h
        }
        NSGraphicsContext.restoreGraphicsState()
        ("↑↓ 고르기 · Enter 선택 · Esc 닫기" as NSString).draw(at: NSPoint(x: 16, y: bounds.height - 22), withAttributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: faint])
    }
    func hit(_ py: CGFloat) -> Int {
        var y: CGFloat = 6 - top
        for r in rows {
            let h = r.head ? SlashView.headH : SlashView.rowH
            if py >= y && py < y + h { return r.head ? -1 : r.idx }
            y += h
        }
        return -1
    }
    func ensureVisible() {
        var y: CGFloat = 0, ylo: CGFloat = 0, prevHead = false
        for r in rows {
            let h = r.head ? SlashView.headH : SlashView.rowH
            if !r.head && r.idx == sel { ylo = prevHead ? y - SlashView.headH : y; break }
            prevHead = r.head
            y += h
        }
        let v = viewH - 6
        if ylo < top { top = ylo }
        if y + SlashView.rowH > top + v { top = y + SlashView.rowH - v }
        top = max(0, min(top, max(0, totalH - v)))
    }
    override func updateTrackingAreas() {
        for t in trackingAreas { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil))
        super.updateTrackingAreas()
    }
    override func mouseMoved(with event: NSEvent) {
        let h = hit(convert(event.locationInWindow, from: nil).y)
        if h != hover { hover = h; needsDisplay = true }
    }
    override func mouseExited(with event: NSEvent) { hover = -1; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { }
    override func mouseUp(with event: NSEvent) {
        let h = hit(convert(event.locationInWindow, from: nil).y)
        if h >= 0 { onPick?(h) }
    }
    override func scrollWheel(with event: NSEvent) {
        top = max(0, min(top - event.scrollingDeltaY, max(0, totalH - (viewH - 6))))
        needsDisplay = true
    }
}

final class SlashMenu {
    let win = FloatPanel(size: NSSize(width: QuickView.W, height: 200), level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 4), key: false)
    let view = SlashView(frame: NSRect(x: 0, y: 0, width: QuickView.W, height: 200))
    var all: [SlashItem] = []
    var list: [SlashItem] = []
    var dismissed: String? = nil
    var open: Bool { return win.isVisible }
    var onPick: ((SlashItem) -> Void)?

    init() {
        win.contentView = view
        view.onPick = { [weak self] i in guard let s = self, i < s.list.count else { return }; s.onPick?(s.list[i]) }
    }
    func load() {
        let r = jsonObject(Core.shared.api("/api/slash", "{}"))
        var out: [SlashItem] = []
        for o in (r["items"] as? [[String: Any]]) ?? [] {
            out.append(SlashItem(g: (o["g"] as? String) ?? "", t: (o["t"] as? String) ?? "", s: (o["s"] as? String) ?? "", d: (o["d"] as? String) ?? ""))
        }
        for n in (r["snips"] as? [String]) ?? [] { out.append(SlashItem(g: "상용구", t: n, s: "/" + n, d: "복사해서 붙여 넣어요")) }
        all = out
    }
    static func cho(_ s: String) -> String {
        let c = Array("ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ")
        var o = ""
        for u in s.unicodeScalars {
            let v = Int(u.value)
            if v >= 0xAC00 && v <= 0xD7A3 { o.append(c[(v - 0xAC00) / 588]) } else if u != " " { o.unicodeScalars.append(u) }
        }
        return o
    }
    func filter(_ q: String) -> [SlashItem] {
        let nq = q.lowercased().replacingOccurrences(of: " ", with: "")
        if nq.isEmpty { return all }
        let jamo = nq.unicodeScalars.allSatisfy { $0.value >= 0x3131 && $0.value <= 0x314E }
        return all.filter { it in
            let hay = (it.t + it.s + it.d + it.g).lowercased().replacingOccurrences(of: " ", with: "")
            return hay.contains(nq) || (jamo && SlashMenu.cho(it.t).contains(nq))
        }
    }
    func update(_ text: String, anchor: NSRect) {
        if !text.hasPrefix("/") || text.contains(" ") { dismissed = nil; hide(); return }
        if let d = dismissed, d == text { return }
        dismissed = nil
        if all.isEmpty { load() }
        list = filter(String(text.dropFirst()))
        if list.isEmpty { hide(); return }
        var rows: [SlashRow] = []
        var last = ""
        for (i, it) in list.enumerated() {
            if it.g != last { rows.append(SlashRow(head: true, text: it.g, sub: "", idx: -1)); last = it.g }
            rows.append(SlashRow(head: false, text: it.t, sub: it.d.isEmpty ? it.s : it.d, idx: i))
        }
        view.rows = rows; view.sel = 0; view.top = 0; view.hover = -1
        let h = min(330, view.totalH + SlashView.footH + 6)
        view.frame = NSRect(x: 0, y: 0, width: QuickView.W, height: h)
        win.setContentSize(NSSize(width: QuickView.W, height: h))
        place(anchor)
        view.needsDisplay = true
        if !win.isVisible { win.orderFrontRegardless() }
    }
    func place(_ anchor: NSRect) {
        let h = win.frame.height
        let vf = screenFor(point: NSPoint(x: anchor.midX, y: anchor.midY)).visibleFrame
        var y = anchor.maxY + 6
        if y + h > vf.maxY - 2 { y = anchor.minY - h - 6 }
        let o = NSPoint(x: anchor.minX, y: y)
        if win.frame.origin != o { win.setFrameOrigin(o) }
    }
    func move(_ d: Int) {
        if list.isEmpty { return }
        view.sel = max(0, min(list.count - 1, view.sel + d)); view.ensureVisible(); view.needsDisplay = true
    }
    func current() -> SlashItem? { return view.sel < list.count ? list[view.sel] : nil }
    func hide() { if win.isVisible { win.orderOut(nil) } }
}
