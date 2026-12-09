#if os(macOS)
// Nearby parties use AppKit and CoreBluetooth, so they are part of the Mac app only.
import Cocoa

/// The panel stays accessible on the owner's desktop while their pet visits another Mac.
final class NearbyParty: NSObject {
    private enum Mode { case idle, hosting, browsing, joining, ending }
    private struct Peer {
        let visit: PartyVisit
        let stream: PartyConnection
        let visitor: PartyVisitor?
    }

    private var mode = Mode.idle
    private var radio: PartyRadio?
    private var peers = [UUID: Peer]()
    private var connectionDeadline: Double?
    private var status = "Host a party or find a friend nearby."
    private let label = NSTextField(wrappingLabelWithString: "")
    private let choices = NSPopUpButton()
    private let actions = NSStackView()
    private var panel: NSPanel?
    private var afterReturn: (() -> Void)?
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var guest: PartyVisit? { peers.values.first(where: { !$0.visit.hosting })?.visit }
    var audio: AudioState.Snapshot? { guest?.audio }
    var home: BeamPresence { guest?.presence ?? BeamPresence(visible: true) }
    var petIsTraveling: Bool { mode == .joining || guest != nil }

    func show() {
        if panel == nil {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 154),
                                 styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
            window.title = "Nearby Dance Party"
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.level = .floating
            let stack = NSStackView(views: [label, choices, actions])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 12
            stack.translatesAutoresizingMaskIntoConstraints = false
            let content = window.contentView!
            content.addSubview(stack)
            NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
                                         stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
                                         stack.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor, constant: -16),
                                         label.widthAnchor.constraint(equalToConstant: 366)])
            window.center()
            panel = window
        }
        refresh()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func refresh() {
        guard panel != nil else { return }
        label.stringValue = status
        for button in actions.arrangedSubviews { actions.removeView(button) }
        func button(_ title: String, _ action: Selector) -> NSButton {
            let b = NSButton(title: title, target: self, action: action)
            actions.addArrangedSubview(b)
            return b
        }
        choices.isHidden = mode != .browsing
        switch mode {
        case .idle:
            _ = button("Host a Party", #selector(host))
            _ = button("Find Nearby Parties", #selector(browse))
        case .browsing:
            let previous = choices.selectedItem?.representedObject as? UUID
            choices.removeAllItems()
            for (id, name) in (radio?.names ?? [:]).sorted(by: { ($0.value, $0.key.uuidString) < ($1.value, $1.key.uuidString) }) {
                choices.addItem(withTitle: "\(name) · \(id.uuidString.prefix(4))")
                choices.lastItem?.representedObject = id
                if id == previous { choices.select(choices.lastItem) }
            }
            if choices.numberOfItems == 0 { choices.addItem(withTitle: "Searching…") }
            button("Send My Pet", #selector(join)).isEnabled = choices.selectedItem?.representedObject != nil
            _ = button("Cancel", #selector(stop))
        case .hosting: _ = button("End Party", #selector(stop))
        case .joining: _ = button(guest == nil ? "Cancel" : "Bring My Pet Home", #selector(stop))
        case .ending: break
        }
    }

    @objc private func host() { start(hosting: true) }
    @objc private func browse() { start(hosting: false) }

    private func start(hosting: Bool) {
        guard mode == .idle else { return }
        mode = hosting ? .hosting : .browsing
        status = hosting ? "Opening your Bluetooth party…" : "Choose your friend's Mac."
        let radio = PartyRadio()
        self.radio = radio
        radio.advertised = { [weak self] in self?.updateHostStatus() }
        radio.updated = { [weak self] in self?.refresh() }
        radio.connected = { [weak self] id, stream in self?.connect(id, stream: stream) }
        radio.failed = { [weak self] reason in self?.radioFailed(reason) }
        radio.start(hosting: hosting)
        refresh()
    }

    @objc private func join() {
        guard mode == .browsing, let id = choices.selectedItem?.representedObject as? UUID else { return }
        mode = .joining
        connectionDeadline = now + 90
        status = "Connecting to \(radio?.names[id] ?? "the host")…"
        status += " Accept the Bluetooth pairing prompt on both Macs if asked."
        radio?.join(id)
        refresh()
    }

    private func connect(_ id: UUID, stream: PartyConnection) {
        let hosting = mode == .hosting
        guard hosting || mode == .joining, peers[id] == nil, peers.count < (hosting ? 4 : 1) else { stream.close(); return }
        connectionDeadline = nil
        let visit = PartyVisit(hosting: hosting, now: now) { [weak stream] in stream?.send($0) }
        let occupied = Set(peers.values.compactMap { $0.visitor?.slot })
        let visitor = hosting ? PartyVisitor(slot: (0..<4).first { !occupied.contains($0) }!) : nil
        visit.display = { [weak visitor] image in visitor?.sprite = image }
        stream.received = { [weak self, weak visit] packet in
            guard let self, let visit else { return }
            let phase = visit.phase
            visit.receive(packet, now: self.now)
            if phase != visit.phase { self.phaseChanged(visit) }
        }
        stream.ended = { [weak self, weak visit] in
            guard let self, let visit else { return }
            visit.lost(now: self.now)
            self.phaseChanged(visit)
        }
        peers[id] = Peer(visit: visit, stream: stream, visitor: visitor)
        stream.open()
        if hosting { updateHostStatus() }
        else { status = "Synchronizing the teleport…"; refresh() }
    }

    private func phaseChanged(_ visit: PartyVisit) {
        if !visit.hosting {
            switch visit.phase {
            case .visiting: status = "Your pet is visiting and dancing to the host’s audio."
            case .returning: status = "Your pet is beaming home…"; mode = .ending
            case .finished where mode != .ending: status = "The party connection ended."
            default: break
            }
        }
        refresh()
    }

    private func updateHostStatus() {
        guard mode == .hosting else { return }
        let count = peers.count
        status = count == 0 ? "Hosting. Friends can now find this Mac over Bluetooth." :
            "Hosting with \(count) visiting \(count == 1 ? "pet" : "pets")."
        refresh()
    }

    private func radioFailed(_ reason: String) {
        mode = .ending
        status = reason
        connectionDeadline = nil
        for peer in peers.values { peer.visit.lost(now: now) }
        if peers.isEmpty { reset() } else { refresh() }
    }

    @objc private func stop() {
        mode = .ending
        connectionDeadline = nil
        status = peers.isEmpty ? "Party closed." : "Beaming visiting pets home…"
        for peer in peers.values { peer.visit.leave(now: now) }
        if peers.isEmpty { reset() } else { refresh() }
    }

    func returnPetsBeforeQuit(_ completion: @escaping () -> Void) -> Bool {
        guard !peers.isEmpty else { return false }
        afterReturn = completion
        stop()
        return true
    }

    private func reset() {
        radio?.stop()
        radio = nil
        mode = .idle
        refresh()
        if let completion = afterReturn {
            afterReturn = nil
            DispatchQueue.main.async(execute: completion)
        }
    }

    func tick(now: Double, local: AudioState.Snapshot, hostWindow: NSWindow?, render: () -> Data?) {
        if let deadline = connectionDeadline, now > deadline { radioFailed("The host did not answer. Try finding the party again.") }
        for (id, peer) in peers {
            let old = peer.visit.phase
            peer.visit.tick(now: now, local: local, render: render)
            if peer.visit.phase == .finished {
                peers.removeValue(forKey: id)
                peer.stream.ended = nil
                peer.stream.close()
                peer.visitor?.dismiss()
                if !peer.visit.hosting {
                    status = old == .preparing ? "Could not join the party." : "Your pet is home."
                    reset()
                } else if mode == .hosting { updateHostStatus() }
            } else {
                if old != peer.visit.phase { phaseChanged(peer.visit) }
                if let visitor = peer.visitor, let hostWindow {
                    visitor.presence = peer.visit.presence
                    visitor.position(by: hostWindow)
                }
            }
        }
        if mode == .ending, peers.isEmpty {
            status = "Party closed."
            reset()
        }
    }
}
#endif
