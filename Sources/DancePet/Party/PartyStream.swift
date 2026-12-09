#if os(macOS)
// Nearby parties use AppKit and CoreBluetooth, so they are part of the Mac app only.
import CoreBluetooth
import Foundation

protocol PartyConnection: AnyObject {
    var received: ((PartyPacket) -> Void)? { get set }
    var ended: (() -> Void)? { get set }
    func open()
    func send(_ packet: PartyPacket)
    func close()
}

/// Stream callbacks run on the app's main run loop alongside the party state machine.
final class PartyStream: NSObject, StreamDelegate, PartyConnection {
    private let channel: CBL2CAPChannel?
    private let input: InputStream
    private let output: OutputStream
    private var decoder = PartyDecoder()
    private var pending = Data()
    private var closed = false
    var received: ((PartyPacket) -> Void)?
    var ended: (() -> Void)?

    convenience init(_ channel: CBL2CAPChannel) {
        self.init(input: channel.inputStream, output: channel.outputStream, channel: channel)
    }

    init(input: InputStream, output: OutputStream, channel: CBL2CAPChannel? = nil) {
        self.input = input
        self.output = output
        self.channel = channel
    }

    func open() {
        for stream: Stream in [input, output] {
            stream.delegate = self
            stream.schedule(in: .main, forMode: .common)
            stream.open()
        }
    }

    func send(_ packet: PartyPacket) {
        guard !closed else { return }
        guard let bytes = packet.framed(), pending.count + bytes.count < 160000 else { close(); return }
        pending.append(bytes)
        flush()
    }

    private func flush() {
        while !closed && !pending.isEmpty && output.hasSpaceAvailable {
            let count = pending.withUnsafeBytes {
                output.write($0.bindMemory(to: UInt8.self).baseAddress!, maxLength: $0.count)
            }
            if count < 0 { close(); return }
            if count == 0 { return }
            pending.removeFirst(count)
        }
    }

    func stream(_ aStream: Stream, handle eventCode: Stream.Event) {
        guard !closed else { return }
        switch eventCode {
        case .hasBytesAvailable:
            var bytes = [UInt8](repeating: 0, count: 8192)
            let count = input.read(&bytes, maxLength: bytes.count)
            guard count > 0 else { close(); return }
            do {
                for packet in try decoder.append(Data(bytes.prefix(count))) where !closed { received?(packet) }
            } catch { close() }
        case .hasSpaceAvailable: flush()
        case .endEncountered, .errorOccurred: close()
        default: break
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        for stream: Stream in [input, output] {
            stream.delegate = nil
            stream.remove(from: .main, forMode: .common)
            stream.close()
        }
        ended?()
    }
}
#endif
