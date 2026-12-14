#if os(Windows)
import Foundation
import WinSDK

/// Windows native Dance Studio tool window for choosing moves and watching live audio meters.
final class WinDanceStudio {
    private static let className = "DancePetWinStudioClass"
    private static var classRegistered = false
    private static var instances = [HWND: WinDanceStudio]()

    private enum ControlID: Int {
        case picker = 3001
        case tourAll = 3002
        case watchRef = 3003
        case tourTurns = 3004
        case tourIsolations = 3005
        case tourParty = 3006
    }

    private let localSource: String
    private let selectMove: (DanceMove?) -> Void
    private let tour: ([DanceMove]) -> Void
    private var currentMove: DanceMove = .kickBounce
    private let meterNames = ["Kick", "Snare", "Hi-hat", "Bass", "Vocal estimate", "Treble", "Onset", "Brightness"]
    private var meterValues = [Double](repeating: 0, count: 8)
    private var lastSelectedComboIndex = 0

    private var hwnd: HWND?
    private var uiFont: HFONT?
    private var titleFont: HFONT?
    private var picker: HWND?
    private var titleLabel: HWND?
    private var detailLabel: HWND?
    private var sourceLabel: HWND?

    var isVisible: Bool {
        guard let hwnd else { return false }
        return IsWindowVisible(hwnd)
    }

    init(simulated: Bool, select: @escaping (DanceMove?) -> Void, tour: @escaping ([DanceMove]) -> Void) {
        self.localSource = simulated ? "Simulated audio • silent preview" : "System audio (WASAPI)"
        self.selectMove = select
        self.tour = tour
        buildWindow()
    }

    deinit {
        destroy()
    }

    func show() {
        guard let hwnd else { return }
        _ = ShowWindow(hwnd, SW_SHOWNORMAL)
        _ = SetForegroundWindow(hwnd)
    }

    func destroy() {
        if let hwnd {
            Self.instances.removeValue(forKey: hwnd)
            DestroyWindow(hwnd)
            self.hwnd = nil
        }
        if let f = uiFont { DeleteObject(UnsafeMutableRawPointer(f)); uiFont = nil }
        if let f = titleFont { DeleteObject(UnsafeMutableRawPointer(f)); titleFont = nil }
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
        visiting: Bool
    ) {
        guard let hwnd else { return }
        currentMove = move
        var sourceParts = [visiting ? "Party host's audio" : localSource]
        if let bpm { sourceParts.append("\(bpm) BPM") }
        if genre != .auto { sourceParts.append(genre.rawValue) }
        WinUI.setText(sourceLabel, sourceParts.joined(separator: " · "))
        let prefix = tourIndex.map { "\($0 + 1)/\(tourCount)  " } ?? ""
        WinUI.setText(titleLabel, prefix + move.title)
        let autoDetail = genre == .auto ? "\(mood.rawValue) · \(move.detail)" : "\(genre.rawValue) · \(mood.rawValue) · \(move.detail)"
        WinUI.setText(detailLabel, manual == nil ? autoDetail : move.detail)

        let selectedIndex = (manual.flatMap { DanceMove.allCases.firstIndex(of: $0) } ?? -1) + 1
        if selectedIndex != lastSelectedComboIndex, let picker {
            lastSelectedComboIndex = selectedIndex
            _ = SendMessageW(picker, UINT(CB_SETCURSEL), WPARAM(selectedIndex), 0)
        }

        meterValues = [
            frame.kick, frame.snare, frame.hiHat, frame.bass,
            frame.vocal, frame.treble, frame.onset, frame.brightness
        ]
        var meterArea = RECT(left: 14, top: 266, right: 396, bottom: 498)
        _ = InvalidateRect(hwnd, &meterArea, false)
    }

    // MARK: - Window Construction

    private static func registerClassIfNeeded() {
        guard !classRegistered else { return }
        let hInstance = GetModuleHandleW(nil)
        WinUI.withWide(className) { clsPtr in
            var wc = WNDCLASSEXW()
            wc.cbSize = UINT(MemoryLayout<WNDCLASSEXW>.size)
            wc.style = UINT(CS_HREDRAW | CS_VREDRAW)
            wc.lpfnWndProc = winStudioWndProc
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
        let w: Int32 = 414
        let h: Int32 = 538
        let x = work.left + (work.right - work.left - w) / 2
        let y = work.top + (work.bottom - work.top - h) / 2

        let style = DWORD(WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU)
        let exStyle = DWORD(WS_EX_TOPMOST | WS_EX_TOOLWINDOW)
        WinUI.withWide(Self.className) { clsPtr in
            WinUI.withWide("Dance Studio") { titlePtr in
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
        titleFont = WinUI.makeFont(height: 21, bold: true)

        func makeControl(
            _ cls: String,
            _ text: String,
            style: DWORD,
            x: Int32, y: Int32, w: Int32, h: Int32,
            id: ControlID? = nil,
            font: HFONT? = nil
        ) -> HWND? {
            let menu = id.flatMap { HMENU(bitPattern: $0.rawValue) }
            let ctrl = WinUI.withWide(cls) { cPtr in
                WinUI.withWide(text) { tPtr in
                    CreateWindowExW(0, cPtr, tPtr, style, x, y, w, h, hwnd, menu, hInstance, nil)
                }
            }
            WinUI.applyFont(ctrl, font ?? uiFont)
            return ctrl
        }

        picker = makeControl(
            "COMBOBOX", "",
            style: DWORD(WS_CHILD | WS_VISIBLE | CBS_DROPDOWNLIST | WS_VSCROLL),
            x: 16, y: 14, w: 248, h: 280,
            id: .picker
        )
        if let picker {
            let items = ["Automatic choreography"] + DanceMove.allCases.map(\.title)
            for item in items {
                WinUI.withWide(item) { ptr in
                    _ = SendMessageW(picker, UINT(CB_ADDSTRING), 0, LPARAM(Int(bitPattern: ptr)))
                }
            }
            _ = SendMessageW(picker, UINT(CB_SETCURSEL), 0, 0)
        }

        _ = makeControl(
            "BUTTON", "Tour all \(DanceMove.allCases.count)",
            style: DWORD(WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON),
            x: 274, y: 12, w: 108, h: 28,
            id: .tourAll
        )

        titleLabel = makeControl(
            "STATIC", "Kick Bounce",
            style: DWORD(WS_CHILD | WS_VISIBLE),
            x: 16, y: 52, w: 366, h: 28,
            font: titleFont
        )
        detailLabel = makeControl(
            "STATIC", "",
            style: DWORD(WS_CHILD | WS_VISIBLE),
            x: 16, y: 84, w: 366, h: 52
        )

        _ = makeControl(
            "BUTTON", "Watch dancer reference",
            style: DWORD(WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON),
            x: 16, y: 142, w: 176, h: 28,
            id: .watchRef
        )
        _ = makeControl(
            "BUTTON", "Tour turns & hips",
            style: DWORD(WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON),
            x: 16, y: 176, w: 140, h: 28,
            id: .tourTurns
        )
        _ = makeControl(
            "BUTTON", "Tour isolations",
            style: DWORD(WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON),
            x: 166, y: 176, w: 128, h: 28,
            id: .tourIsolations
        )
        _ = makeControl(
            "BUTTON", "Tour party & breaking",
            style: DWORD(WS_CHILD | WS_VISIBLE | BS_PUSHBUTTON),
            x: 16, y: 210, w: 176, h: 28,
            id: .tourParty
        )

        sourceLabel = makeControl(
            "STATIC", localSource,
            style: DWORD(WS_CHILD | WS_VISIBLE | SS_ENDELLIPSIS),
            x: 16, y: 244, w: 366, h: 20
        )
    }

    fileprivate func handleCommand(id: Int, notify: Int) {
        switch ControlID(rawValue: id) {
        case .picker where notify == Int(CBN_SELCHANGE):
            guard let picker else { return }
            let sel = Int(SendMessageW(picker, UINT(CB_GETCURSEL), 0, 0))
            lastSelectedComboIndex = sel
            let idx = sel - 1
            selectMove(idx >= 0 && idx < DanceMove.allCases.count ? DanceMove.allCases[idx] : nil)
        case .tourAll where notify == Int(BN_CLICKED):
            tour(DanceMove.allCases)
        case .tourTurns where notify == Int(BN_CLICKED):
            tour([.brightSpin, .twerk, .bodyWave, .houseJack, .runningMan])
        case .tourIsolations where notify == Int(BN_CLICKED):
            tour([.brightSpin, .chestHit, .ribSlide, .fresno, .boogalooRoll, .downLock])
        case .tourParty where notify == Int(BN_CLICKED):
            tour(DanceMove.partyTour)
        case .watchRef where notify == Int(BN_CLICKED):
            if let phrase = MotionLibrary.phrases[currentMove] {
                WinUI.withWide("open") { verb in
                    WinUI.withWide(phrase.sourceURL.absoluteString) { urlPtr in
                        _ = ShellExecuteW(nil, verb, urlPtr, nil, nil, SW_SHOWNORMAL)
                    }
                }
            }
        default:
            break
        }
    }

    fileprivate func handlePaint(hwnd: HWND) {
        var ps = PAINTSTRUCT()
        guard let hdc = BeginPaint(hwnd, &ps) else { return }
        defer { EndPaint(hwnd, &ps) }

        let prevFont = uiFont.flatMap { SelectObject(hdc, UnsafeMutableRawPointer($0)) }
        _ = SetBkMode(hdc, TRANSPARENT)
        _ = SetTextColor(hdc, 0x00222222)

        let bgBrush = CreateSolidBrush(0x00D8D8D8)
        let fillBrush = CreateSolidBrush(0x004CAF2E) // BGR green
        let clearBrush = GetSysColorBrush(COLOR_BTNFACE)
        defer {
            if let prevFont { _ = SelectObject(hdc, prevFont) }
            if let bgBrush { DeleteObject(UnsafeMutableRawPointer(bgBrush)) }
            if let fillBrush { DeleteObject(UnsafeMutableRawPointer(fillBrush)) }
        }

        let startY: Int32 = 270
        let rowHeight: Int32 = 26
        let barLeft: Int32 = 136
        let barWidth: Int32 = 244
        let barHeight: Int32 = 14

        var fullMeters = RECT(left: 14, top: startY - 4, right: 394, bottom: startY + Int32(meterNames.count) * rowHeight + 4)
        _ = FillRect(hdc, &fullMeters, clearBrush)

        for (index, name) in meterNames.enumerated() {
            let y = startY + Int32(index) * rowHeight
            var labelRect = RECT(left: 16, top: y, right: barLeft - 8, bottom: y + 20)
            WinUI.withWide(name) { ptr in
                _ = DrawTextW(hdc, ptr, -1, &labelRect, UINT(DT_LEFT | DT_VCENTER | DT_SINGLELINE))
            }

            var trackRect = RECT(left: barLeft, top: y + 3, right: barLeft + barWidth, bottom: y + 3 + barHeight)
            _ = FillRect(hdc, &trackRect, bgBrush)

            let value = min(1.0, max(0.0, meterValues[index]))
            let filled = Int32((Double(barWidth) * value).rounded())
            if filled > 0 {
                var valueRect = RECT(left: barLeft, top: y + 3, right: barLeft + filled, bottom: y + 3 + barHeight)
                _ = FillRect(hdc, &valueRect, fillBrush)
            }
        }
    }

    fileprivate static func lookup(_ hwnd: HWND?) -> WinDanceStudio? {
        guard let hwnd else { return nil }
        return instances[hwnd]
    }
}

private func winStudioWndProc(hwnd: HWND?, msg: UINT, wParam: WPARAM, lParam: LPARAM) -> LRESULT {
    switch msg {
    case UINT(WM_COMMAND):
        if let studio = WinDanceStudio.lookup(hwnd) {
            let id = Int(wParam & 0xFFFF)
            let notify = Int((wParam >> 16) & 0xFFFF)
            studio.handleCommand(id: id, notify: notify)
        }
        return 0
    case UINT(WM_PAINT):
        if let hwnd, let studio = WinDanceStudio.lookup(hwnd) {
            studio.handlePaint(hwnd: hwnd)
            return 0
        }
        return DefWindowProcW(hwnd, msg, wParam, lParam)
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
