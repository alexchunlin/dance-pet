// The Linux counterpart of DanceStudio: pick or tour moves and watch the eight analysis meters.

#if os(Linux)
import CGtk
import Foundation

final class LinuxDanceStudio {
    private var window: Widget?
    private let sourceLabel: Widget
    private let localSource: String
    private let picker: Widget
    private let titleLabel: Widget
    private let detail: Widget
    private var bars: [Widget] = []
    private var currentMove: DanceMove = .kickBounce
    private var updatingPicker = false
    private let selectMove: (DanceMove?) -> Void
    private let tour: ([DanceMove]) -> Void
    private let meters = ["Kick", "Snare", "Hi-hat", "Bass", "Vocal estimate", "Treble", "Onset", "Brightness"]

    var isVisible: Bool { window.map { gtk_widget_get_visible($0) != 0 } ?? false }

    deinit {
        if let window {
            gtk_widget_destroy(window)
        }
    }

    init(simulated: Bool, select: @escaping (DanceMove?) -> Void, tour: @escaping ([DanceMove]) -> Void) {
        localSource = simulated ? "Simulated audio • silent preview" : "System audio"
        selectMove = select
        self.tour = tour
        let win = gtk_window_new(GTK_WINDOW_TOPLEVEL)!
        window = win
        sourceLabel = gtk_label_new(localSource)
        picker = gtk_combo_box_text_new()
        titleLabel = gtk_label_new("")
        detail = gtk_label_new("")

        let w: UnsafeMutablePointer<GtkWindow> = cast(win)
        gtk_window_set_title(w, "Dance Studio")
        gtk_window_set_default_size(w, 372, 500)
        gtk_window_set_keep_above(w, 1)
        gtk_window_set_position(w, GTK_WIN_POS_CENTER)
        // Closing hides the panel so it can be opened again from the menu.
        onEvent(win, "delete-event") { [win] _ in gtk_widget_hide(win); return true }
        onSignal(win, "destroy") { [weak self] in self?.window = nil }

        let body = gtk_box_new(GTK_ORIENTATION_VERTICAL, 10)!
        gtk_container_set_border_width(cast(body), 18)
        func add(_ child: Widget) { gtk_box_pack_start(cast(body), child, 0, 0, 0) }
        func row(_ children: [Widget]) {
            let box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8)!
            for child in children { gtk_box_pack_start(cast(box), child, 0, 0, 0) }
            add(box)
        }
        func button(_ title: String, _ action: @escaping () -> Void) -> Widget {
            let b = gtk_button_new_with_label(title)!
            onSignal(b, "clicked", action)
            return b
        }
        func leftAligned(_ label: Widget) -> Widget {
            gtk_label_set_xalign(cast(label), 0)
            return label
        }

        let combo: UnsafeMutablePointer<GtkComboBoxText> = cast(picker)
        gtk_combo_box_text_append_text(combo, "Automatic choreography")
        for move in DanceMove.allCases { gtk_combo_box_text_append_text(combo, move.title) }
        gtk_combo_box_set_active(cast(picker), 0)
        let tourMoves = DanceMove.allCases
        row([picker, button("Tour all \(tourMoves.count)") { tour(tourMoves) }])

        add(leftAligned(titleLabel))
        gtk_label_set_line_wrap(cast(detail), 1)
        gtk_label_set_max_width_chars(cast(detail), 44)
        gtk_widget_set_size_request(detail, -1, 32)
        add(leftAligned(detail))
        row([button("Watch dancer reference ↗") { [weak self] in self?.watchReference() }])
        row([button("Tour turns & hips") { tour([.brightSpin, .twerk, .bodyWave, .houseJack, .runningMan]) },
             button("Tour isolations") { tour([.brightSpin, .chestHit, .ribSlide, .fresno, .boogalooRoll, .downLock]) }])
        row([button("Tour party & breaking") { tour(DanceMove.partyTour) }])
        gtk_label_set_ellipsize(cast(sourceLabel), PANGO_ELLIPSIZE_END)
        gtk_label_set_max_width_chars(cast(sourceLabel), 44)
        add(leftAligned(sourceLabel))

        let grid = gtk_grid_new()!
        gtk_grid_set_row_spacing(cast(grid), 6)
        gtk_grid_set_column_spacing(cast(grid), 12)
        for (index, name) in meters.enumerated() {
            let bar = gtk_level_bar_new_for_interval(0, 1)!
            gtk_widget_set_size_request(bar, 180, 10)
            gtk_widget_set_valign(bar, GTK_ALIGN_CENTER)
            gtk_grid_attach(cast(grid), leftAligned(gtk_label_new(name)), 0, Int32(index), 1, 1)
            gtk_grid_attach(cast(grid), bar, 1, Int32(index), 1, 1)
            bars.append(bar)
        }
        add(grid)
        gtk_container_add(cast(win), body)

        onSignal(picker, "changed") { [weak self] in
            guard let self, !self.updatingPicker else { return }
            let index = Int(gtk_combo_box_get_active(cast(self.picker))) - 1
            self.selectMove(index >= 0 ? DanceMove.allCases[index] : nil)
        }
    }

    func present() {
        guard let window else { return }
        gtk_widget_show_all(window)
        gtk_window_present(cast(window))
    }

    private func watchReference() {
        guard let window, let phrase = MotionLibrary.phrases[currentMove] else { return }
        gtk_show_uri_on_window(cast(window), phrase.sourceURL.absoluteString, UInt32(GDK_CURRENT_TIME), nil)
    }

    func refresh(
        move: DanceMove,
        manual: DanceMove?,
        tourIndex: Int?,
        tourCount: Int,
        mood: MusicMood,
        genre: MusicGenre = .auto,
        bpm: Int? = nil,
        frame: AudioState.Snapshot,
        visiting: Bool = false
    ) {
        var sourceParts = [visiting ? "Party host’s audio" : localSource]
        if let bpm { sourceParts.append("\(bpm) BPM") }
        if genre != .auto { sourceParts.append(genre.rawValue) }
        gtk_label_set_text(cast(sourceLabel), sourceParts.joined(separator: " · "))
        currentMove = move
        let prefix = tourIndex.map { "\($0 + 1)/\(tourCount)  " } ?? ""
        gtk_label_set_markup(cast(titleLabel), "<span size=\"x-large\" weight=\"bold\">\(markupEscaped(prefix + move.title))</span>")
        let autoDetail = genre == .auto ? "\(mood.rawValue) · \(move.detail)" : "\(genre.rawValue) · \(mood.rawValue) · \(move.detail)"
        gtk_label_set_text(cast(detail), manual == nil ? autoDetail : move.detail)
        let selected = Int32((manual.flatMap { DanceMove.allCases.firstIndex(of: $0) } ?? -1) + 1)
        if gtk_combo_box_get_active(cast(picker)) != selected {
            updatingPicker = true
            gtk_combo_box_set_active(cast(picker), selected)
            updatingPicker = false
        }
        let values = [frame.kick, frame.snare, frame.hiHat, frame.bass, frame.vocal, frame.treble, frame.onset, frame.brightness]
        for (bar, value) in zip(bars, values) { gtk_level_bar_set_value(cast(bar), min(1, max(0, value))) }
    }
}
#endif
