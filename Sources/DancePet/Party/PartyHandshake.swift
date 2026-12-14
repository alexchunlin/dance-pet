import Foundation

enum PartyHandshakeError: Error, Equatable {
    case invalidRoomCode
    case invalidState
    case unsupportedVersion(Int)
    case malformedMessage
    case authenticationFailed
    case serverAuthenticationFailed
    case deniedByHost(String)
}

enum PartyHandshakeMessage: Codable, Equatable {
    case clientHello(version: Int, clientPub: Data, clientNonce: Data, guestName: String)
    case serverHello(version: Int, serverPub: Data, serverNonce: Data, salt: Data, hostName: String)
    case clientAuth(mac: Data)
    case serverAuth(mac: Data)
    case reject(reason: String)

    static let maxEncodedSize = 2048

    func encode() throws -> Data {
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.maxEncodedSize else { throw PartyHandshakeError.malformedMessage }
        return data
    }

    static func decode(_ data: Data) throws -> PartyHandshakeMessage {
        guard !data.isEmpty, data.count <= Self.maxEncodedSize else {
            throw PartyHandshakeError.malformedMessage
        }
        return try JSONDecoder().decode(PartyHandshakeMessage.self, from: data)
    }
}

enum PartyHandshakeCore {
    static let protocolVersion = 2
    static let pbkdf2Iterations = 100_000
    static let domainTag = Data("DancePetParty-v2".utf8)

    struct DerivedKeys {
        let transcriptHash: Data
        let clientAuthKey: Data
        let serverAuthKey: Data
        let c2sKey: Data
        let s2cKey: Data

        func expectedClientMAC() -> Data {
            PartyCrypto.hmacSHA256(key: clientAuthKey, message: Data("client-finish".utf8) + transcriptHash)
        }

        func expectedServerMAC() -> Data {
            PartyCrypto.hmacSHA256(key: serverAuthKey, message: Data("server-finish".utf8) + transcriptHash)
        }
    }

    static func sanitizeName(_ raw: String, fallback: String = "Dance Pet") -> String {
        let cleaned = raw.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) && scalar.value != 0x7F
        }
        let trimmed = String(String.UnicodeScalarView(cleaned)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return fallback }
        return String(trimmed.prefix(32))
    }

    static func transcriptHash(version: Int, clientPub: Data, clientNonce: Data,
                               serverPub: Data, serverNonce: Data, salt: Data,
                               guestName: String, hostName: String) -> Data {
        let guestBytes = Data(guestName.utf8)
        let hostBytes = Data(hostName.utf8)
        var buf = Data()
        buf.reserveCapacity(domainTag.count + 1 + 32 + 32 + 32 + 32 + 16 + 4 + guestBytes.count + 4 + hostBytes.count)
        buf.append(domainTag)
        buf.append(UInt8(truncatingIfNeeded: version))
        buf.append(clientPub)
        buf.append(clientNonce)
        buf.append(serverPub)
        buf.append(serverNonce)
        buf.append(salt)
        var guestLenBE = UInt32(guestBytes.count).bigEndian
        withUnsafeBytes(of: &guestLenBE) { buf.append(contentsOf: $0) }
        buf.append(guestBytes)
        var hostLenBE = UInt32(hostBytes.count).bigEndian
        withUnsafeBytes(of: &hostLenBE) { buf.append(contentsOf: $0) }
        buf.append(hostBytes)
        return PartyCrypto.sha256(buf)
    }

    static func deriveKeys(normalizedRoomCode: String,
                           myPrivateKey: Data,
                           peerPublicKey: Data,
                           version: Int,
                           clientPub: Data,
                           clientNonce: Data,
                           serverPub: Data,
                           serverNonce: Data,
                           salt: Data,
                           guestName: String,
                           hostName: String,
                           iterations: Int = pbkdf2Iterations) throws -> DerivedKeys {
        // Ephemeral X25519 ensures forward secrecy AND blocks offline dictionary attacks against the room code.
        let dhSharedSecret = try PartyCrypto.x25519(privateKey: myPrivateKey, publicKey: peerPublicKey)
        let psk = try PartyCrypto.pbkdf2HMACSHA256(
            password: Data(normalizedRoomCode.utf8),
            salt: salt,
            iterations: iterations,
            keyLength: 32
        )
        let hash = transcriptHash(version: version, clientPub: clientPub, clientNonce: clientNonce,
                                  serverPub: serverPub, serverNonce: serverNonce, salt: salt,
                                  guestName: guestName, hostName: hostName)
        var ikm = Data(capacity: dhSharedSecret.count + psk.count)
        ikm.append(dhSharedSecret)
        ikm.append(psk)

        let prk = PartyCrypto.hkdfExtract(salt: hash, ikm: ikm)
        let clientAuthKey = try PartyCrypto.hkdfExpand(prk: prk, info: Data("client-auth".utf8) + hash, outputLength: 32)
        let serverAuthKey = try PartyCrypto.hkdfExpand(prk: prk, info: Data("server-auth".utf8) + hash, outputLength: 32)
        let c2sKey = try PartyCrypto.hkdfExpand(prk: prk, info: Data("c2s-key".utf8) + hash, outputLength: 32)
        let s2cKey = try PartyCrypto.hkdfExpand(prk: prk, info: Data("s2c-key".utf8) + hash, outputLength: 32)

        return DerivedKeys(transcriptHash: hash, clientAuthKey: clientAuthKey,
                           serverAuthKey: serverAuthKey, c2sKey: c2sKey, s2cKey: s2cKey)
    }
}

/// Host-side mutual authentication and explicit host-approval handshake state machine.
final class PartyHostHandshake {
    enum State: Equatable {
        case awaitingClientHello
        case awaitingClientAuth
        case awaitingApproval(guestName: String)
        case established(guestName: String)
        case failed(PartyHandshakeError)
    }

    private let normalizedRoomCode: String
    private let hostName: String
    private let iterations: Int
    private var derived: PartyHandshakeCore.DerivedKeys?
    private var guestName: String = "Dance Pet"
    private(set) var state: State = .awaitingClientHello

    init(roomCode: String, hostName: String, iterations: Int = PartyHandshakeCore.pbkdf2Iterations) throws {
        guard let normalized = PartyRoomCode.normalize(roomCode) else {
            throw PartyHandshakeError.invalidRoomCode
        }
        self.normalizedRoomCode = normalized
        self.hostName = PartyHandshakeCore.sanitizeName(hostName, fallback: "Dance Pet Host")
        self.iterations = iterations
    }

    func handleClientHello(_ message: PartyHandshakeMessage) throws -> PartyHandshakeMessage {
        guard state == .awaitingClientHello else {
            state = .failed(.invalidState)
            throw PartyHandshakeError.invalidState
        }
        guard case .clientHello(let version, let clientPub, let clientNonce, let rawGuestName) = message else {
            state = .failed(.malformedMessage)
            throw PartyHandshakeError.malformedMessage
        }
        guard version == PartyHandshakeCore.protocolVersion else {
            state = .failed(.unsupportedVersion(version))
            throw PartyHandshakeError.unsupportedVersion(version)
        }
        guard clientPub.count == 32, clientNonce.count == 32 else {
            state = .failed(.malformedMessage)
            throw PartyHandshakeError.malformedMessage
        }

        let (serverPriv, serverPub) = try PartyCrypto.generateX25519KeyPair()
        let serverNonce = try PartyCrypto.randomBytes(32)
        let salt = try PartyCrypto.randomBytes(16)
        guestName = PartyHandshakeCore.sanitizeName(rawGuestName, fallback: "Guest Pet")

        do {
            derived = try PartyHandshakeCore.deriveKeys(
                normalizedRoomCode: normalizedRoomCode,
                myPrivateKey: serverPriv,
                peerPublicKey: clientPub,
                version: version,
                clientPub: clientPub,
                clientNonce: clientNonce,
                serverPub: serverPub,
                serverNonce: serverNonce,
                salt: salt,
                guestName: guestName,
                hostName: hostName,
                iterations: iterations
            )
        } catch {
            state = .failed(.authenticationFailed)
            throw PartyHandshakeError.authenticationFailed
        }

        state = .awaitingClientAuth
        return .serverHello(
            version: PartyHandshakeCore.protocolVersion,
            serverPub: serverPub,
            serverNonce: serverNonce,
            salt: salt,
            hostName: hostName
        )
    }

    /// Verifies ClientAuth in constant time. Pauses in `.awaitingApproval` until host explicitly approves or denies.
    func handleClientAuth(_ message: PartyHandshakeMessage) throws -> String {
        guard state == .awaitingClientAuth, let derived else {
            state = .failed(.invalidState)
            throw PartyHandshakeError.invalidState
        }
        guard case .clientAuth(let mac) = message, mac.count == 32 else {
            state = .failed(.malformedMessage)
            throw PartyHandshakeError.malformedMessage
        }
        let expected = derived.expectedClientMAC()
        guard PartyCrypto.constantTimeEqual(mac, expected) else {
            state = .failed(.authenticationFailed)
            throw PartyHandshakeError.authenticationFailed
        }
        state = .awaitingApproval(guestName: guestName)
        return guestName
    }

    /// Host explicitly approves the authenticated guest, emitting ServerAuth and the directional session cipher.
    func approve() throws -> (PartyHandshakeMessage, PartySessionCipher) {
        guard case .awaitingApproval(let name) = state, let derived else {
            state = .failed(.invalidState)
            throw PartyHandshakeError.invalidState
        }
        let serverMAC = derived.expectedServerMAC()
        let cipher = try PartySessionCipher(sendKey: derived.s2cKey, recvKey: derived.c2sKey, isHost: true)
        state = .established(guestName: name)
        return (.serverAuth(mac: serverMAC), cipher)
    }

    /// Host declines the authenticated guest. Ignored if already established.
    func deny(reason: String = "Host declined the join request.") -> PartyHandshakeMessage {
        let sanitized = PartyHandshakeCore.sanitizeName(reason, fallback: "Host declined.")
        if case .established = state {
            return .reject(reason: sanitized)
        }
        state = .failed(.deniedByHost(sanitized))
        return .reject(reason: sanitized)
    }
}

/// Guest-side mutual authentication handshake state machine (verifies ServerAuth to block rogue hosts).
final class PartyGuestHandshake {
    enum State: Equatable {
        case initial
        case awaitingServerHello
        case awaitingServerAuth(hostName: String)
        case established(hostName: String)
        case failed(PartyHandshakeError)
    }

    private let normalizedRoomCode: String
    private let guestName: String
    private let iterations: Int
    private var clientPriv: Data?
    private var clientPub: Data?
    private var clientNonce: Data?
    private var derived: PartyHandshakeCore.DerivedKeys?
    private var hostName: String = "Dance Pet Host"
    private(set) var state: State = .initial

    init(roomCode: String, guestName: String, iterations: Int = PartyHandshakeCore.pbkdf2Iterations) throws {
        guard let normalized = PartyRoomCode.normalize(roomCode) else {
            throw PartyHandshakeError.invalidRoomCode
        }
        self.normalizedRoomCode = normalized
        self.guestName = PartyHandshakeCore.sanitizeName(guestName, fallback: "Guest Pet")
        self.iterations = iterations
    }

    func start() throws -> PartyHandshakeMessage {
        guard state == .initial else {
            state = .failed(.invalidState)
            throw PartyHandshakeError.invalidState
        }
        let (priv, pub) = try PartyCrypto.generateX25519KeyPair()
        let nonce = try PartyCrypto.randomBytes(32)
        clientPriv = priv
        clientPub = pub
        clientNonce = nonce
        state = .awaitingServerHello
        return .clientHello(
            version: PartyHandshakeCore.protocolVersion,
            clientPub: pub,
            clientNonce: nonce,
            guestName: guestName
        )
    }

    func handleServerHello(_ message: PartyHandshakeMessage) throws -> (PartyHandshakeMessage, String) {
        guard state == .awaitingServerHello,
              let clientPriv, let clientPub, let clientNonce else {
            state = .failed(.invalidState)
            throw PartyHandshakeError.invalidState
        }
        if case .reject(let reason) = message {
            let clean = PartyHandshakeCore.sanitizeName(reason, fallback: "Rejected by host.")
            state = .failed(.deniedByHost(clean))
            throw PartyHandshakeError.deniedByHost(clean)
        }
        guard case .serverHello(let version, let serverPub, let serverNonce, let salt, let rawHostName) = message else {
            state = .failed(.malformedMessage)
            throw PartyHandshakeError.malformedMessage
        }
        guard version == PartyHandshakeCore.protocolVersion else {
            state = .failed(.unsupportedVersion(version))
            throw PartyHandshakeError.unsupportedVersion(version)
        }
        guard serverPub.count == 32, serverNonce.count == 32, salt.count == 16 else {
            state = .failed(.malformedMessage)
            throw PartyHandshakeError.malformedMessage
        }

        hostName = PartyHandshakeCore.sanitizeName(rawHostName, fallback: "Dance Pet Host")
        do {
            derived = try PartyHandshakeCore.deriveKeys(
                normalizedRoomCode: normalizedRoomCode,
                myPrivateKey: clientPriv,
                peerPublicKey: serverPub,
                version: version,
                clientPub: clientPub,
                clientNonce: clientNonce,
                serverPub: serverPub,
                serverNonce: serverNonce,
                salt: salt,
                guestName: guestName,
                hostName: hostName,
                iterations: iterations
            )
        } catch {
            state = .failed(.authenticationFailed)
            throw PartyHandshakeError.authenticationFailed
        }

        guard let derived else {
            state = .failed(.authenticationFailed)
            throw PartyHandshakeError.authenticationFailed
        }
        let clientMAC = derived.expectedClientMAC()
        state = .awaitingServerAuth(hostName: hostName)
        return (.clientAuth(mac: clientMAC), hostName)
    }

    func handleServerAuth(_ message: PartyHandshakeMessage) throws -> PartySessionCipher {
        guard case .awaitingServerAuth(let name) = state, let derived else {
            state = .failed(.invalidState)
            throw PartyHandshakeError.invalidState
        }
        if case .reject(let reason) = message {
            let clean = PartyHandshakeCore.sanitizeName(reason, fallback: "Rejected by host.")
            state = .failed(.deniedByHost(clean))
            throw PartyHandshakeError.deniedByHost(clean)
        }
        guard case .serverAuth(let mac) = message, mac.count == 32 else {
            state = .failed(.malformedMessage)
            throw PartyHandshakeError.malformedMessage
        }
        let expected = derived.expectedServerMAC()
        guard PartyCrypto.constantTimeEqual(mac, expected) else {
            state = .failed(.serverAuthenticationFailed)
            throw PartyHandshakeError.serverAuthenticationFailed
        }
        let cipher = try PartySessionCipher(sendKey: derived.c2sKey, recvKey: derived.s2cKey, isHost: false)
        state = .established(hostName: name)
        return cipher
    }
}

/// Rate limiter for failed authentication attempts per peer IP and globally per party.
final class PartyRateLimiter {
    static let rotationThreshold = 5
    private static let cooldownSchedule: [Double] = [0, 1, 3, 10, 60]
    private static let preAuthCooldownSchedule: [Double] = [1, 3, 10, 60]
    private static let maxTrackedIPs = 256

    private struct PeerRecord {
        var failures: Int = 0
        var preAuthFailures: Int = 0
        var blockedUntil: Double = 0
        var lastFailure: Double = 0
    }

    private let lock = NSLock()
    private var records = [String: PeerRecord]()
    private var _globalFailures: Int = 0

    var globalFailures: Int {
        lock.lock(); defer { lock.unlock() }
        return _globalFailures
    }

    /// Signals that the host should rotate the room code after 5 failed attempts.
    var shouldRotateRoomCode: Bool {
        lock.lock(); defer { lock.unlock() }
        return _globalFailures >= Self.rotationThreshold
    }

    func canAttempt(from ip: String, now: Double) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let record = records[ip] else { return true }
        return now >= record.blockedUntil
    }

    /// Records a pre-auth timeout or malformed hello and applies per-IP backoff WITHOUT
    /// incrementing global auth failures or triggering room-code auto-rotation.
    func recordPreAuthFailure(from ip: String, now: Double) {
        lock.lock(); defer { lock.unlock() }
        evictIfNeededLocked(for: ip)
        var record = records[ip] ?? PeerRecord()
        record.preAuthFailures += 1
        record.lastFailure = now
        let scheduleIndex = min(record.preAuthFailures - 1, Self.preAuthCooldownSchedule.count - 1)
        let cooldown = Self.preAuthCooldownSchedule[scheduleIndex]
        record.blockedUntil = max(record.blockedUntil, now + cooldown)
        records[ip] = record
    }

    /// Records a failed ClientAuth attempt and returns `true` when global failures reach the room-code rotation threshold.
    @discardableResult
    func recordFailure(from ip: String, now: Double) -> Bool {
        lock.lock(); defer { lock.unlock() }
        evictIfNeededLocked(for: ip)
        var record = records[ip] ?? PeerRecord()
        record.failures += 1
        record.lastFailure = now
        let scheduleIndex = min(record.failures - 1, Self.cooldownSchedule.count - 1)
        let cooldown = Self.cooldownSchedule[scheduleIndex]
        record.blockedUntil = max(record.blockedUntil, now + cooldown)
        records[ip] = record
        _globalFailures += 1
        return _globalFailures >= Self.rotationThreshold
    }

    private func evictIfNeededLocked(for ip: String) {
        if records.count >= Self.maxTrackedIPs && records[ip] == nil {
            // Evict the oldest unblocked or least-recent entry to bound memory.
            if let oldest = records.min(by: { $0.value.lastFailure < $1.value.lastFailure })?.key {
                records.removeValue(forKey: oldest)
            }
        }
    }

    func recordSuccess(from ip: String) {
        lock.lock(); defer { lock.unlock() }
        records.removeValue(forKey: ip)
    }

    /// Resets the global failure counter after a room code rotation (preserves active per-IP cooldowns).
    func resetForNewRoomCode() {
        lock.lock(); defer { lock.unlock() }
        _globalFailures = 0
    }
}
