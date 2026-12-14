#if os(macOS)
import Cocoa

/// The panel stays accessible on the owner's desktop while their pet visits another computer over Wi-Fi.
final class NearbyParty: NSObject, NSTextFieldDelegate {
    private enum Mode { case idle, hosting, browsing, joining, ending }
    private struct Peer {
        let visit: PartyVisit
        let stream: PartyConnection
        let visitor: PartyVisitor?
    }

    private var mode = Mode.idle
    private var hostServer: PartyHostServer?
    private var guestClient: PartyGuestClient?
    private var discoveredHosts = [DiscoveredPartyHost]()
    private var pendingApprovals = [PartyPendingRequest]()
    private var peers = [UUID: Peer]()
    private var connectionDeadline: Double?
    private var status = "Host a Wi-Fi party or join a friend on the same network."

    private let statusLabel = NSTextField(wrappingLabelWithString: "")

    // Host info section (Room Code + Wi-Fi address)
    private let hostInfoBox = NSStackView()
    private let roomCodeLabel = NSTextField(labelWithString: "")
    private let addressLabel = NSTextField(labelWithString: "")

    // Inline Host Approval section
    private let approvalBox = NSStackView()
    private let approvalLabel = NSTextField(wrappingLabelWithString: "")
    private let approvalButtons = NSStackView()

    // Browse / Join section
    private let joinBox = NSStackView()
    private let hostChoices = NSPopUpButton()
    private let manualAddressField = NSTextField()
    private let roomCodeField = NSTextField()

    private let actions = NSStackView()
    private var sendPetButton: NSButton?
    private var panel: NSPanel?
    private var afterReturn: (() -> Void)?

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var guest: PartyVisit? { peers.values.first(where: { !$0.visit.hosting })?.visit }
    private var localDeviceName: String {
        PartyHandshakeCore.sanitizeName(Host.current().localizedName ?? "Dance Pet", fallback: "Dance Pet")
    }

    var audio: AudioState.Snapshot? { guest?.audio }
    var home: BeamPresence { guest?.presence ?? BeamPresence(visible: true) }
    var petIsTraveling: Bool { mode == .joining || guest != nil }

    func show() {
        if panel == nil {
            buildPanel()
        }
        refresh()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildPanel() {
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 180),
                             styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        window.title = "Wi-Fi Dance Party"
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating

        // Host info section
        roomCodeLabel.font = NSFont.monospacedSystemFont(ofSize: 20, weight: .bold)
        roomCodeLabel.isSelectable = true
        addressLabel.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        addressLabel.textColor = .secondaryLabelColor
        addressLabel.isSelectable = true
        hostInfoBox.orientation = .vertical
        hostInfoBox.alignment = .leading
        hostInfoBox.spacing = 4
        hostInfoBox.addArrangedSubview(roomCodeLabel)
        hostInfoBox.addArrangedSubview(addressLabel)

        // Inline approval section
        approvalLabel.font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let allowBtn = NSButton(title: "Allow", target: self, action: #selector(approvePending))
        allowBtn.bezelStyle = .rounded
        allowBtn.keyEquivalent = "\r"
        let denyBtn = NSButton(title: "Deny", target: self, action: #selector(denyPending))
        denyBtn.bezelStyle = .rounded
        approvalButtons.orientation = .horizontal
        approvalButtons.spacing = 8
        approvalButtons.addArrangedSubview(allowBtn)
        approvalButtons.addArrangedSubview(denyBtn)

        approvalBox.orientation = .vertical
        approvalBox.alignment = .leading
        approvalBox.spacing = 8
        approvalBox.addArrangedSubview(approvalLabel)
        approvalBox.addArrangedSubview(approvalButtons)

        // Join section
        manualAddressField.placeholderString = "Optional: host IP:port (e.g. 192.168.1.42:54321)"
        manualAddressField.delegate = self
        roomCodeField.placeholderString = "Room code (XXXX-XXXX)"
        roomCodeField.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
        roomCodeField.delegate = self

        joinBox.orientation = .vertical
        joinBox.alignment = .leading
        joinBox.spacing = 8
        joinBox.addArrangedSubview(hostChoices)
        joinBox.addArrangedSubview(manualAddressField)
        joinBox.addArrangedSubview(roomCodeField)

        actions.orientation = .horizontal
        actions.spacing = 8

        let stack = NSStackView(views: [statusLabel, hostInfoBox, approvalBox, joinBox, actions])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = window.contentView!
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            statusLabel.widthAnchor.constraint(equalToConstant: 388),
            approvalLabel.widthAnchor.constraint(equalToConstant: 388),
            hostChoices.widthAnchor.constraint(equalToConstant: 388),
            manualAddressField.widthAnchor.constraint(equalToConstant: 388),
            roomCodeField.widthAnchor.constraint(equalToConstant: 388),
        ])
        window.center()
        panel = window
    }

    func controlTextDidChange(_ obj: Notification) {
        updateSendPetButtonState()
    }

    private func updateSendPetButtonState() {
        guard mode == .browsing, let sendPetButton else { return }
        let hasHost = hostChoices.selectedItem?.representedObject != nil
            || !manualAddressField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasCode = !roomCodeField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        sendPetButton.isEnabled = hasHost && hasCode
    }

    private func refresh() {
        guard panel != nil else { return }
        statusLabel.stringValue = status
        for button in actions.arrangedSubviews { actions.removeView(button) }
        sendPetButton = nil

        func addButton(_ title: String, _ action: Selector) -> NSButton {
            let b = NSButton(title: title, target: self, action: action)
            actions.addArrangedSubview(b)
            return b
        }

        hostInfoBox.isHidden = mode != .hosting
        approvalBox.isHidden = mode != .hosting || pendingApprovals.isEmpty
        joinBox.isHidden = mode != .browsing

        switch mode {
        case .idle:
            _ = addButton("Host a Party", #selector(host))
            _ = addButton("Find Wi-Fi Parties", #selector(browse))

        case .hosting:
            if let server = hostServer {
                roomCodeLabel.stringValue = "Room Code: \(server.roomCode)"
                let ip = PartyAddress.localLANIPv4() ?? "127.0.0.1"
                addressLabel.stringValue = server.port > 0 ? "Wi-Fi Address: \(ip):\(server.port)" : "Starting listener…"
            }
            if let first = pendingApprovals.first {
                let extra = pendingApprovals.count > 1 ? " (+\(pendingApprovals.count - 1) more)" : ""
                approvalLabel.stringValue = "\(first.guestName) (\(first.peerIP)) wants to join\(extra)"
            }
            _ = addButton("New Code", #selector(rotateCode))
            _ = addButton("End Party", #selector(stop))

        case .browsing:
            let previous = hostChoices.selectedItem?.representedObject as? UUID
            hostChoices.removeAllItems()
            for host in discoveredHosts {
                hostChoices.addItem(withTitle: "\(host.name) (\(host.ip):\(host.port))")
                hostChoices.lastItem?.representedObject = host.id
                if host.id == previous { hostChoices.select(hostChoices.lastItem) }
            }
            if hostChoices.numberOfItems == 0 {
                hostChoices.addItem(withTitle: "Searching on Wi-Fi…")
            }
            sendPetButton = addButton("Send My Pet", #selector(join))
            _ = addButton("Cancel", #selector(stop))
            updateSendPetButtonState()

        case .joining:
            _ = addButton(guest == nil ? "Cancel" : "Bring My Pet Home", #selector(stop))

        case .ending:
            break
        }

        panel?.layoutIfNeeded()
    }

    @objc private func host() {
        guard mode == .idle else { return }
        mode = .hosting
        pendingApprovals.removeAll()
        status = "Opening your Wi-Fi party…"

        do {
            let server = try PartyHostServer(hostName: localDeviceName)
            hostServer = server
            server.onStarted = { [weak self] _, _ in
                self?.updateHostStatus()
            }
            server.onRoomCodeRotated = { [weak self] _, automatic in
                guard let self, self.mode == .hosting else { return }
                self.pendingApprovals.removeAll()
                if automatic {
                    self.status = "Room code rotated automatically after repeated failed attempts."
                }
                self.refresh()
            }
            server.onApprovalRequested = { [weak self] request in
                guard let self, self.mode == .hosting else { request.deny(); return }
                self.pendingApprovals.append(request)
                self.show()
            }
            server.onApprovalExpired = { [weak self] id in
                guard let self else { return }
                self.pendingApprovals.removeAll { $0.id == id }
                self.refresh()
            }
            server.onGuestConnected = { [weak self] id, _, stream in
                guard let self else { stream.close(); return }
                self.pendingApprovals.removeAll { $0.id == id }
                self.connect(id, stream: stream)
            }
            server.onAuthFailed = { [weak self] peerIP, _ in
                guard let self, self.mode == .hosting else { return }
                self.status = "Blocked an unauthenticated join attempt from \(peerIP)."
                self.refresh()
            }
            server.onError = { [weak self] reason in
                self?.networkFailed(reason)
            }
            try server.start()
        } catch {
            networkFailed("Could not open the Wi-Fi party listener.")
            return
        }
        refresh()
    }

    @objc private func browse() {
        guard mode == .idle else { return }
        mode = .browsing
        discoveredHosts.removeAll()
        status = "Choose a Wi-Fi host or enter IP:port, then enter the host’s room code."

        let client = PartyGuestClient()
        guestClient = client
        client.onHostsUpdated = { [weak self] hosts in
            guard let self, self.mode == .browsing else { return }
            self.discoveredHosts = hosts
            self.refresh()
        }
        client.onStatusChanged = { [weak self] message in
            guard let self, self.mode == .joining else { return }
            self.status = message
            self.refresh()
        }
        client.onConnected = { [weak self] id, _, stream in
            self?.connect(id, stream: stream)
        }
        client.onFailed = { [weak self] reason in
            self?.networkFailed(reason)
        }
        client.startBrowsing()
        refresh()
    }

    @objc private func rotateCode() {
        guard mode == .hosting else { return }
        _ = hostServer?.rotateRoomCode(automatic: false)
        updateHostStatus()
    }

    @objc private func approvePending() {
        guard mode == .hosting, !pendingApprovals.isEmpty else { return }
        let request = pendingApprovals.removeFirst()
        request.approve()
        refresh()
    }

    @objc private func denyPending() {
        guard mode == .hosting, !pendingApprovals.isEmpty else { return }
        let request = pendingApprovals.removeFirst()
        request.deny()
        refresh()
    }

    @objc private func join() {
        guard mode == .browsing else { return }
        let manualText = manualAddressField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetHost: String
        let targetPort: UInt16
        let displayTarget: String

        if !manualText.isEmpty {
            guard let parsed = PartyAddress.parseHostPort(manualText) else {
                status = "Enter a valid local Wi-Fi IP:port (e.g. 192.168.1.42:54321)."
                refresh()
                return
            }
            targetHost = parsed.host
            targetPort = parsed.port
            displayTarget = "\(targetHost):\(targetPort)"
        } else if let selectedID = hostChoices.selectedItem?.representedObject as? UUID,
                  let chosen = discoveredHosts.first(where: { $0.id == selectedID }) {
            targetHost = chosen.ip
            targetPort = chosen.port
            displayTarget = chosen.name
        } else {
            status = "Select a discovered Wi-Fi host or enter IP:port."
            refresh()
            return
        }

        let code = roomCodeField.stringValue
        guard PartyRoomCode.isValid(code) else {
            status = "Enter the host’s 8-character room code (XXXX-XXXX)."
            refresh()
            return
        }

        mode = .joining
        connectionDeadline = now + 45
        status = "Authenticating with \(displayTarget)…"
        guestClient?.connect(host: targetHost, port: targetPort, roomCode: code, guestName: localDeviceName)
        refresh()
    }

    private func connect(_ id: UUID, stream: PartyConnection) {
        let hosting = mode == .hosting
        guard hosting || mode == .joining,
              peers[id] == nil,
              peers.count < (hosting ? PartyHostServer.maxActiveGuests : 1) else {
            stream.close()
            return
        }
        connectionDeadline = nil
        let visit = PartyVisit(hosting: hosting, now: now) { [weak stream] in stream?.send($0) }
        let occupied = Set(peers.values.compactMap { $0.visitor?.slot })
        let visitor = hosting ? PartyVisitor(slot: (0..<PartyHostServer.maxActiveGuests).first { !occupied.contains($0) }!) : nil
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
        if hosting {
            updateHostStatus()
        } else {
            status = "Synchronizing the teleport…"
            refresh()
        }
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
        status = count == 0
            ? "Hosting on Wi-Fi. Share the room code with friends to let them request entry."
            : "Hosting on Wi-Fi with \(count) visiting \(count == 1 ? "pet" : "pets")."
        refresh()
    }

    private func networkFailed(_ reason: String) {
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
        for req in pendingApprovals { req.deny() }
        pendingApprovals.removeAll()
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
        hostServer?.stop()
        hostServer = nil
        guestClient?.stop()
        guestClient = nil
        discoveredHosts.removeAll()
        pendingApprovals.removeAll()
        mode = .idle
        refresh()
        if let completion = afterReturn {
            afterReturn = nil
            DispatchQueue.main.async(execute: completion)
        }
    }

    func tick(now: Double, local: AudioState.Snapshot, hostWindow: NSWindow?, render: () -> Data?) {
        if let deadline = connectionDeadline, now > deadline {
            networkFailed("The host did not answer. Check the room code and try again.")
        }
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
                } else if mode == .hosting {
                    updateHostStatus()
                }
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
