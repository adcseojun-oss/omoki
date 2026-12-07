import Cocoa

let inkColor = NSColor(calibratedRed: 58 / 255, green: 53 / 255, blue: 50 / 255, alpha: 1)
let mutedColor = NSColor(calibratedRed: 100 / 255, green: 107 / 255, blue: 122 / 255, alpha: 1)
let trackColor = NSColor(calibratedRed: 233 / 255, green: 236 / 255, blue: 243 / 255, alpha: 1)
let accentColor = NSColor(calibratedRed: 66 / 255, green: 99 / 255, blue: 235 / 255, alpha: 1)
let okColor = NSColor(calibratedRed: 15 / 255, green: 159 / 255, blue: 127 / 255, alpha: 1)
let errColor = NSColor(calibratedRed: 217 / 255, green: 61 / 255, blue: 66 / 255, alpha: 1)

// 오목이 말풍선
final class BubbleView: NSView {
    var text = ""
    var onClick: (() -> Void)?
    static let font = NSFont.systemFont(ofSize: 13)
    override var isFlipped: Bool { return true }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 1.5, dy: 1.5)
        let path = NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14)
        NSColor.white.setFill(); path.fill()
        inkColor.setStroke(); path.lineWidth = 2; path.stroke()
        let para = NSMutableParagraphStyle(); para.lineSpacing = 2
        let attrs: [NSAttributedString.Key: Any] = [.font: BubbleView.font, .foregroundColor: NSColor(calibratedRed: 43 / 255, green: 37 / 255, blue: 34 / 255, alpha: 1), .paragraphStyle: para]
        (text as NSString).draw(with: NSRect(x: 14, y: 10, width: bounds.width - 28, height: bounds.height - 20), options: [.usesLineFragmentOrigin], attributes: attrs)
    }
    override func mouseUp(with event: NSEvent) { onClick?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    static func measure(_ s: String) -> NSSize {
        let para = NSMutableParagraphStyle(); para.lineSpacing = 2
        let r = (s as NSString).boundingRect(with: NSSize(width: 262, height: 2000), options: [.usesLineFragmentOrigin], attributes: [.font: font, .paragraphStyle: para])
        return NSSize(width: ceil(min(262, r.width)) + 2, height: ceil(r.height) + 2)
    }
}

final class Bubble {
    let win: FloatPanel
    let view = BubbleView()
    var ticks = 0          // 남은 틱 (25틱 = 1초), -1 이면 눌러야 닫힘
    var url = ""
    var visible: Bool { return win.isVisible }
    var sticky: Bool { return win.isVisible && ticks < 0 }

    init() {
        win = FloatPanel(size: NSSize(width: 200, height: 60), level: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2))
        win.contentView = view
        view.onClick = { [weak self] in
            guard let self = self else { return }
            let u = self.url
            self.hide()
            if !u.isEmpty { Core.shared.bubbleClick(u) }
        }
    }

    func show(_ text: String, seconds: Double, url: String) {
        if App.shared.bird.hidden { return }
        var t = text
        if t.count > 240 { t = String(t.prefix(237)) + "..." }
        view.text = t
        let sz = BubbleView.measure(t)
        win.setContentSize(NSSize(width: sz.width + 28, height: sz.height + 22))
        self.url = url
        ticks = seconds <= 0 ? -1 : Int(seconds * 25)
        place()
        view.needsDisplay = true
        if !win.isVisible { win.orderFrontRegardless() }
    }
    func hide() { win.orderOut(nil); ticks = 0; url = "" }

    func place() {
        let b = App.shared.bird.win.frame
        let vf = screenFor(point: NSPoint(x: b.midX, y: b.midY)).visibleFrame
        let w = win.frame.width, h = win.frame.height
        var x = b.midX - w / 2
        x = max(vf.minX + 4, min(x, vf.maxX - w - 4))
        var y = b.maxY - 6
        if y + h > vf.maxY { y = b.minY - h }
        win.setFrameOrigin(NSPoint(x: x, y: y))
    }

    func tick() {
        if !win.isVisible { return }
        place()
        if ticks > 0 { ticks -= 1; if ticks == 0 { hide() } }
    }
}
