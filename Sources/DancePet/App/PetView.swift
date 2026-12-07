import Cocoa

/// Hosts the current pet: runs the 60 fps loop, draws the pet and handles drag, boop and the right-click menu.
final class PetView: NSView {
    let audio: AudioSource
    let engine = DanceEngine()
    private(set) var pet: Pet
    var scale: CGFloat = 1
    private var timer: Timer?

    init(audio: AudioSource, pet: Pet) {
        self.audio = audio
        self.pet = pet
        super.init(frame: .zero)
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }

    private func tick() {
        if engine.update(audio.state.snapshot()) { pet.beat(engine.current) }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.clear(bounds)
        g.saveGState()
        g.scaleBy(x: bounds.width / PetCanvas.size.width, y: bounds.height / PetCanvas.size.height)
        g.saveGState()
        pet.draw(in: g, dance: engine.current)
        g.restoreGState()
        drawStatus(g)
        g.restoreGState()
    }

    /// A small note above the pet when it can't hear anything.
    private func drawStatus(_ g: CGContext) {
        let lines: (String, String)? = switch audio.status {
        case .needsPermission: ("Allow audio access", "right-click → Settings")
        case .failed: ("Can't hear audio", "right-click → Restart")
        default: nil
        }
        guard let lines else { return }
        let r = CGRect(x: 18, y: 206, width: 164, height: 38)
        g.setFillColor(NSColor(hex: 0x141516, alpha: 0.9).cgColor); g.fill(r)
        g.setStrokeColor(NSColor(hex: 0xe2683c).cgColor); g.setLineWidth(1); g.stroke(r)
        Draw.text(lines.0, at: CGPoint(x: 100, y: 232), size: 11, color: .white, weight: .semibold)
        Draw.text(lines.1, at: CGPoint(x: 100, y: 217), size: 10, color: NSColor(hex: 0xb8bbc0), weight: .regular)
    }

    // MARK: Interaction

    override func mouseDown(with event: NSEvent) {
        engine.boop()
        pet.booped(engine.current)
        window?.performDrag(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        let status: String = switch audio.status {
        case .starting: "Starting…"
        case .listening: audio is FakeAudio ? "● Fake beat (dev mode)" : "● Listening to system audio"
        case .needsPermission: "Needs Screen & System Audio Recording permission"
        case .failed(let e): "Error: \(e)"
        }
        m.addItem(withTitle: status, action: nil, keyEquivalent: "")

        m.addItem(.separator())
        for type in PetRegistry.all {
            let it = item("\(type.displayName)  ·  by \(type.author)", #selector(choosePet(_:)), type.id)
            it.state = Swift.type(of: pet).id == type.id ? .on : .off
            m.addItem(it)
        }

        m.addItem(.separator())
        for (name, sc) in [("Small", 0.7), ("Medium", 1.0), ("Large", 1.4)] {
            let it = item(name, #selector(setSize(_:)), sc)
            it.state = abs(scale - sc) < 0.01 ? .on : .off
            m.addItem(it)
        }

        m.addItem(.separator())
        m.addItem(item("Open Privacy Settings…", #selector(openSettings), nil))
        m.addItem(item("Restart Listening", #selector(restartAudio), nil))
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Dance Pet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return m
    }

    private func item(_ title: String, _ action: Selector, _ object: Any?) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: "")
        it.target = self
        it.representedObject = object
        return it
    }

    @objc private func choosePet(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String, let type = PetRegistry.find(id) else { return }
        pet = type.init()
        UserDefaults.standard.set(id, forKey: "pet")
    }

    @objc private func setSize(_ item: NSMenuItem) {
        guard let sc = item.representedObject as? Double, let w = window else { return }
        scale = sc
        UserDefaults.standard.set(sc, forKey: "scale")
        let size = NSSize(width: PetCanvas.size.width * sc, height: PetCanvas.size.height * sc)
        let f = w.frame
        w.setFrame(NSRect(x: f.midX - size.width / 2, y: f.minY, width: size.width, height: size.height), display: true)
    }

    @objc private func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc private func restartAudio() { audio.restart() }
}
