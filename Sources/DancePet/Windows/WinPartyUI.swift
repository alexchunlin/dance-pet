#if os(Windows)
import CWinPlatform
import Dispatch
import Foundation
import WinSDK

// MARK: - Win32 Helpers Shared Across Windows UI

enum WinUI {
    static let arrowCursor = UnsafePointer<WCHAR>(bitPattern: 32512) // IDC_ARROW
    static let topmostHwnd = HWND(bitPattern: -1)                    // HWND_TOPMOST
    static let useDefault = Int32(bitPattern: 0x8000_0000)           // CW_USEDEFAULT
    static let partyWakeMsg: UINT = UINT(WM_USER) + 17

    static func withWide<R>(_ string: String, _ body: (UnsafePointer<WCHAR>) -> R) -> R {
        var units = Array(string.utf16)
        units.append(0)
        return units.withUnsafeBufferPointer { body($0.baseAddress!) }
    }

    static func setText(_ hwnd: HWND?, _ text: String) {
        guard let hwnd else { return }
        withWide(text) { _ = SetWindowTextW(hwnd, $0) }
    }

    static func getText(_ hwnd: HWND?) -> String {
        guard let hwnd else { return "" }
        let len = Int(GetWindowTextLengthW(hwnd))
        guard len > 0 else { return "" }
        var buf = [WCHAR](repeating: 0, count: len + 1)
        _ = buf.withUnsafeMutableBufferPointer { ptr in
            GetWindowTextW(hwnd, ptr.baseAddress, Int32(len + 1))
        }
        return String(decodingCString: buf, as: UTF16.self)
    }

    static func makeFont(height: Int32, bold: Bool = false, mono: Bool = false) -> HFONT? {
        let face = mono ? "Consolas" : "Segoe UI"
        return withWide(face) { ptr in
            CreateFontW(
                -height, 0, 0, 0,
                bold ? FW_BOLD : FW_NORMAL,
                0, 0, 0,
                DWORD(DEFAULT_CHARSET),
                DWORD(OUT_DEFAULT_PRECIS),
                DWORD(CLIP_DEFAULT_PRECIS),
                DWORD(CLEARTYPE_QUALITY),
                DWORD(mono ? FIXED_PITCH : DEFAULT_PITCH),
                ptr
            )
        }
    }

    static func applyFont(_ hwnd: HWND?, _ font: HFONT?) {
        guard let hwnd, let font else { return }
        _ = SendMessageW(hwnd, UINT(WM_SETFONT), WPARAM(UInt(bitPattern: font)), LPARAM(1))
    }

    static func presentLayered(hwnd: HWND, canvas: CGContext, origin: POINT? = nil) {
        guard let rawHdc = canvas.hdc else { return }
        let srcDC = rawHdc.assumingMemoryBound(to: HDC__.self)
        let screenDC = GetDC(nil)
        defer { ReleaseDC(nil, screenDC) }
        var ptSrc = POINT(x: 0, y: 0)
        var sz = SIZE(cx: Int32(canvas.width), cy: Int32(canvas.height))
        var blend = BLENDFUNCTION(
            BlendOp: BYTE(AC_SRC_OVER),
            BlendFlags: 0,
            SourceConstantAlpha: 255,
            AlphaFormat: BYTE(AC_SRC_ALPHA)
        )
        if var dst = origin {
            _ = UpdateLayeredWindow(hwnd, screenDC, &dst, &sz, srcDC, &ptSrc, 0, &blend, DWORD(ULW_ALPHA))
        } else {
            _ = UpdateLayeredWindow(hwnd, screenDC, nil, &sz, srcDC, &ptSrc, 0, &blend, DWORD(ULW_ALPHA))
        }
    }

    static func workArea() -> RECT {
        var rect = RECT(left: 0, top: 0, right: 1280, bottom: 720)
        _ = SystemParametersInfoW(UINT(SPI_GETWORKAREA), 0, &rect, 0)
        return rect
    }
}

// MARK: - Layered Transparent Visitor Window

final class WinPartyVisitor {
    private static let className = "DancePetWinVisitorClass"
    private static var classRegistered = false

    let slot: Int
    var sprite: CGImage?
    var presence = BeamPresence(visible: false)

    private var hwnd: HWND?
    private var canvas: CGContext?
    private var width = 0
    private var height = 0

    init(slot: Int) {
        self.slot = slot
        ensureWindow()
    }

    deinit {
        dismiss()
    }

    private static func registerClassIfNeeded() {
        guard !classRegistered else { return }
        let hInstance = GetModuleHandleW(nil)
        WinUI.withWide(className) { clsPtr in
            var wc = WNDCLASSEXW()
            wc.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
            wc.style = UINT(CS_HREDRAW | CS_VREDRAW)
            wc.lpfnWndProc = { hwnd, msg, wParam, lParam in
                DefWindowProcW(hwnd, msg, wParam, lParam)
            }
            wc.hInstance = hInstance
            wc.hCursor = LoadCursorW(nil, WinUI.arrowCursor)
            wc.lpszClassName = clsPtr
            _ = RegisterClassExW(&wc)
        }
        classRegistered = true
    }

    private func ensureWindow() {
        Self.registerClassIfNeeded()
        let hInstance = GetModuleHandleW(nil)
        let exStyle = DWORD(WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE)
        let style = DWORD(0x8000_0000) // WS_POPUP
        WinUI.withWide(Self.className) { clsPtr in
            WinUI.withWide("Dance Pet Visitor") { titlePtr in
                hwnd = CreateWindowExW(
                    exStyle, clsPtr, titlePtr, style,
                    0, 0, 200, 250,
                    nil, nil, hInstance, nil
                )
            }
        }
    }

    func positionAndDraw(by hostHwnd: HWND, now: Double) {
        guard let hwnd else { return }
        var hostRect = RECT()
        guard GetWindowRect(hostHwnd, &hostRect) else { return }
        let hostW = Int(hostRect.right - hostRect.left)
        let hostH = Int(hostRect.bottom - hostRect.top)
        guard hostW > 0, hostH > 0 else { return }

        let work = WinUI.workArea()
        let stride = max(1, Int((Double(hostW) * 0.85).rounded()))
        let left = max(0, Int(hostRect.left - work.left) / stride)
        let right = max(0, Int(work.right - hostRect.right) / stride)
        let columns = max(1, left + right + 1)
        let seat = slot + 1
        let column = seat % columns
        let row = seat / columns
        let dx = column <= left ? -column : column - left
        let x = min(Int(work.right) - hostW, max(Int(work.left), Int(hostRect.left) + dx * stride))
        // Win32 Y grows downward; stack upward first, then downward if near top edge.
        let up = Int(hostRect.top) - row * hostH
        let y = up >= Int(work.top) ? up : min(Int(work.bottom) - hostH, Int(hostRect.top) + row * hostH)

        if width != hostW || height != hostH || canvas == nil {
            width = hostW
            height = hostH
            canvas = CGContext(width: hostW, height: hostH)
        }
        guard let g = canvas else { return }
        g.clearAll()
        if let sprite {
            CGContext.withCurrent(g) {
                g.saveGState()
                let stageRect = CGRect(origin: .zero, size: PetCanvas.size)
                g.scaleBy(x: CGFloat(hostW) / stageRect.width, y: CGFloat(hostH) / stageRect.height)
                g.interpolationQuality = .none
                presence.draw(in: g, now: now) {
                    g.draw(sprite, in: stageRect)
                }
                g.restoreGState()
            }
        }

        if !IsWindowVisible(hwnd) {
            _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE)
        }
        WinUI.presentLayered(hwnd: hwnd, canvas: g, origin: POINT(x: Int32(x), y: Int32(y)))
    }

    func dismiss() {
        if let h = hwnd {
            DestroyWindow(h)
            hwnd = nil
        }
        canvas = nil
    }
}

// MARK: - Wi-Fi Dance Party Dialog & Controller

final class WinPartyUI {
    private static let className = "DancePetWinPartyClass"
    private static var classRegistered = false
    private static var instances = [HWND: WinPartyUI]()

    private enum Mode { case idle, hosting, browsing, joining, ending }
    private struct Peer {
        let visit: PartyVisit
        let stream: PartyConnection
        let visitor: WinPartyVisitor?
    }

    private enum ControlID: Int {
        case hostBtn = 2001
        case browseBtn = 2002
        case newCodeBtn = 2003
        case stopBtn = 2004
        case allowBtn = 2005
        case denyBtn = 2006
        case hostCombo = 2007
        case manualEdit = 2008
        case codeEdit = 2009
        case sendPetBtn = 2010
        case cancelBtn = 2011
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

    // Thread-safe bridge from background party callbacks to the Win32 UI thread.
    private let callbackQueue = DispatchQueue(label: "dancepet.win.party.callbacks")
    private let actionLock = NSLock()
    private var pendingActions = [() -> Void]()
    weak var wakeTarget: WinApp?

    // Win32 handles
    private var hwnd: HWND?
    private var uiFont: HFONT?
    private var boldFont: HFONT?
    private var monoFont: HFONT?

    private var statusLabel: HWND?
    private var roomCodeLabel: HWND?
    private var addressLabel: HWND?
    private var approvalLabel: HWND?
    private var allowBtn: HWND?
    private var denyBtn: HWND?
    private var hostCombo: HWND?
    private var manualHint: HWND?
    private var manualEdit: HWND?
    private var codeHint: HWND?
    private var codeEdit: HWND?
    private var hostBtn: HWND?
    private var browseBtn: HWND?
    private var newCodeBtn: HWND?
    private var stopBtn: HWND?
    private var sendPetBtn: HWND?
    private var cancelBtn: HWND?

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var guest: PartyVisit? { peers.values.first(where: { !$0.visit.hosting })?.visit }
    private var localDeviceName: String {
        let env = ProcessInfo.processInfo.environment
        let raw = env["COMPUTERNAME"] ?? ProcessInfo.processInfo.hostName
        return PartyHandshakeCore.sanitizeName(raw, fallback: "Windows Pet")
    }

    var audio: AudioState.Snapshot? { guest?.audio }
    var home: BeamPresence { guest?.presence ?? BeamPresence(visible: true) }
    var petIsTraveling: Bool { mode == .joining || guest != nil }

    deinit {
        destroyWindow()
    }

    private func onUIThread(_ block: @escaping () -> Void) {
        actionLock.lock()
        pendingActions.append(block)
        actionLock.unlock()
        wakeTarget?.postPartyWake()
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
        if hwnd == nil {
            buildWindow()
        }
        refreshUI()
        if let hwnd {
            _ = ShowWindow(hwnd, SW_SHOWNORMAL)
            _ = SetForegroundWindow(hwnd)
        }
    }

    func destroyWindow() {
        hostServer?.stop()
        hostServer = nil
        guestClient?.stop()
        guestClient = nil
        for peer in peers.values {
            peer.stream.ended = nil
            peer.stream.close()
            peer.visitor?.dismiss()
        }
        peers.removeAll()
        if let hwnd {
            Self.instances.removeValue(forKey: hwnd)
            DestroyWindow(hwnd)
            self.hwnd = nil
        }
        if let f = uiFont { DeleteObject(UnsafeMutableRawPointer(f)); uiFont = nil }
        if let f = boldFont { DeleteObject(UnsafeMutableRawPointer(f)); boldFont = nil }
        if let f = monoFont { DeleteObject(UnsafeMutableRawPointer(f)); monoFont = nil }
    }

    func returnPetsBeforeQuit(_ completion: @escaping () -> Void) -> Bool {
        guard !peers.isEmpty else { return false }
        afterReturn = completion
        stopParty()
        return true
    }

    func tick(now: Double, local: AudioState.Snapshot, hostHwnd: HWND?, render: () -> Data?) {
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
                if let visitor = peer.visitor, let hostHwnd {
                    visitor.presence = peer.visit.presence
                    visitor.positionAndDraw(by: hostHwnd, now: now)
                }
            }
        }
        if mode == .ending, peers.isEmpty {
            status = "Party closed."
            reset()
        }
    }

    // MARK: - Window Construction

    private static func registerClassIfNeeded() {
        guard !classRegistered else { return }
        let hInstance = GetModuleHandleW(nil)
        WinUI.withWide(className) { clsPtr in
            var wc = WNDCLASSEXW()
            wc.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
            wc.style = UINT(CS_HREDRAW | CS_VREDRAW)
            wc.lpfnWndProc = winPartyWndProc
            wc.hInstance = hInstance
            wc.hCursor = LoadCursorW(nil, WinUI.arrowCursor)
            wc.hbrBackground = HBRUSH(bitPattern: Int(COLOR_BTNFACE + 1))
            wc.lpszClassName = clsPtr
            _ = RegisterClassExW(&wc)
        }
        classRegistered = true
    }

    private func buildWindow() {
        Self.registerClassIfNeeded()
        let hInstance = GetModuleHandleW(nil)
        let work = WinUI.workArea()
        let w: Int32 = 450
        let h: Int32 = 340
        let x = work.left + (work.right - work.left - w) / 2
        let y = work.top + (work.bottom - work.top - h) / 2

        let style = DWORD(WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU)
        let exStyle = DWORD(WS_EX_TOPMOST | WS_EX_TOOLWINDOW)
        WinUI.withWide(Self.className) { clsPtr in
            WinUI.withWide("Wi-Fi Dance Party") { titlePtr in
                hwnd = CreateWindowExW(
                    exStyle, clsPtr, titlePtr, style,
                    x, y, w, h,
                    nil, nil, hInstance, nil
                )
            }
        }
        guard let hwnd else { return }
        Self.instances[hwnd] = self

        uiFont = WinUI.makeFont(height: 15, bold: false)
        boldFont = WinUI.makeFont(height: 16, bold: true)
        monoFont = WinUI.makeFont(height: 20, bold: true, mono: true)

        func makeControl(
            _ cls: String,
            _ text: String,
            style: DWORD,
            exStyle: DWORD = 0,
            x: Int32, y: Int32, w: Int32, h: Int32,
            id: ControlID? = nil,
            font: HFONT? = nil
        ) -> HWND? {
            let menu = id.flatMap { HMENU(bitPattern: $0.rawValue) }
            let ctrl = WinUI.withWide(cls) { cPtr in
                WinUI.withWide(text) { tPtr in
                    CreateWindowExW(exStyle, cPtr, tPtr, style, x, y, w, h, hwnd, menu, hInstance, nil)
                }
            }
            WinUI.applyFont(ctrl, font ?? uiFont)
            return ctrl
        }

        statusLabel = makeControl("STATIC", status, style: DWORD(WS_CHILD | WS_VISIBLE), x: 16, y: 14, w: 404, h: 40)

        // Hosting info
        roomCodeLabel = makeControl("STATIC", "", style: DWORD(WS_CHILD), x: 16, y: 60, w: 404, h: 28, font: monoFont)
        addressLabel = makeControl("STATIC", "", style: DWORD(WS_CHILD), x: 16, y: 92, w: 404, h: 22)

        // Inline approval
        approvalLabel = makeControl("STATIC", "", style: DWORD(WS_CHILD), x: 16, y: 126, w: 404, h: 36, font: boldFont)
        allowBtn = makeControl("BUTTON", "Allow", style: DWORD(WS_CHILD | BS_PUSHBUTTON), x: 16, y: 168, w: 100, h: 30, id: .allowBtn)
        denyBtn = makeControl("BUTTON", "Deny", style: DWORD(WS_CHILD | BS_PUSHBUTTON), x: 126, y: 168, w: 100, h: 30, id: .denyBtn)

        // Join controls
        hostCombo = makeControl(
            "COMBOBOX", "",
            style: DWORD(WS_CHILD | CBS_DROPDOWNLIST | WS_VSCROLL),
            x: 16, y: 64, w: 404, h: 160,
            id: .hostCombo
        )
        manualHint = makeControl("STATIC", "Or enter host IP:port (e.g. 192.168.1.42:54321):", style: DWORD(WS_CHILD), x: 16, y: 100, w: 404, h: 18)
        manualEdit = makeControl(
            "EDIT", "",
            style: DWORD(WS_CHILD | WS_BORDER | ES_AUTOHSCROLL),
            exStyle: DWORD(WS_EX_CLIENTEDGE),
            x: 16, y: 120, w: 404, h: 26,
            id: .manualEdit
        )
        codeHint = makeControl("STATIC", "Host room code (XXXX-XXXX):", style: DWORD(WS_CHILD), x: 16, y: 156, w: 404, h: 18)
        codeEdit = makeControl(
            "EDIT", "",
            style: DWORD(WS_CHILD | WS_BORDER | ES_AUTOHSCROLL | ES_UPPERCASE),
            exStyle: DWORD(WS_EX_CLIENTEDGE),
            x: 16, y: 176, w: 220, h: 28,
            id: .codeEdit
        )

        // Action row at bottom
        hostBtn = makeControl("BUTTON", "Host a Party", style: DWORD(WS_CHILD | BS_PUSHBUTTON), x: 16, y: 256, w: 130, h: 32, id: .hostBtn)
        browseBtn = makeControl("BUTTON", "Find Wi-Fi Parties", style: DWORD(WS_CHILD | BS_PUSHBUTTON), x: 158, y: 256, w: 150, h: 32, id: .browseBtn)
        newCodeBtn = makeControl("BUTTON", "New Code", style: DWORD(WS_CHILD | BS_PUSHBUTTON), x: 16, y: 256, w: 110, h: 32, id: .newCodeBtn)
        stopBtn = makeControl("BUTTON", "End Party", style: DWORD(WS_CHILD | BS_PUSHBUTTON), x: 138, y: 256, w: 150, h: 32, id: .stopBtn)
        sendPetBtn = makeControl("BUTTON", "Send My Pet", style: DWORD(WS_CHILD | BS_PUSHBUTTON), x: 16, y: 256, w: 130, h: 32, id: .sendPetBtn)
        cancelBtn = makeControl("BUTTON", "Cancel", style: DWORD(WS_CHILD | BS_PUSHBUTTON), x: 158, y: 256, w: 150, h: 32, id: .cancelBtn)
    }

    private func setVisible(_ ctrl: HWND?, _ visible: Bool) {
        guard let ctrl else { return }
        _ = ShowWindow(ctrl, visible ? SW_SHOW : SW_HIDE)
    }

    private func refreshUI() {
        guard hwnd != nil else { return }
        WinUI.setText(statusLabel, status)

        let isIdle = mode == .idle
        let isHosting = mode == .hosting
        let isBrowsing = mode == .browsing
        let isJoining = mode == .joining
        let hasApproval = isHosting && !pendingApprovals.isEmpty

        setVisible(roomCodeLabel, isHosting)
        setVisible(addressLabel, isHosting)
        setVisible(approvalLabel, hasApproval)
        setVisible(allowBtn, hasApproval)
        setVisible(denyBtn, hasApproval)

        setVisible(hostCombo, isBrowsing)
        setVisible(manualHint, isBrowsing)
        setVisible(manualEdit, isBrowsing)
        setVisible(codeHint, isBrowsing)
        setVisible(codeEdit, isBrowsing)

        setVisible(hostBtn, isIdle)
        setVisible(browseBtn, isIdle)
        setVisible(newCodeBtn, isHosting)
        setVisible(stopBtn, isHosting || isJoining)
        setVisible(sendPetBtn, isBrowsing)
        setVisible(cancelBtn, isBrowsing)

        if isHosting, let server = hostServer {
            WinUI.setText(roomCodeLabel, "Room Code: \(server.roomCode)")
            let ip = PartyAddress.localLANIPv4() ?? "127.0.0.1"
            WinUI.setText(addressLabel, server.port > 0 ? "Wi-Fi Address: \(ip):\(server.port)" : "Starting listener...")
            WinUI.setText(stopBtn, "End Party")
            if let first = pendingApprovals.first {
                let extra = pendingApprovals.count > 1 ? " (+\(pendingApprovals.count - 1) more)" : ""
                WinUI.setText(approvalLabel, "\(first.guestName) (\(first.peerIP)) wants to join\(extra)")
            }
        } else if isBrowsing {
            refreshHostCombo()
            updateSendPetButtonState()
        } else if isJoining {
            WinUI.setText(stopBtn, guest == nil ? "Cancel" : "Bring My Pet Home")
        }
    }

    private func refreshHostCombo() {
        guard let combo = hostCombo else { return }
        let prevIndex = Int(SendMessageW(combo, UINT(CB_GETCURSEL), 0, 0))
        _ = SendMessageW(combo, UINT(CB_RESETCONTENT), 0, 0)
        if discoveredHosts.isEmpty {
            WinUI.withWide("Searching on Wi-Fi...") { ptr in
                _ = SendMessageW(combo, UINT(CB_ADDSTRING), 0, LPARAM(Int(bitPattern: ptr)))
            }
            _ = SendMessageW(combo, UINT(CB_SETCURSEL), 0, 0)
        } else {
            for h in discoveredHosts {
                let title = "\(h.name) (\(h.ip):\(h.port))"
                WinUI.withWide(title) { ptr in
                    _ = SendMessageW(combo, UINT(CB_ADDSTRING), 0, LPARAM(Int(bitPattern: ptr)))
                }
            }
            let sel = (prevIndex >= 0 && prevIndex < discoveredHosts.count) ? prevIndex : 0
            _ = SendMessageW(combo, UINT(CB_SETCURSEL), WPARAM(sel), 0)
        }
    }

    private func updateSendPetButtonState() {
        guard mode == .browsing, let sendPetBtn else { return }
        let manual = WinUI.getText(manualEdit).trimmingCharacters(in: .whitespacesAndNewlines)
        let code = WinUI.getText(codeEdit).trimmingCharacters(in: .whitespacesAndNewlines)
        let hasHost = !discoveredHosts.isEmpty || !manual.isEmpty
        _ = EnableWindow(sendPetBtn, hasHost && !code.isEmpty)
    }

    fileprivate func handleCommand(id: Int, notify: Int) {
        if id == ControlID.manualEdit.rawValue || id == ControlID.codeEdit.rawValue {
            if notify == Int(EN_CHANGE) {
                updateSendPetButtonState()
            }
            return
        }
        guard notify == Int(BN_CLICKED) || notify == Int(CBN_SELCHANGE) else { return }
        switch ControlID(rawValue: id) {
        case .hostBtn: startHosting()
        case .browseBtn: startBrowsing()
        case .newCodeBtn: rotateCode()
        case .stopBtn, .cancelBtn: stopParty()
        case .allowBtn: approvePending()
        case .denyBtn: denyPending()
        case .sendPetBtn: joinSelectedHost()
        case .hostCombo: updateSendPetButtonState()
        default: break
        }
    }

    // MARK: - Party Actions

    private func startHosting() {
        guard mode == .idle else { return }
        mode = .hosting
        pendingApprovals.removeAll()
        status = "Opening your Wi-Fi party..."

        do {
            let server = try PartyHostServer(hostName: localDeviceName, callbackQueue: callbackQueue)
            hostServer = server
            server.onStarted = { [weak self] _, _ in
                self?.onUIThread { self?.updateHostStatus() }
            }
            server.onRoomCodeRotated = { [weak self] _, automatic in
                self?.onUIThread {
                    guard let self, self.mode == .hosting else { return }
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
        status = "Choose a Wi-Fi host or enter IP:port, then enter the host's room code."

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
            self?.onUIThread { self?.connectPeer(id, stream: stream) }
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
        let manualText = WinUI.getText(manualEdit).trimmingCharacters(in: .whitespacesAndNewlines)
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
        } else if let combo = hostCombo, !discoveredHosts.isEmpty {
            let idx = Int(SendMessageW(combo, UINT(CB_GETCURSEL), 0, 0))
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

        let code = WinUI.getText(codeEdit)
        guard PartyRoomCode.isValid(code) else {
            status = "Enter the host's 8-character room code (XXXX-XXXX)."
            refreshUI()
            return
        }

        mode = .joining
        connectionDeadline = now + 45
        status = "Authenticating with \(displayTarget)..."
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
        let visitor = hosting ? WinPartyVisitor(slot: (0..<PartyHostServer.maxActiveGuests).first { !occupied.contains($0) }!) : nil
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
            status = "Synchronizing the teleport..."
            refreshUI()
        }
    }

    private func phaseChanged(_ visit: PartyVisit) {
        if !visit.hosting {
            switch visit.phase {
            case .visiting: status = "Your pet is visiting and dancing to the host's audio."
            case .returning: status = "Your pet is beaming home..."; mode = .ending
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
        for peer in peers.values { peer.visit.lost(now: now) }
        if peers.isEmpty { reset() } else { refreshUI() }
    }

    private func stopParty() {
        mode = .ending
        connectionDeadline = nil
        status = peers.isEmpty ? "Party closed." : "Beaming visiting pets home..."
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

    fileprivate static func lookup(_ hwnd: HWND?) -> WinPartyUI? {
        guard let hwnd else { return nil }
        return instances[hwnd]
    }
}

private func winPartyWndProc(hwnd: HWND?, msg: UINT, wParam: WPARAM, lParam: LPARAM) -> LRESULT {
    switch msg {
    case UINT(WM_COMMAND):
        if let ui = WinPartyUI.lookup(hwnd) {
            let id = Int(wParam & 0xFFFF)
            let notify = Int((wParam >> 16) & 0xFFFF)
            ui.handleCommand(id: id, notify: notify)
        }
        return 0
    case UINT(WM_CLOSE):
        if let hwnd {
            _ = ShowWindow(hwnd, SW_HIDE)
        }
        return 0
    default:
        return DefWindowProcW(hwnd, msg, wParam, lParam)
    }
}
#endif
