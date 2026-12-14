// The Linux counterpart of AppDelegate and PetView: a transparent, always-on-top GTK window that runs
// the shared DanceEngine at 60 fps, draws the current pet, and handles drag, boop and the right-click menu.

#if os(Linux)
import CGtk
import Foundation

final class LinuxApp {
    private let options: Options
    private let audio: AudioSource
    private let engine = DanceEngine()
    private let defaults = UserDefaults.standard
    private var pet: Pet
    private var routine: PetRoutine?
    private var scale: Double

    private var window: Widget?
    private var activeMenu: Widget?
    private var frame: OpaquePointer?          // the last rendered frame, reused for the click area
    private var framesUntilShape = 0
    private var lastTick = CACurrentMediaTime()
    private var lastOrigin: (Int32, Int32)?
    private var pendingPosition: (x: Int32, y: Int32)?
    private var savePositionAt: Double?
    private var quitting = false

    private let party = LinuxPartyUI()
    private var studio: LinuxDanceStudio?
    private var tourMoves = DanceMove.allCases
    private var tourIndex: Int?
    private var advanceAt = 0.0
    private var refreshAt = 0.0

    private static let sizes: [(String, Double)] = [("Small", 0.7), ("Medium", 1.0), ("Large", 1.4)]

    init(options: Options) {
        self.options = options
        let bpm = options.fakeBPM ?? (options.demo ? 120 : nil)
        if let bpm {
            audio = FakeAudio(bpm: bpm)
        } else if options.claude {
            audio = ClaudeActivity()
        } else {
            audio = SystemAudio()
        }
        let petKey = audio is ClaudeActivity ? "claudePet" : "pet"
        let defaultPet = audio is ClaudeActivity ? "thor" : PetRegistry.all[0].id
        let savedPet = options.demo ? nil : defaults.string(forKey: petKey)
        let petType = PetRegistry.find(options.petID ?? savedPet ?? defaultPet) ?? PetRegistry.all[0]
        pet = petType.init()
        routine = pet.makeRoutine()
        let saved = defaults.double(forKey: "scale")
        scale = saved > 0 ? saved : 1
        engine.manualMove = options.move
    }

    func run() {
        gtk_init(nil, nil)
        makeWindow()
        audio.start()
        if options.demo { openStudio(touring: options.move == nil) }
        every(milliseconds: 16) { [self] in tick() }
        onTerminate { [self] in requestQuit() }
        gtk_main()
    }

    private func requestQuit() {
        guard !quitting else { return }
        quitting = true
        let waiting = party.returnPetsBeforeQuit { [self] in
            finishQuit()
        }
        if !waiting {
            finishQuit()
        }
    }

    private func finishQuit() {
        flushPendingPosition(force: true)
        routine?.save()
        defaults.synchronize()
        if let menu = activeMenu {
            gtk_widget_destroy(menu)
            g_object_unref(menu)
            activeMenu = nil
        }
        party.shutdown()
        if let frame {
            cairo_surface_destroy(frame)
            self.frame = nil
        }
        gtk_main_quit()
    }

    private func flushPendingPosition(now: Double = 0, force: Bool) {
        guard let pos = pendingPosition else { return }
        guard force || (savePositionAt.map { now >= $0 } ?? false) else { return }
        defaults.set(Int(pos.x), forKey: "x")
        defaults.set(Int(pos.y), forKey: "y")
        pendingPosition = nil
        savePositionAt = nil
    }

    // MARK: Window

    private var pixelSize: (width: Int32, height: Int32) {
        (Int32((PetCanvas.size.width * scale).rounded()), Int32((PetCanvas.size.height * scale).rounded()))
    }

    private func makeWindow() {
        let win = gtk_window_new(GTK_WINDOW_TOPLEVEL)!
        window = win
        let w: UnsafeMutablePointer<GtkWindow> = cast(win)
        gtk_window_set_title(w, "Dance Pet")
        gtk_window_set_decorated(w, 0)
        gtk_window_set_resizable(w, 0)
        gtk_window_set_keep_above(w, 1)
        gtk_window_set_skip_taskbar_hint(w, 1)
        gtk_window_set_skip_pager_hint(w, 1)
        gtk_window_set_accept_focus(w, 0)
        gtk_window_set_type_hint(w, GDK_WINDOW_TYPE_HINT_UTILITY)
        gtk_window_stick(w)
        gtk_widget_set_app_paintable(win, 1)
        let screen = gtk_widget_get_screen(win)
        if let visual = gdk_screen_get_rgba_visual(screen), gdk_screen_is_composited(screen) != 0 {
            gtk_widget_set_visual(win, visual)
        } else {
            print("Dance Pet: no compositor is running, so the window background will not be transparent.")
        }
        gtk_widget_add_events(win, Int32(GDK_BUTTON_PRESS_MASK.rawValue))

        let size = pixelSize
        gtk_widget_set_size_request(win, size.width, size.height)
        if defaults.object(forKey: "x") != nil {
            gtk_window_move(w, Int32(defaults.integer(forKey: "x")), Int32(defaults.integer(forKey: "y")))
        } else {
            let display = gdk_display_get_default()
            if let monitor = gdk_display_get_primary_monitor(display) ?? gdk_display_get_monitor(display, 0) {
                var area = GdkRectangle()
                gdk_monitor_get_workarea(monitor, &area)
                gtk_window_move(w, area.x + area.width - size.width - 40, area.y + area.height - size.height - 4)
            }
        }

        onEvent(win, "draw") { [weak self] cr in self?.draw(OpaquePointer(cr)); return true }
        onEvent(win, "button-press-event") { [weak self] event in self?.pressed(event) ?? true }
        onEvent(win, "delete-event") { [weak self] _ in self?.requestQuit(); return true }
        onSignal(win, "destroy") { [weak self] in
            guard let self else { return }
            self.window = nil
            if !self.quitting {
                self.quitting = true
                self.finishQuit()
            }
        }
        gtk_widget_show_all(win)
    }

    private func resize() {
        guard let window else { return }
        let w: UnsafeMutablePointer<GtkWindow> = cast(window)
        var x: Int32 = 0, y: Int32 = 0, oldWidth: Int32 = 0, oldHeight: Int32 = 0
        gtk_window_get_position(w, &x, &y)
        gtk_window_get_size(w, &oldWidth, &oldHeight)
        let size = pixelSize
        gtk_widget_set_size_request(window, size.width, size.height)
        gtk_window_resize(w, size.width, size.height)
        // Keep the pet's feet where they were.
        let newX = x + (oldWidth - size.width) / 2
        let newY = y + oldHeight - size.height
        gtk_window_move(w, newX, newY)
        pendingPosition = (newX, newY)
        savePositionAt = CACurrentMediaTime() + 0.5
        framesUntilShape = 0
    }

    // MARK: Frame loop

    private func tick() {
        // Timers and main-queue work from the shared code (FakeAudio's metronome) run on Foundation's run loop.
        _ = RunLoop.main.run(mode: .default, before: Date())

        let now = CACurrentMediaTime()
        let uptime = ProcessInfo.processInfo.systemUptime
        (pet as? Thor)?.checkPrompt(at: uptime)
        let elapsed = now - lastTick
        lastTick = now
        var x: Int32 = 0, y: Int32 = 0
        if let window {
            gtk_window_get_position(cast(window), &x, &y)
            if let lastOrigin, lastOrigin != (x, y) {
                routine?.relocated()
                pendingPosition = (x, y)
                savePositionAt = now + 0.5
            } else if elapsed < 2 {
                routine?.advance(by: elapsed)
            }
            lastOrigin = (x, y)
        } else if elapsed < 2 {
            routine?.advance(by: elapsed)
        }
        flushPendingPosition(now: now, force: false)

        if let index = tourIndex, now >= advanceAt {
            startTour(at: (index + 1) % tourMoves.count)
        }
        let local = audio.state.snapshot()
        let snapshot = party.audio ?? local
        let allowDance = party.audio != nil || ((audio as? ClaudeActivity)?.working ?? true)
        if engine.update(snapshot, allowDance: allowDance) { pet.beat(engine.current) }
        party.tick(now: uptime, local: local, hostWindow: window) {
            PartySprite.encode { self.drawPet(in: $0) }
        }
        if let studio, studio.isVisible, now >= refreshAt {
            let bpm = engine.current.awake > 0.1 ? Int((60.0 / max(0.25, engine.current.beatInterval)).rounded()) : nil
            studio.refresh(move: engine.current.move, manual: engine.manualMove, tourIndex: tourIndex,
                           tourCount: tourMoves.count, mood: engine.director.mood,
                           genre: engine.director.genre, bpm: bpm, frame: snapshot,
                           visiting: party.audio != nil)
            refreshAt = now + 0.08
        }
        if let window {
            gtk_widget_queue_draw(window)
        }
    }

    private func drawPet(in g: CGContext) {
        g.saveGState()
        engine.current.drawChoreography(in: g, articulated: pet.animatesBody(for: engine.current.move)) { state in
            pet.draw(in: g, dance: state)
        }
        g.restoreGState()
        routine?.draw(in: g, dance: engine.current)
    }

    private func draw(_ cr: OpaquePointer?) {
        guard let cr else { return }
        let size = pixelSize
        if frame == nil || cairo_image_surface_get_width(frame) != size.width || cairo_image_surface_get_height(frame) != size.height {
            if let frame { cairo_surface_destroy(frame) }
            frame = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, size.width, size.height)
        }
        let target = cairo_create(frame)
        cairo_set_operator(target, CAIRO_OPERATOR_CLEAR)
        cairo_paint(target)
        cairo_set_operator(target, CAIRO_OPERATOR_OVER)

        let g = CGContext(cairo: target!, height: Double(size.height))
        g.scaleBy(x: scale, y: scale)
        let uptime = ProcessInfo.processInfo.systemUptime
        let home = party.home
        home.draw(in: g, now: uptime) { drawPet(in: g) }
        if home.value(at: uptime) == 0 {
            let pad = CGRect(x: 41, y: 5, width: 118, height: 22)
            g.setFillColor(NSColor(hex: 0x12363d, alpha: 0.92).cgColor)
            g.fillEllipse(in: pad)
            Draw.text(in: g, "Away · right-click", at: CGPoint(x: 100, y: 16), size: 10, color: .white)
        } else if party.audio == nil {
            drawStatus(g)
        }
        cairo_destroy(target)

        cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE)
        cairo_set_source_surface(cr, frame, 0, 0)
        cairo_paint(cr)

        // Clicks on empty, transparent parts of the window fall through to whatever is behind it.
        if framesUntilShape <= 0, let window {
            framesUntilShape = 6
            cairo_surface_flush(frame)
            if let region = gdk_cairo_region_create_from_surface(frame) {
                gtk_widget_input_shape_combine_region(window, region)
                cairo_region_destroy(region)
            }
        }
        framesUntilShape -= 1
    }

    /// A small note above the pet when it can't hear anything.
    private func drawStatus(_ g: CGContext) {
        guard case .failed = audio.status else { return }
        let r = CGRect(x: 18, y: 206, width: 164, height: 38)
        g.setFillColor(NSColor(hex: 0x141516, alpha: 0.9).cgColor); g.fill(r)
        g.setStrokeColor(NSColor(hex: 0xe2683c).cgColor); g.setLineWidth(1); g.stroke(r)
        Draw.text(in: g, "Can't hear audio", at: CGPoint(x: 100, y: 232), size: 11, color: .white, weight: .semibold)
        Draw.text(in: g, "right-click → Restart", at: CGPoint(x: 100, y: 217), size: 10,
                  color: NSColor(hex: 0xb8bbc0), weight: .regular)
    }

    // MARK: Interaction

    private func pressed(_ rawEvent: UnsafeMutableRawPointer?) -> Bool {
        guard let rawEvent, let window else { return true }
        let event = rawEvent.assumingMemoryBound(to: GdkEventButton.self).pointee
        guard event.type == GDK_BUTTON_PRESS else { return true }
        if event.button == 1 {
            engine.boop()
            pet.booped(engine.current)
            gtk_window_begin_move_drag(cast(window), Int32(event.button), Int32(event.x_root), Int32(event.y_root), event.time)
        } else if event.button == 3 {
            if let old = activeMenu {
                gtk_widget_destroy(old)
                g_object_unref(old)
                activeMenu = nil
            }
            let menu = makeMenu()
            g_object_ref_sink(menu)
            activeMenu = menu
            // Pass the original GDK-allocated GdkEvent* so gdk_event_copy does not read past a GdkEventButton copy.
            gtk_menu_popup_at_pointer(cast(menu), rawEvent.assumingMemoryBound(to: GdkEvent.self))
        }
        return true
    }

    private func makeMenu() -> Widget {
        let menu = gtk_menu_new()!
        let shell: UnsafeMutablePointer<GtkMenuShell> = cast(menu)
        func add(_ item: Widget) { gtk_menu_shell_append(shell, item) }
        func item(_ title: String, _ action: @escaping () -> Void) {
            let it = gtk_menu_item_new_with_label(title)!
            onSignal(it, "activate", action)
            add(it)
        }
        func check(_ title: String, _ on: Bool, enabled: Bool = true, _ action: @escaping () -> Void) {
            let it = gtk_check_menu_item_new_with_label(title)!
            gtk_check_menu_item_set_draw_as_radio(cast(it), 1)
            gtk_check_menu_item_set_active(cast(it), on ? 1 : 0)
            gtk_widget_set_sensitive(it, enabled ? 1 : 0)
            onSignal(it, "activate") { if !on { action() } }
            add(it)
        }
        func separator() { add(gtk_separator_menu_item_new()) }

        let status: String = switch audio.status {
        case .starting: "Starting…"
        case .listening where audio is ClaudeActivity:
            (audio as? ClaudeActivity)?.working == true ? "Claude is working" : "Waiting for Claude"
        case .listening: audio is FakeAudio ? "● Fake beat (dev mode)" : "● Listening to system audio"
        case .needsPermission: "Needs permission to record audio"
        case .failed(let e): "Error: \(e)"
        }
        let statusItem = gtk_menu_item_new_with_label(party.audio == nil ? status : "● Dancing to the party host’s audio")!
        gtk_widget_set_sensitive(statusItem, 0)
        add(statusItem)
        item("Open Dance Studio…") { [self] in openStudio(touring: false) }
        item("Wi-Fi Dance Party…") { [self] in party.show() }
        if let routine {
            item(routine.previewTitle) { routine.preview() }
        }

        separator()
        for type in PetRegistry.all {
            check("\(type.displayName)  ·  by \(type.author)", Swift.type(of: pet).id == type.id, enabled: !party.petIsTraveling) { [self] in
                guard !party.petIsTraveling else { return }
                routine?.save()
                pet = type.init()
                routine = pet.makeRoutine()
                defaults.set(type.id, forKey: audio is ClaudeActivity ? "claudePet" : "pet")
            }
        }

        separator()
        for (name, size) in Self.sizes {
            check(name, abs(scale - size) < 0.01) { [self] in
                scale = size
                defaults.set(size, forKey: "scale")
                resize()
            }
        }

        if audio is SystemAudio {
            separator()
            item("Restart Listening") { [self] in audio.restart() }
        }
        separator()
        item("Quit Dance Pet") { [self] in requestQuit() }
        gtk_widget_show_all(menu)
        return menu
    }

    // MARK: Dance Studio

    private func startTour(at index: Int) {
        tourIndex = index
        engine.manualMove = tourMoves[index]
        advanceAt = CACurrentMediaTime() + 5
    }

    private func openStudio(touring: Bool) {
        if studio == nil {
            studio = LinuxDanceStudio(simulated: audio is FakeAudio, select: { [weak self] move in
                self?.tourIndex = nil
                self?.engine.manualMove = move
            }, tour: { [weak self] moves in
                self?.tourMoves = moves
                self?.startTour(at: 0)
            })
        }
        if touring { startTour(at: 0) }
        studio?.present()
    }
}
#endif
