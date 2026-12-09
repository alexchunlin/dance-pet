#if os(macOS)
// Nearby parties use AppKit and CoreBluetooth, so they are part of the Mac app only.
import Cocoa

/// Both ends use their own monotonic clock. A round trip estimates guest time minus host time.
/// Only one sprite request can be outstanding, so a slow radio skips frames instead of queuing old poses.
final class PartyVisit {
    enum Phase { case preparing, visiting, returning, finished }
    let hosting: Bool
    private(set) var phase = Phase.preparing
    private(set) var audio: AudioState.Snapshot?
    private(set) var presence: BeamPresence
    private let send: (PartyPacket) -> Void
    private var probeAt: Double?
    private var clockOffset: Double?
    private var lead = 0.4
    private var nextProbe: Double
    private var lastReceived: Double
    private var lease: Double?
    private var finishAt = Double.infinity
    private var nextFrame = 0.0
    private var awaitingFrame = false
    private var wantsFrame = false
    private var leaveDeadline: Double?
    var display: ((CGImage) -> Void)?

    init(hosting: Bool, now: Double, send: @escaping (PartyPacket) -> Void) {
        self.hosting = hosting
        self.send = send
        presence = BeamPresence(visible: !hosting)
        nextProbe = now
        lastReceived = now
    }

    func receive(_ packet: PartyPacket, now: Double) {
        guard phase == .preparing || phase == .visiting else { return }
        switch (hosting, packet) {
        case (false, .control(.probe)):
            send(.control(.clock(now)))
        case (true, .control(.clock(let guestTime))):
            guard let probeAt, guestTime.isFinite else { return }
            let rtt = max(0, now - probeAt)
            clockOffset = guestTime - (probeAt + rtt / 2)
            lead = min(3, max(0.4, rtt * 1.5))
            self.probeAt = nil
            nextProbe = now + 20
        case (false, .control(.music(let beat, let deadline))):
            guard let snapshot = beat.snapshot, (now - 1...now + 10).contains(deadline) else { return }
            audio = snapshot
            lease = deadline
            wantsFrame = true
        case (true, .sprite(let data)):
            guard awaitingFrame, let image = PartySprite.decode(data), clockOffset != nil else { return }
            awaitingFrame = false
            display?(image)
            if phase == .preparing { schedule(visiting: true, now: now) }
        case (false, .control(.travel(let visiting, let start))):
            guard (now - 3...now + 5).contains(start),
                  visiting ? phase == .preparing : phase == .visiting else { return }
            travel(visiting: visiting, start: start)
        case (true, .control(.leave)):
            leave(now: now)
        default: return
        }
        lastReceived = now
    }

    func tick(now: Double, local: AudioState.Snapshot, render: () -> Data?) {
        if phase == .returning {
            if now >= finishAt { phase = .finished }
            return
        }
        guard phase != .finished else { return }
        if let leaveDeadline, now >= leaveDeadline {
            travel(visiting: false, start: now)
            return
        }
        if let lease, now >= lease {
            lost(now: now)
            return
        }
        if now - lastReceived > 10 { lost(now: now); return }
        if hosting {
            if (probeAt == nil || clockOffset == nil) && now >= nextProbe {
                probeAt = now
                nextProbe = now + 2
                send(.control(.probe))
            }
            if let clockOffset, !awaitingFrame, now >= nextFrame {
                awaitingFrame = true
                nextFrame = now + 1.0 / 18
                lease = now + 4
                send(.control(.music(PartyBeat(local), lease: now + 4 + clockOffset)))
            }
        } else if wantsFrame {
            wantsFrame = false
            if let data = render() { send(.sprite(data)) }
        }
    }

    func leave(now: Double) {
        guard phase == .preparing || phase == .visiting else { return }
        if phase == .preparing {
            phase = .finished
        } else if hosting {
            schedule(visiting: false, now: now)
        } else if leaveDeadline == nil {
            leaveDeadline = now + 4
            send(.control(.leave))
        }
    }

    func lost(now: Double) {
        if phase == .visiting {
            // After an unannounced drop, both endpoints already know when the last lease expires.
            travel(visiting: false, start: lease ?? now)
        } else if phase == .preparing {
            phase = .finished
        }
    }

    private func schedule(visiting: Bool, now: Double) {
        guard let clockOffset else { return }
        let start = now + lead
        travel(visiting: visiting, start: start)
        send(.control(.travel(visiting: visiting, start: start + clockOffset)))
    }

    private func travel(visiting: Bool, start: Double) {
        let arriving = hosting == visiting
        presence.beam(visible: arriving, at: start + (arriving ? BeamPresence.duration : 0))
        phase = visiting ? .visiting : .returning
        if !visiting { finishAt = start + BeamPresence.duration * 2 }
    }
}
#endif
