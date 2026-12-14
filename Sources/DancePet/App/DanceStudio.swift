#if os(macOS)
import Cocoa

/// A companion panel for selecting choreography and watching the eight analysis envelopes.
final class DanceStudio: NSPanel {
    private let sourceLabel = NSTextField(labelWithString: "")
    private let localSource: String
    private let picker = NSPopUpButton()
    private let titleLabel = NSTextField(labelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let selectMove: (DanceMove?) -> Void
    private let tour: ([DanceMove]) -> Void
    private var currentMove: DanceMove = .kickBounce
    private let meters = ["Kick", "Snare", "Hi-hat", "Bass", "Vocal estimate", "Treble", "Onset", "Brightness"]

    private lazy var indicators = meters.map { name in
        let bar = NSLevelIndicator()
        bar.levelIndicatorStyle = .continuousCapacity
        bar.minValue = 0
        bar.maxValue = 1
        bar.fillColor = .systemGreen
        bar.setAccessibilityLabel(name)
        return bar
    }

    init(simulated: Bool, select: @escaping (DanceMove?) -> Void, tour: @escaping ([DanceMove]) -> Void) {
        localSource = simulated ? "Simulated audio • silent preview" : "System audio"
        self.selectMove = select
        self.tour = tour
        super.init(contentRect: NSRect(x: 0, y: 0, width: 372, height: 500),
                   styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        title = "Dance Studio"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .floating
        center()

        let body = NSStackView()
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 10
        picker.addItems(withTitles: ["Automatic choreography"] + DanceMove.allCases.map(\.title))
        picker.target = self
        picker.action = #selector(picked)
        let play = NSButton(title: "Tour all \(DanceMove.allCases.count)", target: self, action: #selector(tourAll))
        body.addArrangedSubview(NSStackView(views: [picker, play]))
        titleLabel.font = .boldSystemFont(ofSize: 19)
        body.addArrangedSubview(titleLabel)
        body.addArrangedSubview(detail)
        let reference = NSButton(title: "Watch dancer reference ↗", target: self, action: #selector(watchReference))
        let turns = NSButton(title: "Tour turns & hips", target: self, action: #selector(tourTurns))
        let isolations = NSButton(title: "Tour isolations", target: self, action: #selector(tourIsolations))
        body.addArrangedSubview(reference)
        body.addArrangedSubview(NSStackView(views: [turns, isolations]))
        body.addArrangedSubview(NSButton(title: "Tour party & breaking", target: self, action: #selector(tourParty)))
        detail.heightAnchor.constraint(greaterThanOrEqualToConstant: 32).isActive = true
        sourceLabel.stringValue = localSource
        sourceLabel.lineBreakMode = .byTruncatingTail
        sourceLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        body.addArrangedSubview(sourceLabel)
        let grid = NSGridView(views: zip(meters, indicators).map { [NSTextField(labelWithString: $0.0), $0.1] })
        grid.rowSpacing = 6
        body.addArrangedSubview(grid)
        indicators[0].widthAnchor.constraint(equalToConstant: 180).isActive = true
        guard let contentView else { return }
        contentView.addSubview(body)
        body.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            body.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 18),
            body.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -18),
            body.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 18),
            detail.widthAnchor.constraint(equalTo: body.widthAnchor),
            sourceLabel.widthAnchor.constraint(equalTo: body.widthAnchor)
        ])
    }

    @objc private func picked() {
        let index = picker.indexOfSelectedItem - 1
        selectMove(index >= 0 ? DanceMove.allCases[index] : nil)
    }

    @objc private func watchReference() {
        if let phrase = MotionLibrary.phrases[currentMove] { NSWorkspace.shared.open(phrase.sourceURL) }
    }

    @objc private func tourAll() { tour(DanceMove.allCases) }
    @objc private func tourIsolations() { tour([.brightSpin, .chestHit, .ribSlide, .fresno, .boogalooRoll, .downLock]) }
    @objc private func tourParty() { tour(DanceMove.partyTour) }
    @objc private func tourTurns() { tour([.brightSpin, .twerk, .bodyWave, .houseJack, .runningMan]) }

    func refresh(
        move: DanceMove,
        manual: DanceMove?,
        tourIndex: Int?,
        tourCount: Int,
        mood: MusicMood,
        genre: MusicGenre = .auto,
        bpm: Int? = nil,
        frame: AudioState.Snapshot,
        visiting: Bool
    ) {
        var sourceParts = [visiting ? "Party host’s audio" : localSource]
        if let bpm { sourceParts.append("\(bpm) BPM") }
        if genre != .auto { sourceParts.append(genre.rawValue) }
        sourceLabel.stringValue = sourceParts.joined(separator: " · ")
        currentMove = move
        let prefix = tourIndex.map { "\($0 + 1)/\(tourCount)  " } ?? ""
        titleLabel.stringValue = prefix + move.title
        let autoDetail = genre == .auto ? "\(mood.rawValue) · \(move.detail)" : "\(genre.rawValue) · \(mood.rawValue) · \(move.detail)"
        detail.stringValue = manual == nil ? autoDetail : move.detail
        let selectedIndex = manual.flatMap { DanceMove.allCases.firstIndex(of: $0) } ?? -1
        if picker.indexOfSelectedItem != selectedIndex + 1 {
            picker.selectItem(at: selectedIndex + 1)
        }
        let values = [frame.kick, frame.snare, frame.hiHat, frame.bass, frame.vocal, frame.treble, frame.onset, frame.brightness]
        for (bar, value) in zip(indicators, values) { bar.doubleValue = value }
    }
}
#endif
