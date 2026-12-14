import Dispatch
#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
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

    func testEncryptedDuplexTCPStreamsUnderLoad() throws {
        let (listener, port) = try PartyTCPSocket.listen(bindAddress: "127.0.0.1", port: 0)
        defer { listener.close() }

        let clientSock = try PartyTCPSocket.connect(host: "127.0.0.1", port: port, timeoutSeconds: 3)
        let accepted = try XCTUnwrap(listener.acceptConnection(timeoutMs: 2000))
        let serverSock = accepted.socket

        let k1 = try PartyCrypto.randomBytes(32)
        let k2 = try PartyCrypto.randomBytes(32)
        let hostCipher = try PartySessionCipher(sendKey: k1, recvKey: k2, isHost: true)
        let guestCipher = try PartySessionCipher(sendKey: k2, recvKey: k1, isHost: false)

        let callbackQueue = DispatchQueue(label: "test.party.duplex")
        let hostStream = PartyStream(socket: serverSock, cipher: hostCipher, callbackQueue: callbackQueue)
        let guestStream = PartyStream(socket: clientSock, cipher: guestCipher, callbackQueue: callbackQueue)

        let payload = Data((0..<24567).map { UInt8(truncatingIfNeeded: $0) })
        let returned = expectation(description: "Encrypted duplex reply after large sprite frame")

        hostStream.received = { packet in
            guard case .sprite(let bytes) = packet else { return XCTFail("Expected a sprite") }
            XCTAssertEqual(bytes, payload)
            hostStream.send(.control(.leave))
        }
        guestStream.received = { packet in
            guard case .control(.leave) = packet else { return XCTFail("Expected a reply") }
            returned.fulfill()
        }

        hostStream.open()
        guestStream.open()
        defer { hostStream.close(); guestStream.close() }

        guestStream.send(.sprite(payload))
        wait(for: [returned], timeout: 5)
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
            // Verify RLE achieves meaningful compression over raw 72,000-byte RGBA8 frame.
            XCTAssertLessThan(bytes.count, PartySprite.byteCount / 2, type.id)
            let image = try XCTUnwrap(PartySprite.decode(bytes))
            #if canImport(Cocoa)
            let data = try XCTUnwrap(image.dataProvider?.data) as Data
            #elseif os(Windows) || os(Linux)
            let data = try XCTUnwrap(image.copyRGBA())
            #endif
            let alpha = stride(from: 3, to: data.count, by: 4).map { data[$0] }
            XCTAssertTrue(alpha.contains(0), type.id)
            XCTAssertTrue(alpha.contains(255), type.id)
        }
    }
}
