#if os(macOS)
import Cocoa

/// Hosts the current pet: runs the 60 fps loop, draws the pet and handles drag, boop and the right-click menu.
final class PetView: NSView {
    let audio: AudioSource
    let engine = DanceEngine()
    private(set) var pet: Pet
    var scale: CGFloat = 1
    private var timer: Timer?
    private var routine: PetRoutine?
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var lastOrigin: CGPoint?

    let party = NearbyParty()
    private var studio: DanceStudio?
    private var tourMoves = DanceMove.allCases
    private var tourIndex: Int?
    private var advanceAt = 0.0
    private var refreshAt = 0.0

    init(audio: AudioSource, pet: Pet) {
        self.audio = audio
        self.pet = pet
        routine = pet.makeRoutine()
        super.init(frame: .zero)
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isOpaque: Bool { false }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        (pet as? Thor)?.checkPrompt(at: now)
        let elapsed = now - lastTick
        lastTick = now
        if let origin = window?.frame.origin {
            if let lastOrigin, lastOrigin != origin {
                routine?.relocated()
            } else if elapsed < 2 {
                routine?.advance(by: elapsed)
            }
            lastOrigin = origin
        }
        if let index = tourIndex, now >= advanceAt {
            startTour(at: (index + 1) % tourMoves.count)
        }
        let local = audio.state.snapshot()
        let frame = party.audio ?? local
        let allowDance = party.audio != nil || ((audio as? ClaudeActivity)?.working ?? true)
        if engine.update(frame, allowDance: allowDance) { pet.beat(engine.current) }
        party.tick(now: now, local: local, hostWindow: window) {
            PartySprite.encode { self.drawPet(in: $0) }
        }
        if let studio, studio.isVisible, now >= refreshAt {
            let bpm = engine.current.awake > 0.1 ? Int((60.0 / max(0.25, engine.current.beatInterval)).rounded()) : nil
            studio.refresh(move: engine.current.move, manual: engine.manualMove,
                           tourIndex: tourIndex, tourCount: tourMoves.count, mood: engine.director.mood,
                           genre: engine.director.genre, bpm: bpm, frame: frame, visiting: party.audio != nil)
            refreshAt = now + 0.08
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let g = NSGraphicsContext.current?.cgContext else { return }
        g.clear(bounds)
        g.saveGState()
        g.scaleBy(x: bounds.width / PetCanvas.size.width, y: bounds.height / PetCanvas.size.height)
        let home = party.home
        let now = ProcessInfo.processInfo.systemUptime
        home.draw(in: g, now: now) { drawPet(in: g) }
        if home.value(at: now) == 0 {
            let pad = CGRect(x: 41, y: 5, width: 118, height: 22)
            g.setFillColor(NSColor(hex: 0x12363d, alpha: 0.92).cgColor)
            g.fillEllipse(in: pad)
            Draw.text("Away · right-click", at: CGPoint(x: 100, y: 16), size: 10, color: .white)
        } else if party.audio == nil { drawStatus(g) }
        g.restoreGState()
    }

    private func drawPet(in g: CGContext) {
        g.saveGState()
        engine.current.drawChoreography(in: g, articulated: pet.animatesBody(for: engine.current.move)) { state in
            pet.draw(in: g, dance: state)
        }
        g.restoreGState()
        routine?.draw(in: g, dance: engine.current)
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
        case .listening where audio is ClaudeActivity:
            (audio as? ClaudeActivity)?.working == true ? "Claude is working" : "Waiting for Claude"
        case .listening: audio is FakeAudio ? "● Fake beat (dev mode)" : "● Listening to system audio"
        case .needsPermission: "Needs Screen & System Audio Recording permission"
        case .failed(let e): "Error: \(e)"
        }
        m.addItem(withTitle: party.audio == nil ? status : "● Dancing to the party host’s audio", action: nil, keyEquivalent: "")
        m.addItem(item("Open Dance Studio…", #selector(showStudio), nil))

        m.addItem(item("Wi-Fi Dance Party…", #selector(showParty), nil))

        if let routine {
            m.addItem(item(routine.previewTitle, #selector(previewRoutine), nil))
        }

        m.addItem(.separator())
        for type in PetRegistry.all {
            let it = item("\(type.displayName)  ·  by \(type.author)", party.petIsTraveling ? nil : #selector(choosePet(_:)), type.id)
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
        if audio is SystemAudio {
            m.addItem(item("Open Privacy Settings…", #selector(openSettings), nil))
            m.addItem(item("Restart Listening", #selector(restartAudio), nil))
        }
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Dance Pet", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return m
    }

    private func item(_ title: String, _ action: Selector?, _ object: Any?) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: "")
        it.target = self
        it.representedObject = object
        return it
    }

    @objc private func choosePet(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String, let type = PetRegistry.find(id) else { return }
        routine?.save()
        pet = type.init()
        routine = pet.makeRoutine()
        UserDefaults.standard.set(id, forKey: audio is ClaudeActivity ? "claudePet" : "pet")
    }

    @objc private func previewRoutine() { routine?.preview() }

    func saveRoutine() { routine?.save() }

    @objc private func setSize(_ item: NSMenuItem) {
        guard let sc = item.representedObject as? Double, let w = window else { return }
        scale = sc
        UserDefaults.standard.set(sc, forKey: "scale")
        let size = NSSize(width: PetCanvas.size.width * sc, height: PetCanvas.size.height * sc)
        let f = w.frame
        w.setFrame(NSRect(x: f.midX - size.width / 2, y: f.minY, width: size.width, height: size.height), display: true)
    }

    private func startTour(at index: Int) {
        tourIndex = index
        engine.manualMove = tourMoves[index]
        advanceAt = ProcessInfo.processInfo.systemUptime + 5
    }

    @objc private func showParty() { party.show() }

    @objc private func showStudio() { openStudio(touring: false) }

    func openStudio(touring: Bool) {
        if studio == nil {
            studio = DanceStudio(simulated: audio is FakeAudio, select: { [weak self] move in
                self?.tourIndex = nil
                self?.engine.manualMove = move
            }, tour: { [weak self] moves in
                self?.tourMoves = moves
                self?.startTour(at: 0)
            })
        }
        if touring { startTour(at: 0) }
        studio?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }

    @objc private func restartAudio() { audio.restart() }
}
#endif
