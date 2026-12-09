#if os(macOS)
// Nearby parties use AppKit and CoreBluetooth, so they are part of the Mac app only.
import Cocoa

/// Each transfer has two halves. The source dissolves before the destination materializes.
struct BeamPresence {
    static let duration = 0.65
    private struct Sweep {
        let start: Double
        let from: Double
        let to: Double
    }
    private let initial: Double
    private var sweeps = [Sweep]()

    init(visible: Bool) { initial = visible ? 1 : 0 }

    func value(at now: Double) -> Double {
        guard let sweep = sweeps.last(where: { $0.start <= now }) else { return initial }
        return sweep.from + (sweep.to - sweep.from) * smoothstep((now - sweep.start) / Self.duration)
    }

    mutating func beam(visible: Bool, at time: Double) {
        let from = value(at: time)
        sweeps.removeAll { $0.start >= time }
        sweeps.append(Sweep(start: time, from: from, to: visible ? 1 : 0))
    }

    func draw(in g: CGContext, now: Double, body: () -> Void) {
        let amount = value(at: now)
        guard amount > 0 else { return }
        guard amount < 1 else { body(); return }
        let flare = sin(.pi * amount)
        let height = PetCanvas.size.height
        g.saveGState()
        g.setFillColor(NSColor(hex: 0x73efef, alpha: 0.14 * flare).cgColor)
        g.fill(CGRect(x: 28, y: 4, width: 144, height: height))
        for i in 0..<13 {
            let y = (now * 130 + Double(i * 37)).truncatingRemainder(dividingBy: height)
            g.setFillColor(NSColor(hex: 0xbaffff, alpha: flare * 0.8).cgColor)
            g.fill(CGRect(x: 32 + (i * 47) % 134, y: Int(y), width: 3, height: 7))
        }
        g.saveGState()
        let edge = (1 - amount) * height
        g.clip(to: CGRect(x: 0, y: edge, width: 200, height: height - edge))
        g.setAlpha(0.45 + 0.55 * amount)
        body()
        g.restoreGState()
        Draw.ellipse(g, 100, edge, 150 * flare + 4, 5, fill: NSColor(hex: 0xc3ffff, alpha: flare))
        g.restoreGState()
    }
}

final class PartyVisitor: NSView {
    let panel: NSPanel
    var sprite: CGImage?
    var presence = BeamPresence(visible: false)
    let slot: Int

    init(slot: Int) {
        self.slot = slot
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init(frame: .zero)
        panel.contentView = self
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    required init?(coder: NSCoder) { fatalError() }

    func position(by host: NSWindow) {
        guard let screen = host.screen ?? NSScreen.main else { return }
        let stage = screen.visibleFrame, size = host.frame.size
        // Fill the row on either side of the host, then use the next row on smaller displays.
        let stride = max(1, size.width * 0.85)
        let left = max(0, Int((host.frame.minX - stage.minX) / stride))
        let right = max(0, Int((stage.maxX - host.frame.maxX) / stride))
        let columns = left + right + 1
        let seat = slot + 1
        let column = seat % columns, row = seat / columns
        let dx = column <= left ? -column : column - left
        let x = min(stage.maxX - size.width, max(stage.minX, host.frame.minX + CGFloat(dx) * stride))
        let up = host.frame.minY + CGFloat(row) * size.height
        let y = up + size.height <= stage.maxY ? up : max(stage.minY, host.frame.minY - CGFloat(row) * size.height)
        let frame = NSRect(origin: CGPoint(x: x, y: y), size: size)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.clear(bounds)
        guard let sprite else { return }
        g.saveGState()
        let canvas = CGRect(origin: .zero, size: PetCanvas.size)
        g.scaleBy(x: bounds.width / canvas.width, y: bounds.height / canvas.height)
        g.interpolationQuality = .none
        presence.draw(in: g, now: ProcessInfo.processInfo.systemUptime) { g.draw(sprite, in: canvas) }
        g.restoreGState()
    }

    func dismiss() {
        panel.orderOut(nil)
        panel.contentView = nil
    }
}
#endif
