#if os(macOS)
// Nearby parties use AppKit and CoreBluetooth, so they are part of the Mac app only.
import Cocoa
import XCTest
@testable import DancePet

final class NearbyPartyTests: XCTestCase {
    // Two independent uptimes and real wire encoding in both directions, with 30 ms one-way latency.
    private final class Pair {
        var time = 420.0
        let offset = 16370.0
        var online = true
        private var messages = [(due: Double, toHost: Bool, bytes: Data)]()
        var frames = 0
        lazy var host = PartyVisit(hosting: true, now: time) { [unowned self] in enqueue($0, toHost: false) }
        lazy var guest = PartyVisit(hosting: false, now: time + offset) { [unowned self] in enqueue($0, toHost: true) }
        let local = AudioState.Snapshot(level: 0.7, beats: 73, strength: 0.8,
                                       lastAudio: CACurrentMediaTime(), features: .init(bass: 0.91))
        // This "skin" is unique to the guest; the host has no registry entry for it.
        let sprite = PartySprite.encode { g in
            g.setFillColor(NSColor.systemPink.cgColor)
            g.fill(CGRect(x: 30, y: 40, width: 50, height: 60))
        }!

        init() { host.display = { [unowned self] _ in frames += 1 } }

        private func enqueue(_ packet: PartyPacket, toHost: Bool) {
            if online { messages.append((time + 0.03, toHost, packet.framed()!)) }
        }

        func advance(_ seconds: Double) throws {
            for _ in 0..<Int((seconds * 100).rounded()) {
                time += 0.01
                while let message = messages.first, message.due <= time {
                    messages.removeFirst()
                    var decoder = PartyDecoder()
                    let packet = try XCTUnwrap(try decoder.append(message.bytes).first)
                    if message.toHost { host.receive(packet, now: time) }
                    else { guest.receive(packet, now: time + offset) }
                }
                host.tick(now: time, local: local) { XCTFail("Host must never send its own sprite"); return nil }
                guest.tick(now: time + offset, local: AudioState().snapshot()) { self.sprite }
            }
        }

        var hostVisibility: Double { host.presence.value(at: time) }
        var homeVisibility: Double { guest.presence.value(at: time + offset) }
    }

    func testVisitAndReturnAcrossDifferentClocks() throws {
        let pair = Pair()
        XCTAssertEqual(pair.homeVisibility, 1)
        try pair.advance(0.9)
        XCTAssertEqual(pair.hostVisibility, 0)
        XCTAssertTrue((0.01...0.99).contains(pair.homeVisibility))
        try pair.advance(0.8)
        XCTAssertEqual(pair.homeVisibility, 0)
        XCTAssertTrue((0.01...0.99).contains(pair.hostVisibility))
        try pair.advance(0.5)
        XCTAssertEqual(pair.hostVisibility, 1)
        XCTAssertGreaterThan(pair.frames, 5)
        XCTAssertEqual(pair.guest.audio?.beats, 73)
        XCTAssertEqual(pair.guest.audio?.bass, 0.91)
        pair.guest.leave(now: pair.time + pair.offset)
        try pair.advance(0.8)
        XCTAssertEqual(pair.homeVisibility, 0)
        XCTAssertTrue((0.01...0.99).contains(pair.hostVisibility))
        try pair.advance(1.5)
        XCTAssertEqual(pair.guest.phase, .finished)
        XCTAssertEqual(pair.homeVisibility, 1)
        XCTAssertEqual(pair.hostVisibility, 0)
    }

    func testAbruptLossReturnsBothEndsOnLeaseEvenWithoutDisconnectCallback() throws {
        let pair = Pair()
        try pair.advance(3)
        pair.online = false
        pair.guest.lost(now: pair.time + pair.offset)
        try pair.advance(2)
        XCTAssertEqual(pair.hostVisibility, 1)
        XCTAssertEqual(pair.homeVisibility, 0)
        try pair.advance(4)
        XCTAssertEqual(pair.guest.phase, .finished)
        XCTAssertEqual(pair.host.phase, .finished)
        XCTAssertEqual(pair.hostVisibility, 0)
        XCTAssertEqual(pair.homeVisibility, 1)
    }

    func testEarlyHostClosureDoesNotSkipPendingDeparture() throws {
        let pair = Pair()
        try pair.advance(0.35)
        XCTAssertEqual(pair.host.phase, .visiting)
        pair.host.leave(now: pair.time)
        try pair.advance(0.1)
        XCTAssertEqual(pair.homeVisibility, 1)
        XCTAssertEqual(pair.hostVisibility, 0)
        try pair.advance(2.5)
        XCTAssertEqual(pair.homeVisibility, 1)
        XCTAssertEqual(pair.hostVisibility, 0)
    }

    func testFragmentedAndCombinedPacketsAndInvalidSize() throws {
        var decoder = PartyDecoder()
        let one = try XCTUnwrap(PartyPacket.control(.leave).framed())
        let two = try XCTUnwrap(PartyPacket.sprite(Data([12, 13])).framed())
        for byte in one.dropLast() {
            XCTAssertTrue(try decoder.append(Data([byte])).isEmpty)
        }
        let packets = try decoder.append(Data(one.suffix(1)) + two)
        XCTAssertEqual(packets.count, 2)
        guard case .control(.leave) = packets[0], case .sprite(let bytes) = packets[1] else {
            return XCTFail("Wire order changed")
        }
        XCTAssertEqual(bytes, Data([12, 13]))
        XCTAssertThrowsError(try decoder.append(Data([255, 255, 255, 255])))
        XCTAssertNil(PartySprite.decode(Data([0])))
    }

    func testBackupChannelResumesAtChunkBoundary() {
        let payload = Data((0..<2345).map { UInt8(truncatingIfNeeded: $0) })
        let receiver = PartyGATTLink(chunkSize: 20) { _ in false }
        var capacity = 1
        var delivered = [Data]()
        receiver.received = {
            guard case .sprite(let bytes) = $0 else { return XCTFail("Expected sprite") }
            delivered.append(bytes)
        }
        let sender = PartyGATTLink(chunkSize: 20) { bytes in
            guard capacity > 0 else { return false }
            XCTAssertLessThanOrEqual(bytes.count, 20)
            capacity -= 1
            receiver.receive(bytes)
            return true
        }
        sender.send(.sprite(payload))
        sender.send(.sprite(Data([7])))
        XCTAssertTrue(delivered.isEmpty)
        for _ in 0..<125 { capacity = 1; sender.flush() }
        XCTAssertEqual(delivered, [payload, Data([7])])
        receiver.receive(Data([255, 255, 255, 255]))
        XCTAssertTrue(receiver.closed)
    }

    func testDuplexStreamsUnderBackpressure() {
        func pipe() -> (InputStream, OutputStream) {
            var input: Unmanaged<CFReadStream>?
            var output: Unmanaged<CFWriteStream>?
            CFStreamCreateBoundPair(nil, &input, &output, 256)
            return (input!.takeRetainedValue() as InputStream, output!.takeRetainedValue() as OutputStream)
        }
        let (incomingA, outgoingB) = pipe()
        let (incomingB, outgoingA) = pipe()
        let a = PartyStream(input: incomingA, output: outgoingA)
        let b = PartyStream(input: incomingB, output: outgoingB)
        let payload = Data((0..<12345).map { UInt8(truncatingIfNeeded: $0) })
        let returned = expectation(description: "Control reply after fragmented frame")
        b.received = { packet in
            guard case .sprite(let bytes) = packet else { return XCTFail("Expected a sprite") }
            XCTAssertEqual(bytes, payload)
            b.send(.control(.leave))
        }
        a.received = { packet in
            guard case .control(.leave) = packet else { return XCTFail("Expected a reply") }
            returned.fulfill()
        }
        a.open()
        b.open()
        defer { a.close(); b.close() }
        a.send(.sprite(payload))
        wait(for: [returned], timeout: 3)
    }

    func testBundledPetsTransmitTransparentArtwork() throws {
        let state = Snapshots.poses[1].dance
        for type in PetRegistry.all {
            let pet = type.init()
            let bytes = try XCTUnwrap(PartySprite.encode { g in
                state.drawChoreography(in: g, articulated: pet.animatesBody(for: state.move)) {
                    pet.draw(in: g, dance: $0)
                }
            })
            let image = try XCTUnwrap(PartySprite.decode(bytes))
            let data = try XCTUnwrap(image.dataProvider?.data) as Data
            let alpha = stride(from: 3, to: data.count, by: 4).map { data[$0] }
            XCTAssertTrue(alpha.contains(0), type.id)
            XCTAssertTrue(alpha.contains(255), type.id)
        }
    }
}
#endif
