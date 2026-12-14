// The Linux GTK 3 counterpart of NearbyParty (macOS) and WinPartyUI (Windows):
// hosts or joins an encrypted Wi-Fi Dance Party and renders up to 4 visiting pets
// in transparent, always-on-top, click-through GTK windows beside the host pet.

#if os(Linux)
import CGtk
import Dispatch
import Foundation

// MARK: - Transparent Always-On-Top Visitor Window

final class LinuxPartyVisitor {
    let slot: Int
    var sprite: CGImage?
    var presence = BeamPresence(visible: false)

    private var window: Widget?
    private var currentSize: (width: Int32, height: Int32) = (0, 0)
    private var lastOrigin: (x: Int32, y: Int32)?

    init(slot: Int) {
        self.slot = slot
        buildWindow()
    }

    deinit {
        dismiss()
    }

    private func buildWindow() {
        let win = gtk_window_new(GTK_WINDOW_TOPLEVEL)!
        let w: UnsafeMutablePointer<GtkWindow> = cast(win)
        gtk_window_set_title(w, "Dance Pet Visitor")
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
        }

        onEvent(win, "draw") { [weak self] cr in
            self?.draw(OpaquePointer(cr))
            return true
        }
        onSignal(win, "realize") { [weak self] in
            self?.makeClickThrough()
        }
        onEvent(win, "delete-event") { _ in true }
        onSignal(win, "destroy") { [weak self] in
            self?.window = nil
        }

        window = win
    }

    private func makeClickThrough() {
        guard let window, let empty = cairo_region_create() else { return }
        gtk_widget_input_shape_combine_region(window, empty)
        cairo_region_destroy(empty)
    }

    private func draw(_ cr: OpaquePointer?) {
        guard let cr else { return }
        cairo_set_operator(cr, CAIRO_OPERATOR_CLEAR)
        cairo_paint(cr)
        cairo_set_operator(cr, CAIRO_OPERATOR_OVER)

        guard let sprite, currentSize.width > 0, currentSize.height > 0 else { return }
        let g = CGContext(cairo: cr, height: Double(currentSize.height))
        let stageRect = CGRect(origin: .zero, size: PetCanvas.size)
        g.scaleBy(x: Double(currentSize.width) / stageRect.width,
                  y: Double(currentSize.height) / stageRect.height)
        g.interpolationQuality = .none
        presence.draw(in: g, now: ProcessInfo.processInfo.systemUptime) {
            g.draw(sprite, in: stageRect)
        }
    }

    func positionAndRedraw(by hostWindow: Widget) {
        guard let window else { return }
        var hostX: Int32 = 0, hostY: Int32 = 0
        var hostW: Int32 = 0, hostH: Int32 = 0
        gtk_window_get_position(cast(hostWindow), &hostX, &hostY)
        gtk_window_get_size(cast(hostWindow), &hostW, &hostH)
        guard hostW > 0, hostH > 0 else { return }

        var area = GdkRectangle(x: 0, y: 0, width: 1280, height: 720)
        if let display = gdk_display_get_default() {
            let gdkWin = gtk_widget_get_window(hostWindow)
            let monitor = gdkWin.flatMap { gdk_display_get_monitor_at_window(display, $0) }
                ?? gdk_display_get_primary_monitor(display)
                ?? gdk_display_get_monitor(display, 0)
            if let monitor {
                gdk_monitor_get_workarea(monitor, &area)
            }
        }

        let stride = max(1, Int((Double(hostW) * 0.85).rounded()))
        let left = max(0, Int(hostX - area.x) / stride)
        let right = max(0, Int((area.x + area.width) - (hostX + hostW)) / stride)
        let columns = max(1, left + right + 1)
        let seat = slot + 1
        let column = seat % columns
        let row = seat / columns
        let dx = column <= left ? -column : column - left
        let x = Int32(min(Int(area.x + area.width) - Int(hostW),
                          max(Int(area.x), Int(hostX) + dx * stride)))
        // GTK screen Y grows downward; stack upward first, then downward if near top edge.
        let up = Int(hostY) - row * Int(hostH)
        let y = Int32(up >= Int(area.y) ? up : min(Int(area.y + area.height) - Int(hostH), Int(hostY) + row * Int(hostH)))

        let w: UnsafeMutablePointer<GtkWindow> = cast(window)
        if currentSize != (hostW, hostH) {
            currentSize = (hostW, hostH)
            gtk_widget_set_size_request(window, hostW, hostH)
            gtk_window_resize(w, hostW, hostH)
        }
        if lastOrigin == nil || lastOrigin! != (x, y) {
            lastOrigin = (x, y)
            gtk_window_move(w, x, y)
        }
        if gtk_widget_get_visible(window) == 0 {
            gtk_widget_show_all(window)
            makeClickThrough()
        }
        gtk_widget_queue_draw(window)
    }

    func dismiss() {
        if let win = window {
            gtk_widget_destroy(win)
            window = nil
        }
    }
}

// MARK: - Wi-Fi Dance Party Window & Controller

final class LinuxPartyUI {
    private enum Mode { case idle, hosting, browsing, joining, ending }
    private struct Peer {
        let visit: PartyVisit
        let stream: PartyConnection
        let visitor: LinuxPartyVisitor?
    }

    private var mode = Mode.idle
    private var hostServer: PartyHostServer?
    private var guestClient: PartyGuestClient?
    private var discoveredHosts = [DiscoveredPartyHost]()
    private var pendingApprovals = [PartyPendingRequest]()
    private var peers = [Foundation.UUID: Peer]()
    private var connectionDeadline: Double?
    private var status = "Host a Wi-Fi party or join a friend on the same network."
    private var afterReturn: (() -> Void)?

    // Thread-safe queue marshaling network callbacks onto the GTK main thread in tick().
    private let callbackQueue = DispatchQueue(label: "dancepet.linux.party.callbacks")
    private let actionLock = NSLock()
    private var pendingActions = [() -> Void]()

    // GTK widgets
    private var window: Widget?
    private var statusLabel: Widget!
    private var hostInfoBox: Widget!
    private var roomCodeLabel: Widget!
    private var addressLabel: Widget!
    private var approvalBox: Widget!
    private var approvalLabel: Widget!
    private var joinBox: Widget!
    private var hostCombo: Widget!
    private var manualEntry: Widget!
    private var roomCodeEntry: Widget!
    private var hostButton: Widget!
    private var browseButton: Widget!
    private var newCodeButton: Widget!
    private var stopButton: Widget!
    private var sendPetButton: Widget!
    private var cancelBrowseButton: Widget!
    private var updatingHosts = false

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var guest: PartyVisit? { peers.values.first(where: { !$0.visit.hosting })?.visit }
    private var localDeviceName: String {
        PartyHandshakeCore.sanitizeName(ProcessInfo.processInfo.hostName, fallback: "Linux Pet")
    }

    var audio: AudioState.Snapshot? { guest?.audio }
    var home: BeamPresence { guest?.presence ?? BeamPresence(visible: true) }
    var petIsTraveling: Bool { mode == .joining || guest != nil }

    deinit {
        shutdown()
    }

    private func onUIThread(_ block: @escaping () -> Void) {
        actionLock.lock()
        pendingActions.append(block)
        actionLock.unlock()
    }

    func drainEvents() {
        actionLock.lock()
        let actions = pendingActions
        pendingActions.removeAll()
        actionLock.unlock()
        for action in actions {
            action()
        }
    }

    func show() {
        if window == nil {
            buildWindow()
        }
        refreshUI()
        if let window {
            gtk_widget_show(window)
            gtk_window_present(cast(window))
        }
    }

    func shutdown() {
        hostServer?.stop()
        hostServer = nil
        guestClient?.stop()
        guestClient = nil
        for req in pendingApprovals { req.deny() }
        pendingApprovals.removeAll()
        for peer in peers.values {
            peer.stream.ended = nil
            peer.stream.close()
            peer.visitor?.dismiss()
        }
        peers.removeAll()
        actionLock.lock()
        pendingActions.removeAll()
        actionLock.unlock()
        if let win = window {
            gtk_widget_destroy(win)
            window = nil
        }
    }

    func returnPetsBeforeQuit(_ completion: @escaping () -> Void) -> Bool {
        guard !peers.isEmpty else { return false }
        afterReturn = completion
        stopParty()
        return true
    }

    func tick(now: Double, local: AudioState.Snapshot, hostWindow: Widget?, render: () -> Data?) {
        drainEvents()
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
                    visitor.positionAndRedraw(by: hostWindow)
                }
            }
        }
        if mode == .ending, peers.isEmpty {
            status = "Party closed."
            reset()
        }
    }

    // MARK: - Window Construction

    private func buildWindow() {
        let win = gtk_window_new(GTK_WINDOW_TOPLEVEL)!
        let w: UnsafeMutablePointer<GtkWindow> = cast(win)
        gtk_window_set_title(w, "Wi-Fi Dance Party")
        gtk_window_set_default_size(w, 440, 220)
        gtk_window_set_keep_above(w, 1)
        gtk_window_set_position(w, GTK_WIN_POS_CENTER)
        // Closing hides the window so the user can reopen it from the right-click menu.
        onEvent(win, "delete-event") { [win] _ in
            gtk_widget_hide(win)
            return true
        }
        onSignal(win, "destroy") { [weak self] in
            self?.window = nil
        }

        func leftAligned(_ label: Widget, wrap: Bool = false) -> Widget {
            gtk_label_set_xalign(cast(label), 0)
            if wrap {
                gtk_label_set_line_wrap(cast(label), 1)
                gtk_label_set_max_width_chars(cast(label), 52)
            }
            return label
        }

        func button(_ title: String, _ action: @escaping () -> Void) -> Widget {
            let b = gtk_button_new_with_label(title)!
            onSignal(b, "clicked", action)
            return b
        }

        let body = gtk_box_new(GTK_ORIENTATION_VERTICAL, 12)!
        gtk_container_set_border_width(cast(body), 16)

        statusLabel = leftAligned(gtk_label_new(status)!, wrap: true)
        gtk_box_pack_start(cast(body), statusLabel, 0, 0, 0)

        // Host info section
        hostInfoBox = gtk_box_new(GTK_ORIENTATION_VERTICAL, 4)!
        roomCodeLabel = leftAligned(gtk_label_new("")!)
        gtk_label_set_selectable(cast(roomCodeLabel), 1)
        addressLabel = leftAligned(gtk_label_new("")!)
        gtk_label_set_selectable(cast(addressLabel), 1)
        gtk_box_pack_start(cast(hostInfoBox), roomCodeLabel, 0, 0, 0)
        gtk_box_pack_start(cast(hostInfoBox), addressLabel, 0, 0, 0)
        gtk_box_pack_start(cast(body), hostInfoBox, 0, 0, 0)

        // Inline host approval bar
        approvalBox = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8)!
        approvalLabel = leftAligned(gtk_label_new("")!, wrap: true)
        let approvalButtons = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8)!
        let allowBtn = button("Allow") { [weak self] in self?.approvePending() }
        let denyBtn = button("Deny") { [weak self] in self?.denyPending() }
        gtk_box_pack_start(cast(approvalButtons), allowBtn, 0, 0, 0)
        gtk_box_pack_start(cast(approvalButtons), denyBtn, 0, 0, 0)
        gtk_box_pack_start(cast(approvalBox), approvalLabel, 0, 0, 0)
        gtk_box_pack_start(cast(approvalBox), approvalButtons, 0, 0, 0)
        gtk_box_pack_start(cast(body), approvalBox, 0, 0, 0)

        // Browse / Join section
        joinBox = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8)!
        hostCombo = gtk_combo_box_text_new()!
        manualEntry = gtk_entry_new()!
        gtk_entry_set_placeholder_text(cast(manualEntry), "Optional: host IP:port (e.g. 192.168.1.42:54321)")
        roomCodeEntry = gtk_entry_new()!
        gtk_entry_set_placeholder_text(cast(roomCodeEntry), "Room code (XXXX-XXXX)")

        onSignal(hostCombo, "changed") { [weak self] in
            guard let self, !self.updatingHosts else { return }
            self.updateSendPetButtonState()
        }
        onSignal(manualEntry, "changed") { [weak self] in self?.updateSendPetButtonState() }
        onSignal(roomCodeEntry, "changed") { [weak self] in self?.updateSendPetButtonState() }
        onSignal(manualEntry, "activate") { [weak self] in self?.joinSelectedHost() }
        onSignal(roomCodeEntry, "activate") { [weak self] in self?.joinSelectedHost() }

        gtk_box_pack_start(cast(joinBox), hostCombo, 0, 0, 0)
        gtk_box_pack_start(cast(joinBox), manualEntry, 0, 0, 0)
        gtk_box_pack_start(cast(joinBox), roomCodeEntry, 0, 0, 0)
        gtk_box_pack_start(cast(body), joinBox, 0, 0, 0)

        // Action row
        let actions = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 8)!
        hostButton = button("Host a Party") { [weak self] in self?.startHosting() }
        browseButton = button("Find Wi-Fi Parties") { [weak self] in self?.startBrowsing() }
        newCodeButton = button("New Code") { [weak self] in self?.rotateCode() }
        stopButton = button("End Party") { [weak self] in self?.stopParty() }
        sendPetButton = button("Send My Pet") { [weak self] in self?.joinSelectedHost() }
        cancelBrowseButton = button("Cancel") { [weak self] in self?.stopParty() }

        for btn in [hostButton!, browseButton!, newCodeButton!, stopButton!, sendPetButton!, cancelBrowseButton!] {
            gtk_box_pack_start(cast(actions), btn, 0, 0, 0)
        }
        gtk_box_pack_start(cast(body), actions, 0, 0, 0)

        gtk_container_add(cast(win), body)
        gtk_widget_show_all(body)
        window = win
    }

    private func setVisible(_ widget: Widget, _ visible: Bool) {
        if visible {
            gtk_widget_show(widget)
        } else {
            gtk_widget_hide(widget)
        }
    }

    private func entryText(_ entry: Widget) -> String {
        guard let cstr = gtk_entry_get_text(cast(entry)) else { return "" }
        return String(cString: cstr)
    }

    private func refreshUI() {
        guard window != nil else { return }
        gtk_label_set_text(cast(statusLabel), status)

        let isIdle = mode == .idle
        let isHosting = mode == .hosting
        let isBrowsing = mode == .browsing
        let isJoining = mode == .joining
        let hasApproval = isHosting && !pendingApprovals.isEmpty

        setVisible(hostInfoBox, isHosting)
        setVisible(approvalBox, hasApproval)
        setVisible(joinBox, isBrowsing)

        setVisible(hostButton, isIdle)
        setVisible(browseButton, isIdle)
        setVisible(newCodeButton, isHosting)
        setVisible(stopButton, isHosting || isJoining)
        setVisible(sendPetButton, isBrowsing)
        setVisible(cancelBrowseButton, isBrowsing)

        if isHosting, let server = hostServer {
            let codeMarkup = "<span font_family=\"monospace\" size=\"x-large\" weight=\"bold\">Room Code: \(markupEscaped(server.roomCode))</span>"
            gtk_label_set_markup(cast(roomCodeLabel), codeMarkup)
            let ip = PartyAddress.localLANIPv4() ?? "127.0.0.1"
            let addrText = server.port > 0 ? "Wi-Fi Address: \(ip):\(server.port)" : "Starting listener…"
            let addrMarkup = "<span font_family=\"monospace\">\(markupEscaped(addrText))</span>"
            gtk_label_set_markup(cast(addressLabel), addrMarkup)
            gtk_button_set_label(cast(stopButton), "End Party")
            if let first = pendingApprovals.first {
                let extra = pendingApprovals.count > 1 ? " (+\(pendingApprovals.count - 1) more)" : ""
                let msg = "\(first.guestName) (\(first.peerIP)) wants to join\(extra)"
                gtk_label_set_markup(cast(approvalLabel), "<span weight=\"bold\">\(markupEscaped(msg))</span>")
            }
        } else if isBrowsing {
            refreshHostCombo()
            updateSendPetButtonState()
        } else if isJoining {
            gtk_button_set_label(cast(stopButton), guest == nil ? "Cancel" : "Bring My Pet Home")
        }
    }

    private func refreshHostCombo() {
        let combo: UnsafeMutablePointer<GtkComboBoxText> = cast(hostCombo)
        let box: UnsafeMutablePointer<GtkComboBox> = cast(hostCombo)
        let prevIndex = Int(gtk_combo_box_get_active(box))

        updatingHosts = true
        gtk_combo_box_text_remove_all(combo)
        if discoveredHosts.isEmpty {
            gtk_combo_box_text_append_text(combo, "Searching on Wi-Fi…")
            gtk_combo_box_set_active(box, 0)
        } else {
            for host in discoveredHosts {
                gtk_combo_box_text_append_text(combo, "\(host.name) (\(host.ip):\(host.port))")
            }
            let sel = (prevIndex >= 0 && prevIndex < discoveredHosts.count) ? prevIndex : 0
            gtk_combo_box_set_active(box, Int32(sel))
        }
        updatingHosts = false
    }

    private func updateSendPetButtonState() {
        guard mode == .browsing, window != nil else { return }
        let manual = entryText(manualEntry).trimmingCharacters(in: .whitespacesAndNewlines)
        let code = entryText(roomCodeEntry).trimmingCharacters(in: .whitespacesAndNewlines)
        let hasHost = !discoveredHosts.isEmpty || !manual.isEmpty
        gtk_widget_set_sensitive(sendPetButton, (hasHost && !code.isEmpty) ? 1 : 0)
    }

    // MARK: - Party Actions

    private func startHosting() {
        guard mode == .idle else { return }
        mode = .hosting
        pendingApprovals.removeAll()
        status = "Opening your Wi-Fi party…"

        do {
            let server = try PartyHostServer(hostName: localDeviceName, callbackQueue: callbackQueue)
            hostServer = server
            server.onStarted = { [weak self] _, _ in
                self?.onUIThread { self?.updateHostStatus() }
            }
            server.onRoomCodeRotated = { [weak self] _, automatic in
                self?.onUIThread {
                    guard let self, self.mode == .hosting else { return }
                    self.pendingApprovals.removeAll()
                    if automatic {
                        self.status = "Room code rotated automatically after repeated failed attempts."
                    }
                    self.refreshUI()
                }
            }
            server.onApprovalRequested = { [weak self] request in
                self?.onUIThread {
                    guard let self, self.mode == .hosting else { request.deny(); return }
                    self.pendingApprovals.append(request)
                    self.show()
                }
            }
            server.onApprovalExpired = { [weak self] id in
                self?.onUIThread {
                    guard let self else { return }
                    self.pendingApprovals.removeAll { $0.id == id }
                    self.refreshUI()
                }
            }
            server.onGuestConnected = { [weak self] id, _, stream in
                self?.onUIThread {
                    guard let self else { stream.close(); return }
                    self.pendingApprovals.removeAll { $0.id == id }
                    self.connectPeer(id, stream: stream)
                }
            }
            server.onAuthFailed = { [weak self] peerIP, _ in
                self?.onUIThread {
                    guard let self, self.mode == .hosting else { return }
                    self.status = "Blocked an unauthenticated join attempt from \(peerIP)."
                    self.refreshUI()
                }
            }
            server.onError = { [weak self] reason in
                self?.onUIThread { self?.networkFailed(reason) }
            }
            try server.start()
        } catch {
            networkFailed("Could not open the Wi-Fi party listener.")
            return
        }
        refreshUI()
    }

    private func startBrowsing() {
        guard mode == .idle else { return }
        mode = .browsing
        discoveredHosts.removeAll()
        status = "Choose a Wi-Fi host or enter IP:port, then enter the host’s room code."

        let client = PartyGuestClient(callbackQueue: callbackQueue)
        guestClient = client
        client.onHostsUpdated = { [weak self] hosts in
            self?.onUIThread {
                guard let self, self.mode == .browsing else { return }
                self.discoveredHosts = hosts
                self.refreshUI()
            }
        }
        client.onStatusChanged = { [weak self] message in
            self?.onUIThread {
                guard let self, self.mode == .joining else { return }
                self.status = message
                self.refreshUI()
            }
        }
        client.onConnected = { [weak self] id, _, stream in
            guard let self else { stream.close(); return }
            self.onUIThread { [weak self] in
                guard let self else { stream.close(); return }
                self.connectPeer(id, stream: stream)
            }
        }
        client.onFailed = { [weak self] reason in
            self?.onUIThread { self?.networkFailed(reason) }
        }
        client.startBrowsing()
        refreshUI()
    }

    private func rotateCode() {
        guard mode == .hosting else { return }
        _ = hostServer?.rotateRoomCode(automatic: false)
        updateHostStatus()
    }

    private func approvePending() {
        guard mode == .hosting, !pendingApprovals.isEmpty else { return }
        let req = pendingApprovals.removeFirst()
        req.approve()
        refreshUI()
    }

    private func denyPending() {
        guard mode == .hosting, !pendingApprovals.isEmpty else { return }
        let req = pendingApprovals.removeFirst()
        req.deny()
        refreshUI()
    }

    private func joinSelectedHost() {
        guard mode == .browsing else { return }
        let manualText = entryText(manualEntry).trimmingCharacters(in: .whitespacesAndNewlines)
        let targetHost: String
        let targetPort: UInt16
        let displayTarget: String

        if !manualText.isEmpty {
            guard let parsed = PartyAddress.parseHostPort(manualText) else {
                status = "Enter a valid local Wi-Fi IP:port (e.g. 192.168.1.42:54321)."
                refreshUI()
                return
            }
            targetHost = parsed.host
            targetPort = parsed.port
            displayTarget = "\(targetHost):\(targetPort)"
        } else if !discoveredHosts.isEmpty {
            let idx = Int(gtk_combo_box_get_active(cast(hostCombo)))
            guard idx >= 0, idx < discoveredHosts.count else {
                status = "Select a discovered Wi-Fi host or enter IP:port."
                refreshUI()
                return
            }
            let chosen = discoveredHosts[idx]
            targetHost = chosen.ip
            targetPort = chosen.port
            displayTarget = chosen.name
        } else {
            status = "Select a discovered Wi-Fi host or enter IP:port."
            refreshUI()
            return
        }

        let code = entryText(roomCodeEntry)
        guard PartyRoomCode.isValid(code) else {
            status = "Enter the host’s 8-character room code (XXXX-XXXX)."
            refreshUI()
            return
        }

        mode = .joining
        connectionDeadline = now + 45
        status = "Authenticating with \(displayTarget)…"
        guestClient?.connect(host: targetHost, port: targetPort, roomCode: code, guestName: localDeviceName)
        refreshUI()
    }

    private func connectPeer(_ id: Foundation.UUID, stream: PartyConnection) {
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
        let visitor = hosting ? LinuxPartyVisitor(slot: (0..<PartyHostServer.maxActiveGuests).first { !occupied.contains($0) }!) : nil
        visit.display = { [weak visitor] image in visitor?.sprite = image }
        stream.received = { [weak self, weak visit] packet in
            self?.onUIThread {
                guard let self, let visit else { return }
                let phase = visit.phase
                visit.receive(packet, now: self.now)
                if phase != visit.phase { self.phaseChanged(visit) }
            }
        }
        stream.ended = { [weak self, weak visit] in
            self?.onUIThread {
                guard let self, let visit else { return }
                visit.lost(now: self.now)
                self.phaseChanged(visit)
            }
        }
        peers[id] = Peer(visit: visit, stream: stream, visitor: visitor)
        stream.open()
        if hosting {
            updateHostStatus()
        } else {
            status = "Synchronizing the teleport…"
            refreshUI()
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
        refreshUI()
    }

    private func updateHostStatus() {
        guard mode == .hosting else { return }
        let count = peers.count
        status = count == 0
            ? "Hosting on Wi-Fi. Share the room code with friends to let them request entry."
            : "Hosting on Wi-Fi with \(count) visiting \(count == 1 ? "pet" : "pets")."
        refreshUI()
    }

    private func networkFailed(_ reason: String) {
        mode = .ending
        status = reason
        connectionDeadline = nil
        for req in pendingApprovals { req.deny() }
        pendingApprovals.removeAll()
        for peer in peers.values { peer.visit.lost(now: now) }
        if peers.isEmpty { reset() } else { refreshUI() }
    }

    private func stopParty() {
        mode = .ending
        connectionDeadline = nil
        status = peers.isEmpty ? "Party closed." : "Beaming visiting pets home…"
        for req in pendingApprovals { req.deny() }
        pendingApprovals.removeAll()
        for peer in peers.values { peer.visit.leave(now: now) }
        if peers.isEmpty { reset() } else { refreshUI() }
    }

    private func reset() {
        hostServer?.stop()
        hostServer = nil
        guestClient?.stop()
        guestClient = nil
        discoveredHosts.removeAll()
        pendingApprovals.removeAll()
        mode = .idle
        refreshUI()
        if let completion = afterReturn {
            afterReturn = nil
            completion()
        }
    }
}
#endif
