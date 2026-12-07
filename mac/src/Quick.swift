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
    let defFoot = "Enter 등록 · Esc 닫기 · / 바로가기·명령 · = 계산"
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
    func hide() { closeAt = nil; win.orderOut(nil) }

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
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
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
