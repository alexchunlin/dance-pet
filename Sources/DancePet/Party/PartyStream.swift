import Dispatch
import Foundation

protocol PartyConnection: AnyObject {
    var received: ((PartyPacket) -> Void)? { get set }
    var ended: (() -> Void)? { get set }
    func open()
    func send(_ packet: PartyPacket)
    func close()
}

/// Authenticated, encrypted, cross-platform TCP stream for Dance Party packets.
/// Every frame is ChaCha20-Poly1305 AEAD encrypted with monotonic sequence numbers and bounded buffers.
final class PartyStream: PartyConnection {
    static let maxEncryptedFrameSize = 80_000
    static let maxOutboundBufferSize = 160_000
    static let maxReadsPerIteration = 16
    static let maxReadBytesPerIteration = 64 * 1024

    private let socket: PartyTCPSocket
    private let callbackQueue: DispatchQueue
    private let ioQueue: DispatchQueue
    private let lock = NSLock()
    private var cipher: PartySessionCipher
    private var outbound = Data()
    private var inbound = Data()
    private var opened = false
    private var closed = false
    private var onInternalClose: (() -> Void)?

    var received: ((PartyPacket) -> Void)?
    var ended: (() -> Void)?

    init(socket: PartyTCPSocket,
         cipher: PartySessionCipher,
         callbackQueue: DispatchQueue = .main,
         onInternalClose: (() -> Void)? = nil) {
        self.socket = socket
        self.cipher = cipher
        self.callbackQueue = callbackQueue
        self.ioQueue = DispatchQueue(label: "dancepet.party.stream.\(UUID().uuidString)", qos: .userInitiated)
        self.onInternalClose = onInternalClose
    }

    func open() {
        lock.lock()
        guard !opened && !closed else { lock.unlock(); return }
        opened = true
        lock.unlock()

        socket.setNonBlocking(true)
        socket.setNoDelay(true)

        ioQueue.async { [weak self] in
            self?.runIOLoop()
        }
    }

    func send(_ packet: PartyPacket) {
        var shouldClose = false
        lock.lock()
        if closed {
            lock.unlock()
            return
        }
        guard let body = packet.encodedBody() else {
            lock.unlock()
            close()
            return
        }
        do {
            let sealed = try cipher.encrypt(body)
            guard sealed.count <= Self.maxEncryptedFrameSize else {
                shouldClose = true
                lock.unlock()
                if shouldClose { close() }
                return
            }
            var lenBE = UInt32(sealed.count).bigEndian
            let frameSize = 4 + sealed.count
            guard outbound.count + frameSize <= Self.maxOutboundBufferSize else {
                shouldClose = true
                lock.unlock()
                if shouldClose { close() }
                return
            }
            withUnsafeBytes(of: &lenBE) { outbound.append(contentsOf: $0) }
            outbound.append(sealed)
            // Attempt an immediate non-blocking flush for low latency.
            if !flushLocked() {
                shouldClose = true
            }
        } catch {
            shouldClose = true
        }
        lock.unlock()
        if shouldClose { close() }
    }

    func close() {
        lock.lock()
        guard !closed else { lock.unlock(); return }
        closed = true
        outbound.removeAll()
        inbound.removeAll()
        let internalClose = onInternalClose
        onInternalClose = nil
        lock.unlock()

        socket.close()
        internalClose?()

        callbackQueue.async { [weak self] in
            self?.ended?()
        }
    }

    private func isClosed() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return closed
    }

    private func hasOutboundData() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return !outbound.isEmpty
    }

    /// Must be called while holding `lock`. Returns false on fatal write error.
    private func flushLocked() -> Bool {
        while !closed && !outbound.isEmpty {
            let result = socket.tryWrite(outbound)
            switch result {
            case .wrote(let n):
                if n <= 0 { return false }
                outbound.removeFirst(n)
            case .wouldBlock:
                return true
            case .closed, .error:
                return false
            }
        }
        return true
    }

    private func runIOLoop() {
        var readBuf = [UInt8](repeating: 0, count: 16384)
        while !isClosed() {
            let wantWrite = hasOutboundData()
            let ready = socket.pollEvents(wantRead: true, wantWrite: wantWrite, timeoutMs: 20)
            if ready.error {
                close()
                return
            }
            if ready.writable {
                lock.lock()
                let ok = flushLocked()
                lock.unlock()
                if !ok {
                    close()
                    return
                }
            }
            if ready.readable {
                var readFailed = false
                var decodedPackets = [PartyPacket]()
                var readsThisTurn = 0
                var bytesReadThisTurn = 0
                while !isClosed()
                    && readsThisTurn < Self.maxReadsPerIteration
                    && bytesReadThisTurn < Self.maxReadBytesPerIteration {
                    let result = socket.tryRead(into: &readBuf)
                    switch result {
                    case .read(let n):
                        readsThisTurn += 1
                        bytesReadThisTurn += n
                        lock.lock()
                        if closed {
                            lock.unlock()
                            return
                        }
                        inbound.append(contentsOf: readBuf.prefix(n))
                        do {
                            while inbound.count >= 4 {
                                let length = inbound.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
                                guard (16...Self.maxEncryptedFrameSize).contains(length) else {
                                    throw PartyCryptoError.invalidCiphertext
                                }
                                guard inbound.count >= 4 + length else { break }
                                let sealed = Data(inbound.dropFirst(4).prefix(length))
                                let plaintext = try cipher.decrypt(sealed)
                                let packet = try PartyPacket.decodeBody(plaintext)
                                inbound.removeFirst(4 + length)
                                decodedPackets.append(packet)
                            }
                        } catch {
                            readFailed = true
                        }
                        lock.unlock()
                        if readFailed {
                            close()
                            return
                        }
                    case .wouldBlock:
                        break
                    case .closed, .error:
                        readFailed = true
                    }
                    if readFailed {
                        close()
                        return
                    }
                    if case .wouldBlock = result { break }
                }

                if !decodedPackets.isEmpty {
                    let batch = decodedPackets
                    callbackQueue.async { [weak self] in
                        guard let self, !self.isClosed() else { return }
                        for packet in batch {
                            if self.isClosed() { break }
                            self.received?(packet)
                        }
                    }
                }
            }
        }
    }
}
