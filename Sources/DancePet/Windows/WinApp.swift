#if os(Windows)
import CWinPlatform
import Foundation
import WinSDK

/// Native Windows 10/11 desktop pet application using a transparent always-on-top layered Win32 window.
final class WinApp {
    private static let className = "DancePetWinMainClass"
    private static var classRegistered = false
    private static var instances = [HWND: WinApp]()
    private static let tickTimerID: UINT_PTR = 1

    private enum MenuID: UInt32 {
        case studio = 1001
        case party = 1002
        case previewRoutine = 1003
        case restartAudio = 1004
        case quit = 1005
        case scaleSmall = 1010
        case scaleMedium = 1011
        case scaleLarge = 1012
        case petBase = 1100
    }

    private let options: Options
    private var settings = WinSettings.load()
    private let audio: AudioSource
    private let engine = DanceEngine()
    private var pet: Pet
    private var routine: PetRoutine?
    private var scale: Double = 1.0

    private let party = WinPartyUI()
    private var studio: WinDanceStudio?
    private var tourMoves = DanceMove.allCases
    private var tourIndex: Int?
    private var advanceAt = 0.0
    private var refreshAt = 0.0
    private var lastTick = ProcessInfo.processInfo.systemUptime
    private var lastOrigin: (x: Int32, y: Int32)?

    private var hwnd: HWND?
    private var canvas: CGContext?
    private var quitting = false

    init(options: Options) {
        self.options = options
        let bpm = options.fakeBPM ?? (options.demo ? 120 : nil)
        if let bpm {
            audio = FakeAudio(bpm: bpm)
        } else if options.claude {
            audio = ClaudeActivity()
        } else {
            audio = WinSystemAudio()
        }

        scale = settings.scale > 0 ? settings.scale : 1.0
        let defaultPet = audio is ClaudeActivity ? "thor" : PetRegistry.all[0].id
        let savedPet = options.demo ? nil : (audio is ClaudeActivity ? settings.claudePet : settings.pet)
        let petType = PetRegistry.find(options.petID ?? savedPet ?? defaultPet) ?? PetRegistry.all[0]
        pet = petType.init()
        routine = pet.makeRoutine()
        engine.manualMove = options.move
        party.wakeTarget = self
    }

    func postPartyWake() {
        if let hwnd {
            _ = PostMessageW(hwnd, WinUI.partyWakeMsg, 0, 0)
        }
    }

    func run() {
        _ = dpw_gdiplus_init()
        defer { dpw_gdiplus_shutdown() }

        createMainWindow()
        guard let hwnd else { return }

        audio.start()
        if options.demo {
            openStudio(touring: options.move == nil)
        }

        _ = SetTimer(hwnd, Self.tickTimerID, 16, nil)
        tick()

        var msg = MSG()
        while GetMessageW(&msg, nil, 0, 0) {
            _ = TranslateMessage(&msg)
            _ = DispatchMessageW(&msg)
        }

        cleanup()
    }

    private static func registerClassIfNeeded() {
        guard !classRegistered else { return }
        let hInstance = GetModuleHandleW(nil)
        WinUI.withWide(className) { clsPtr in
            var wc = WNDCLASSEXW()
            wc.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
            wc.style = UINT(CS_HREDRAW | CS_VREDRAW)
            wc.lpfnWndProc = winAppWndProc
            wc.hInstance = hInstance
            wc.hCursor = LoadCursorW(nil, WinUI.arrowCursor)
            wc.lpszClassName = clsPtr
            _ = RegisterClassExW(&wc)
        }
        classRegistered = true
    }

    private func createMainWindow() {
        Self.registerClassIfNeeded()
        let hInstance = GetModuleHandleW(nil)
        let w = Int32((PetCanvas.size.width * scale).rounded())
        let h = Int32((PetCanvas.size.height * scale).rounded())
        let work = WinUI.workArea()
        let defaultX = work.right - w - 40
        let defaultY = work.bottom - h - 4
        let x = settings.windowX.map { Int32($0) } ?? defaultX
        let y = settings.windowY.map { Int32($0) } ?? defaultY

        let clampedX = min(work.right - w, max(work.left, x))
        let clampedY = min(work.bottom - h, max(work.top, y))

        let exStyle = DWORD(WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW)
        let style = DWORD(0x8000_0000) // WS_POPUP

        WinUI.withWide(Self.className) { clsPtr in
            WinUI.withWide("Dance Pet") { titlePtr in
                hwnd = CreateWindowExW(
                    exStyle, clsPtr, titlePtr, style,
                    clampedX, clampedY, w, h,
                    nil, nil, hInstance, nil
                )
            }
        }
        guard let hwnd else { return }
        Self.instances[hwnd] = self
        canvas = CGContext(width: Int(w), height: Int(h))
        _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE)
    }

    private func cleanup() {
        routine?.save()
        if let hwnd {
            var rect = RECT()
            if GetWindowRect(hwnd, &rect) {
                settings.windowX = Int(rect.left)
                settings.windowY = Int(rect.top)
            }
            settings.save()
            _ = KillTimer(hwnd, Self.tickTimerID)
            Self.instances.removeValue(forKey: hwnd)
            DestroyWindow(hwnd)
            self.hwnd = nil
        }
        (audio as? WinSystemAudio)?.stop()
        studio?.destroy()
        studio = nil
        party.destroyWindow()
        canvas = nil
    }

    // MARK: - 60 FPS Animation & Rendering Loop

    fileprivate func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        (pet as? Thor)?.checkPrompt(at: now)
        let elapsed = now - lastTick
        lastTick = now

        if let hwnd {
            var rect = RECT()
            if GetWindowRect(hwnd, &rect) {
                let origin = (x: rect.left, y: rect.top)
                if let lastOrigin, lastOrigin != origin {
                    routine?.relocated()
                    settings.windowX = Int(origin.x)
                    settings.windowY = Int(origin.y)
                } else if elapsed < 2 {
                    routine?.advance(by: elapsed)
                }
                lastOrigin = origin
            }
        }

        if let index = tourIndex, now >= advanceAt {
            startTour(at: (index + 1) % tourMoves.count)
        }

        let local = audio.state.snapshot()
        let frame = party.audio ?? local
        let allowDance = party.audio != nil || ((audio as? ClaudeActivity)?.working ?? true)
        if engine.update(frame, allowDance: allowDance) {
            pet.beat(engine.current)
        }

        party.tick(now: now, local: local, hostHwnd: hwnd) {
            PartySprite.encode { self.drawPet(in: $0) }
        }

        if let studio, studio.isVisible, now >= refreshAt {
            let bpm = engine.current.awake > 0.1 ? Int((60.0 / max(0.25, engine.current.beatInterval)).rounded()) : nil
            studio.refresh(
                move: engine.current.move,
                manual: engine.manualMove,
                tourIndex: tourIndex,
                tourCount: tourMoves.count,
                mood: engine.director.mood,
                genre: engine.director.genre,
                bpm: bpm,
                frame: frame,
                visiting: party.audio != nil
            )
            refreshAt = now + 0.08
        }

        renderFrame(now: now)
    }

    private func renderFrame(now: Double) {
        guard let hwnd else { return }
        let w = Int((PetCanvas.size.width * scale).rounded())
        let h = Int((PetCanvas.size.height * scale).rounded())
        if canvas == nil || canvas?.width != w || canvas?.height != h {
            canvas = CGContext(width: w, height: h)
        }
        guard let g = canvas else { return }

        g.clearAll()
        CGContext.withCurrent(g) {
            g.saveGState()
            g.scaleBy(x: CGFloat(w) / PetCanvas.size.width, y: CGFloat(h) / PetCanvas.size.height)
            let home = party.home
            home.draw(in: g, now: now) { drawPet(in: g) }
            if home.value(at: now) == 0 {
                let pad = CGRect(x: 41, y: 5, width: 118, height: 22)
                g.setFillColor(NSColor(hex: 0x12363d, alpha: 0.92).cgColor)
                g.fillEllipse(in: pad)
                Draw.text(in: g, "Away · right-click", at: CGPoint(x: 100, y: 16), size: 10, color: .white)
            } else if party.audio == nil {
                drawStatus(in: g)
            }
            g.restoreGState()
        }

        WinUI.presentLayered(hwnd: hwnd, canvas: g)
    }

    private func drawPet(in g: CGContext) {
        g.saveGState()
        engine.current.drawChoreography(in: g, articulated: pet.animatesBody(for: engine.current.move)) { state in
            pet.draw(in: g, dance: state)
        }
        g.restoreGState()
        routine?.draw(in: g, dance: engine.current)
    }

    private func drawStatus(in g: CGContext) {
        let lines: (String, String)? = switch audio.status {
        case .failed: ("Can't hear audio", "right-click -> Restart")
        default: nil
        }
        guard let lines else { return }
        let r = CGRect(x: 18, y: 206, width: 164, height: 38)
        g.setFillColor(NSColor(hex: 0x141516, alpha: 0.9).cgColor)
        g.fill(r)
        g.setStrokeColor(NSColor(hex: 0xe2683c).cgColor)
        g.setLineWidth(1)
        g.stroke(r)
        Draw.text(in: g, lines.0, at: CGPoint(x: 100, y: 232), size: 11, color: .white, weight: .semibold)
        Draw.text(in: g, lines.1, at: CGPoint(x: 100, y: 217), size: 10, color: NSColor(hex: 0xb8bbc0), weight: .regular)
    }

    // MARK: - Interaction

    fileprivate func handleLeftDown(hwnd: HWND) {
        engine.boop()
        pet.booped(engine.current)
        _ = ReleaseCapture()
        _ = SendMessageW(hwnd, UINT(WM_NCLBUTTONDOWN), WPARAM(HTCAPTION), 0)
    }

    fileprivate func handleContextMenu(hwnd: HWND) {
        guard let menu = CreatePopupMenu() else { return }
        defer { DestroyMenu(menu) }

        func appendItem(_ title: String, id: UInt32, flags: UINT = UINT(MF_STRING)) {
            WinUI.withWide(title) { ptr in
                _ = AppendMenuW(menu, flags, UINT_PTR(id), ptr)
            }
        }
        func appendSep() {
            _ = AppendMenuW(menu, UINT(MF_SEPARATOR), 0, nil)
        }

        let statusText: String = switch audio.status {
        case .starting: "Starting..."
        case .listening where audio is ClaudeActivity:
            (audio as? ClaudeActivity)?.working == true ? "Claude is working" : "Waiting for Claude"
        case .listening: audio is FakeAudio ? "Fake beat (dev mode)" : "Listening to system audio (WASAPI)"
        case .needsPermission: "Needs audio permission"
        case .failed(let e): "Error: \(e)"
        }
        appendItem(
            party.audio == nil ? statusText : "Dancing to the party host's audio",
            id: 0,
            flags: UINT(MF_STRING | MF_GRAYED)
        )
        appendItem("Open Dance Studio...", id: MenuID.studio.rawValue)
        appendItem("Wi-Fi Dance Party...", id: MenuID.party.rawValue)
        if let routine {
            appendItem(routine.previewTitle, id: MenuID.previewRoutine.rawValue)
        }

        appendSep()
        let currentID = Swift.type(of: pet).id
        for (idx, type) in PetRegistry.all.enumerated() {
            var flags = UINT(MF_STRING)
            if currentID == type.id { flags |= UINT(MF_CHECKED) }
            if party.petIsTraveling { flags |= UINT(MF_GRAYED) }
            appendItem("\(type.displayName)  ·  by \(type.author)", id: MenuID.petBase.rawValue + UInt32(idx), flags: flags)
        }

        appendSep()
        for (title, sc, id) in [
            ("Small", 0.7, MenuID.scaleSmall),
            ("Medium", 1.0, MenuID.scaleMedium),
            ("Large", 1.4, MenuID.scaleLarge),
        ] {
            var flags = UINT(MF_STRING)
            if abs(scale - sc) < 0.01 { flags |= UINT(MF_CHECKED) }
            appendItem(title, id: id.rawValue, flags: flags)
        }

        if audio is WinSystemAudio {
            appendSep()
            appendItem("Restart Listening", id: MenuID.restartAudio.rawValue)
        }
        appendSep()
        appendItem("Quit Dance Pet", id: MenuID.quit.rawValue)

        var pt = POINT()
        _ = GetCursorPos(&pt)
        _ = SetForegroundWindow(hwnd)
        _ = TrackPopupMenu(menu, UINT(TPM_RIGHTBUTTON), pt.x, pt.y, 0, hwnd, nil)
        _ = PostMessageW(hwnd, UINT(WM_NULL), 0, 0)
    }

    fileprivate func handleMenuSelection(_ id: UInt32) {
        if id >= MenuID.petBase.rawValue {
            let idx = Int(id - MenuID.petBase.rawValue)
            guard idx >= 0, idx < PetRegistry.all.count, !party.petIsTraveling else { return }
            let type = PetRegistry.all[idx]
            routine?.save()
            pet = type.init()
            routine = pet.makeRoutine()
            if audio is ClaudeActivity {
                settings.claudePet = type.id
            } else {
                settings.pet = type.id
            }
            settings.save()
            return
        }

        switch MenuID(rawValue: id) {
        case .studio:
            openStudio(touring: false)
        case .party:
            party.show()
        case .previewRoutine:
            routine?.preview()
        case .scaleSmall:
            setScale(0.7)
        case .scaleMedium:
            setScale(1.0)
        case .scaleLarge:
            setScale(1.4)
        case .restartAudio:
            audio.restart()
        case .quit:
            requestQuit()
        default:
            break
        }
    }

    private func setScale(_ newScale: Double) {
        scale = newScale
        settings.scale = newScale
        guard let hwnd else { settings.save(); return }
        var rect = RECT()
        if GetWindowRect(hwnd, &rect) {
            let oldW = rect.right - rect.left
            let newW = Int32((PetCanvas.size.width * newScale).rounded())
            let newH = Int32((PetCanvas.size.height * newScale).rounded())
            let newX = rect.left + (oldW - newW) / 2
            let newY = rect.bottom - newH
            _ = SetWindowPos(hwnd, WinUI.topmostHwnd, newX, newY, newW, newH, UINT(SWP_NOACTIVATE))
            settings.windowX = Int(newX)
            settings.windowY = Int(newY)
        }
        settings.save()
    }

    private func startTour(at index: Int) {
        tourIndex = index
        engine.manualMove = tourMoves[index]
        advanceAt = ProcessInfo.processInfo.systemUptime + 5
    }

    private func openStudio(touring: Bool) {
        if studio == nil {
            studio = WinDanceStudio(simulated: audio is FakeAudio, select: { [weak self] move in
                self?.tourIndex = nil
                self?.engine.manualMove = move
            }, tour: { [weak self] moves in
                self?.tourMoves = moves
                self?.startTour(at: 0)
            })
        }
        if touring {
            startTour(at: 0)
        }
        studio?.show()
    }

    fileprivate func requestQuit() {
        guard !quitting else { return }
        quitting = true
        let waiting = party.returnPetsBeforeQuit {
            PostQuitMessage(0)
        }
        if !waiting {
            PostQuitMessage(0)
        }
    }

    fileprivate func handleMoveFinished(hwnd: HWND) {
        var rect = RECT()
        if GetWindowRect(hwnd, &rect) {
            settings.windowX = Int(rect.left)
            settings.windowY = Int(rect.top)
            settings.save()
        }
    }

    fileprivate func handlePartyWake() {
        party.drainEvents()
    }

    fileprivate static func lookup(_ hwnd: HWND?) -> WinApp? {
        guard let hwnd else { return nil }
        return instances[hwnd]
    }
}

private func winAppWndProc(hwnd: HWND?, msg: UINT, wParam: WPARAM, lParam: LPARAM) -> LRESULT {
    if msg == WinUI.partyWakeMsg {
        WinApp.lookup(hwnd)?.handlePartyWake()
        return 0
    }
    switch msg {
    case UINT(WM_TIMER):
        WinApp.lookup(hwnd)?.tick()
        return 0
    case UINT(WM_LBUTTONDOWN):
        if let hwnd, let app = WinApp.lookup(hwnd) {
            app.handleLeftDown(hwnd: hwnd)
        }
        return 0
    case UINT(WM_RBUTTONUP):
        if let hwnd, let app = WinApp.lookup(hwnd) {
            app.handleContextMenu(hwnd: hwnd)
        }
        return 0
    case UINT(WM_EXITSIZEMOVE):
        if let hwnd, let app = WinApp.lookup(hwnd) {
            app.handleMoveFinished(hwnd: hwnd)
        }
        return 0
    case UINT(WM_COMMAND):
        let id = UInt32(wParam & 0xFFFF)
        if id != 0 {
            WinApp.lookup(hwnd)?.handleMenuSelection(id)
        }
        return 0
    case UINT(WM_CLOSE):
        WinApp.lookup(hwnd)?.requestQuit()
        return 0
    default:
        return DefWindowProcW(hwnd, msg, wParam, lParam)
    }
}
#endif
