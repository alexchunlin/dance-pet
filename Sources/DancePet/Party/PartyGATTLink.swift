#if os(macOS)
// Nearby parties use AppKit and CoreBluetooth, so they are part of the Mac app only.
import Foundation

/// Runs the same framed protocol over ordered GATT writes and notifications.
/// Core Bluetooth resumes the sender when the controller has space for another chunk.
final class PartyGATTLink: PartyConnection {
    private let chunkSize: Int
    private let write: (Data) -> Bool
    private var pending = Data()
    private var decoder = PartyDecoder()
    private(set) var closed = false
    var received: ((PartyPacket) -> Void)?
    var ended: (() -> Void)?

    init(chunkSize: Int, write: @escaping (Data) -> Bool) {
        self.chunkSize = max(1, chunkSize)
        self.write = write
    }

    func open() {}

    func send(_ packet: PartyPacket) {
        guard !closed else { return }
        guard let bytes = packet.framed(), pending.count + bytes.count < 160000 else { close(); return }
        pending.append(bytes)
        flush()
    }

    func flush() {
        while !closed && !pending.isEmpty {
            let chunk = Data(pending.prefix(chunkSize))
            guard write(chunk) else { return }
            pending.removeFirst(chunk.count)
        }
    }

    func receive(_ bytes: Data) {
        guard !closed else { return }
        do {
            for packet in try decoder.append(bytes) where !closed { received?(packet) }
        } catch { close() }
    }

    func close() {
        guard !closed else { return }
        closed = true
        pending.removeAll()
        ended?()
    }
}
#endif
