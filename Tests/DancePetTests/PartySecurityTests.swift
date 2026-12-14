import Dispatch
import Foundation
import XCTest
#if canImport(CryptoKit)
import CryptoKit
#endif
@testable import DancePet

final class PartySecurityTests: XCTestCase {
    // MARK: - Hex Helpers

    private func hex(_ string: String) -> Data {
        let clean = string.filter { !$0.isWhitespace }
        var data = Data(capacity: clean.count / 2)
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            let byte = UInt8(clean[idx..<next], radix: 16)!
            data.append(byte)
            idx = next
        }
        return data
    }

    private func toHex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Room Code & CSPRNG & Constant-Time Compare

    func testRoomCodeAlphabetGenerationAndValidation() throws {
        XCTAssertEqual(PartyRoomCode.alphabet.count, 32)
        XCTAssertEqual(Set(PartyRoomCode.alphabet).count, 32)
        var generated = Set<String>()
        for _ in 0..<25 {
            let code = try PartyRoomCode.generate()
            XCTAssertEqual(code.count, 9)
            XCTAssertEqual(code[code.index(code.startIndex, offsetBy: 4)], "-")
            XCTAssertTrue(PartyRoomCode.isValid(code))
            XCTAssertEqual(PartyRoomCode.normalize(code.lowercased())?.count, 8)
            XCTAssertEqual(PartyRoomCode.format(code.replacingOccurrences(of: "-", with: " ")), code)
            generated.insert(code)
        }
        XCTAssertGreaterThan(generated.count, 20)

        // Reject ambiguous characters (0, 1, I, O) and wrong lengths.
        XCTAssertNil(PartyRoomCode.normalize("0000-2345"))
        XCTAssertNil(PartyRoomCode.normalize("1111-2345"))
        XCTAssertNil(PartyRoomCode.normalize("IIII-2345"))
        XCTAssertNil(PartyRoomCode.normalize("OOOO-2345"))
        XCTAssertNil(PartyRoomCode.normalize("ABCD-234"))
        XCTAssertNil(PartyRoomCode.normalize("ABCD-23456"))
    }

    func testConstantTimeEqualAndRandomBytes() throws {
        let a = try PartyCrypto.randomBytes(32)
        let b = try PartyCrypto.randomBytes(32)
        XCTAssertEqual(a.count, 32)
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(PartyCrypto.constantTimeEqual(a, a))
        XCTAssertFalse(PartyCrypto.constantTimeEqual(a, b))
        var flipped = a
        flipped[31] ^= 0x01
        XCTAssertFalse(PartyCrypto.constantTimeEqual(a, flipped))
        XCTAssertFalse(PartyCrypto.constantTimeEqual(a, Data(a.prefix(31))))
    }

    // MARK: - Official RFC Test Vectors

    func testSHA256RFCVectors() {
        XCTAssertEqual(
            toHex(PartyCrypto.sha256(Data())),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        XCTAssertEqual(
            toHex(PartyCrypto.sha256(Data("abc".utf8))),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        XCTAssertEqual(
            toHex(PartyCrypto.sha256(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8))),
            "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"
        )
    }

    func testHMACSHA256RFC4231Vectors() {
        // Test Case 1
        XCTAssertEqual(
            toHex(PartyCrypto.hmacSHA256(
                key: Data(repeating: 0x0b, count: 20),
                message: Data("Hi There".utf8)
            )),
            "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"
        )
        // Test Case 2
        XCTAssertEqual(
            toHex(PartyCrypto.hmacSHA256(
                key: Data("Jefe".utf8),
                message: Data("what do ya want for nothing?".utf8)
            )),
            "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843"
        )
        // Test Case 6 (key > 64 bytes)
        XCTAssertEqual(
            toHex(PartyCrypto.hmacSHA256(
                key: Data(repeating: 0xaa, count: 131),
                message: Data("Test Using Larger Than Block-Size Key - Hash Key First".utf8)
            )),
            "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54"
        )
    }

    func testPBKDF2HMACSHA256Vectors() throws {
        // RFC 7914 / standard PBKDF2-HMAC-SHA256 vectors
        XCTAssertEqual(
            toHex(try PartyCrypto.pbkdf2HMACSHA256(
                password: Data("password".utf8),
                salt: Data("salt".utf8),
                iterations: 1,
                keyLength: 32
            )),
            "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b"
        )
        XCTAssertEqual(
            toHex(try PartyCrypto.pbkdf2HMACSHA256(
                password: Data("password".utf8),
                salt: Data("salt".utf8),
                iterations: 2,
                keyLength: 32
            )),
            "ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43"
        )
        XCTAssertEqual(
            toHex(try PartyCrypto.pbkdf2HMACSHA256(
                password: Data("password".utf8),
                salt: Data("salt".utf8),
                iterations: 4096,
                keyLength: 32
            )),
            "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a"
        )
        XCTAssertEqual(
            toHex(try PartyCrypto.pbkdf2HMACSHA256(
                password: Data("passwordPASSWORDpassword".utf8),
                salt: Data("saltSALTsaltSALTsaltSALTsaltSALTsalt".utf8),
                iterations: 4096,
                keyLength: 40
            )),
            "348c89dbcbd32b2f32d814b8116e84cf2b17347ebc1800181c4e2a1fb8dd53e1c635518c7dac47e9"
        )
    }

    func testHKDFSHA256RFC5869Vectors() throws {
        // Test Case 1
        let okm1 = try PartyCrypto.hkdfSHA256(
            ikm: hex("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b"),
            salt: hex("000102030405060708090a0b0c"),
            info: hex("f0f1f2f3f4f5f6f7f8f9"),
            outputLength: 42
        )
        XCTAssertEqual(
            toHex(okm1),
            "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865"
        )
        // Test Case 3 (empty salt & empty info)
        let okm3 = try PartyCrypto.hkdfSHA256(
            ikm: hex("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b"),
            salt: Data(),
            info: Data(),
            outputLength: 42
        )
        XCTAssertEqual(
            toHex(okm3),
            "8da4e775a563c18f715f802a063c5a31b8a11f5c5ee1879ec3454e5f3c738d2d9d201395faa4b61a96c8"
        )
    }

    func testX25519RFC7748VectorsAndLowOrderRejection() throws {
        // RFC 7748 Section 5.2 vector 1
        let scalar1 = hex("a546e36bf0527c9d3b16154b82465edd62144c0ac1fc5a18506a2244ba449ac4")
        let uCoord1 = hex("e6db6867583030db3594c1a424b15f7c726624ec26b3353b10a903a6d0ab1c4c")
        XCTAssertEqual(
            toHex(try PartyCrypto.x25519(privateKey: scalar1, publicKey: uCoord1)),
            "c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552"
        )

        // RFC 7748 Section 6.1 Diffie-Hellman vector
        let alicePriv = hex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
        let alicePubExpected = "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"
        let bobPriv = hex("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb")
        let bobPubExpected = "de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f"
        let sharedExpected = "4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742"

        let alicePub = try PartyCrypto.x25519PublicKey(privateKey: alicePriv)
        let bobPub = try PartyCrypto.x25519PublicKey(privateKey: bobPriv)
        XCTAssertEqual(toHex(alicePub), alicePubExpected)
        XCTAssertEqual(toHex(bobPub), bobPubExpected)
        XCTAssertEqual(toHex(try PartyCrypto.x25519(privateKey: alicePriv, publicKey: bobPub)), sharedExpected)
        XCTAssertEqual(toHex(try PartyCrypto.x25519(privateKey: bobPriv, publicKey: alicePub)), sharedExpected)

        // Reject all-zero / low-order points (RFC 7748 Section 6.1)
        let lowOrderZero = Data(repeating: 0, count: 32)
        XCTAssertThrowsError(try PartyCrypto.x25519(privateKey: alicePriv, publicKey: lowOrderZero)) { err in
            XCTAssertEqual(err as? PartyCryptoError, .lowOrderPoint)
        }
        let lowOrderOne = Data([1] + [UInt8](repeating: 0, count: 31))
        XCTAssertThrowsError(try PartyCrypto.x25519(privateKey: alicePriv, publicKey: lowOrderOne)) { err in
            XCTAssertEqual(err as? PartyCryptoError, .lowOrderPoint)
        }
    }

    func testChaCha20Poly1305RFC8439Vectors() throws {
        // RFC 8439 Section 2.5.2 Poly1305 vector
        let polyKey = hex("85d6be7857556d337f4452fe42d506a80103808afb0db2fd4abff6af4149f51b")
        let polyMsg = Data("Cryptographic Forum Research Group".utf8)
        XCTAssertEqual(
            toHex(try PartyCrypto.poly1305(key: polyKey, message: polyMsg)),
            "a8061dc1305136c6c22b8baf0c0127a9"
        )

        // RFC 8439 Section 2.8.2 AEAD vector
        let key = hex("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f")
        let nonce = hex("070000004041424344454647")
        let aad = hex("50515253c0c1c2c3c4c5c6c7")
        let plaintext = Data("Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.".utf8)
        let expectedCT = hex("""
            d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6
            3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36
            92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc
            3ff4def08e4b7a9de576d26586cec64b6116
        """)
        let expectedTag = hex("1ae10b594f09e26a7e902ecbd0600691")

        let sealed = try PartyCrypto.chacha20Poly1305Seal(key: key, nonce: nonce, plaintext: plaintext, aad: aad)
        XCTAssertEqual(sealed, expectedCT + expectedTag)

        let opened = try PartyCrypto.chacha20Poly1305Open(key: key, nonce: nonce, ciphertextAndTag: sealed, aad: aad)
        XCTAssertEqual(opened, plaintext)
    }

    // MARK: - Cross-Check Against Apple CryptoKit

    #if canImport(CryptoKit)
    func testPortableCryptoMatchesAppleCryptoKit() throws {
        let msg = try PartyCrypto.randomBytes(333)
        let key = try PartyCrypto.randomBytes(32)
        let salt = try PartyCrypto.randomBytes(16)
        let info = Data("cross-check-info".utf8)
        let nonce = try PartyCrypto.randomBytes(12)
        let aad = Data("cross-check-aad".utf8)

        // SHA-256
        XCTAssertEqual(PartyCrypto.sha256(msg), Data(SHA256.hash(data: msg)))

        // HMAC-SHA256
        let ckMAC = Data(HMAC<SHA256>.authenticationCode(for: msg, using: SymmetricKey(data: key)))
        XCTAssertEqual(PartyCrypto.hmacSHA256(key: key, message: msg), ckMAC)

        // HKDF-SHA256
        let ckHKDF = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: key),
            salt: salt,
            info: info,
            outputByteCount: 48
        )
        let ckHKDFData = ckHKDF.withUnsafeBytes { Data($0) }
        XCTAssertEqual(try PartyCrypto.hkdfSHA256(ikm: key, salt: salt, info: info, outputLength: 48), ckHKDFData)

        // X25519
        let privA = Curve25519.KeyAgreement.PrivateKey()
        let privB = Curve25519.KeyAgreement.PrivateKey()
        XCTAssertEqual(
            try PartyCrypto.x25519PublicKey(privateKey: privA.rawRepresentation),
            privA.publicKey.rawRepresentation
        )
        let ckShared = try privA.sharedSecretFromKeyAgreement(with: privB.publicKey)
        let ckSharedData = ckShared.withUnsafeBytes { Data($0) }
        XCTAssertEqual(
            try PartyCrypto.x25519(privateKey: privA.rawRepresentation, publicKey: privB.publicKey.rawRepresentation),
            ckSharedData
        )

        // ChaCha20-Poly1305
        let ckBox = try ChaChaPoly.seal(msg, using: SymmetricKey(data: key),
                                        nonce: ChaChaPoly.Nonce(data: nonce), authenticating: aad)
        let portableSealed = try PartyCrypto.chacha20Poly1305Seal(key: key, nonce: nonce, plaintext: msg, aad: aad)
        XCTAssertEqual(portableSealed, ckBox.ciphertext + ckBox.tag)
        XCTAssertEqual(
            try PartyCrypto.chacha20Poly1305Open(key: key, nonce: nonce, ciphertextAndTag: portableSealed, aad: aad),
            msg
        )
    }
    #endif

    // MARK: - Handshake & Session Cipher Security

    func testFullMutualAuthHandshakeWithProductionIterations() throws {
        let roomCode = try PartyRoomCode.generate()
        let host = try PartyHostHandshake(roomCode: roomCode, hostName: "Host Mac")
        let guest = try PartyGuestHandshake(roomCode: roomCode.lowercased().replacingOccurrences(of: "-", with: ""), guestName: "Guest PC")

        let clientHello = try guest.start()
        let serverHello = try host.handleClientHello(clientHello)
        let (clientAuth, discoveredHostName) = try guest.handleServerHello(serverHello)
        XCTAssertEqual(discoveredHostName, "Host Mac")

        let guestName = try host.handleClientAuth(clientAuth)
        XCTAssertEqual(guestName, "Guest PC")
        XCTAssertEqual(host.state, .awaitingApproval(guestName: "Guest PC"))

        let (serverAuth, hostCipherInitial) = try host.approve()
        var hostCipher = hostCipherInitial
        var guestCipher = try guest.handleServerAuth(serverAuth)

        let msg1 = Data("hello from guest".utf8)
        let sealed1 = try guestCipher.encrypt(msg1)
        XCTAssertEqual(try hostCipher.decrypt(sealed1), msg1)

        let msg2 = Data("hello from host".utf8)
        let sealed2 = try hostCipher.encrypt(msg2)
        XCTAssertEqual(try guestCipher.decrypt(sealed2), msg2)
    }

    func testHandshakeRejectsWrongRoomCode() throws {
        let host = try PartyHostHandshake(roomCode: "ABCD-2345", hostName: "Host", iterations: 1000)
        let guest = try PartyGuestHandshake(roomCode: "WXYZ-6789", guestName: "Guest", iterations: 1000)

        let serverHello = try host.handleClientHello(try guest.start())
        let (clientAuth, _) = try guest.handleServerHello(serverHello)

        XCTAssertThrowsError(try host.handleClientAuth(clientAuth)) { err in
            XCTAssertEqual(err as? PartyHandshakeError, .authenticationFailed)
        }
        XCTAssertEqual(host.state, .failed(.authenticationFailed))
    }

    func testHandshakeRejectsTamperedTranscript() throws {
        let host = try PartyHostHandshake(roomCode: "ABCD-2345", hostName: "Host", iterations: 1000)
        let guest = try PartyGuestHandshake(roomCode: "ABCD-2345", guestName: "Guest", iterations: 1000)

        let clientHello = try guest.start()
        let serverHello = try host.handleClientHello(clientHello)

        // MITM flips one bit in serverNonce before forwarding ServerHello to guest.
        guard case .serverHello(let v, let pub, var nonce, let salt, let name) = serverHello else {
            return XCTFail("Expected serverHello")
        }
        nonce[0] ^= 0x80
        let tampered = PartyHandshakeMessage.serverHello(version: v, serverPub: pub, serverNonce: nonce, salt: salt, hostName: name)
        let (clientAuth, _) = try guest.handleServerHello(tampered)

        XCTAssertThrowsError(try host.handleClientAuth(clientAuth)) { err in
            XCTAssertEqual(err as? PartyHandshakeError, .authenticationFailed)
        }
    }

    func testGuestRejectsRogueHostTamperedServerAuth() throws {
        let host = try PartyHostHandshake(roomCode: "ABCD-2345", hostName: "Host", iterations: 1000)
        let guest = try PartyGuestHandshake(roomCode: "ABCD-2345", guestName: "Guest", iterations: 1000)

        let serverHello = try host.handleClientHello(try guest.start())
        let (clientAuth, _) = try guest.handleServerHello(serverHello)
        _ = try host.handleClientAuth(clientAuth)
        let (serverAuth, _) = try host.approve()

        guard case .serverAuth(var mac) = serverAuth else { return XCTFail("Expected serverAuth") }
        mac[5] ^= 0x01
        XCTAssertThrowsError(try guest.handleServerAuth(.serverAuth(mac: mac))) { err in
            XCTAssertEqual(err as? PartyHandshakeError, .serverAuthenticationFailed)
        }
    }

    func testHostDenyRejectsGuest() throws {
        let host = try PartyHostHandshake(roomCode: "ABCD-2345", hostName: "Host", iterations: 1000)
        let guest = try PartyGuestHandshake(roomCode: "ABCD-2345", guestName: "Guest", iterations: 1000)

        let serverHello = try host.handleClientHello(try guest.start())
        let (clientAuth, _) = try guest.handleServerHello(serverHello)
        _ = try host.handleClientAuth(clientAuth)
        let rejectMsg = host.deny(reason: "Not right now")

        XCTAssertThrowsError(try guest.handleServerAuth(rejectMsg)) { err in
            XCTAssertEqual(err as? PartyHandshakeError, .deniedByHost("Not right now"))
        }
    }

    func testSessionCipherRejectsReplayOutOfOrderTamperingAndReflection() throws {
        let k1 = try PartyCrypto.randomBytes(32)
        let k2 = try PartyCrypto.randomBytes(32)
        var host = try PartySessionCipher(sendKey: k1, recvKey: k2, isHost: true)
        var guest = try PartySessionCipher(sendKey: k2, recvKey: k1, isHost: false)

        let frame0 = try guest.encrypt(Data("frame0".utf8))
        let frame1 = try guest.encrypt(Data("frame1".utf8))

        // Out-of-order frame1 before frame0 must fail and NOT advance recvSeq!
        XCTAssertThrowsError(try host.decrypt(frame1))
        XCTAssertEqual(host.recvSeq, 0)

        // Tampered ciphertext must fail and NOT advance recvSeq!
        var tamperedCT = frame0
        tamperedCT[0] ^= 0x01
        XCTAssertThrowsError(try host.decrypt(tamperedCT))
        XCTAssertEqual(host.recvSeq, 0)

        // Tampered tag must fail and NOT advance recvSeq!
        var tamperedTag = frame0
        tamperedTag[tamperedTag.count - 1] ^= 0x80
        XCTAssertThrowsError(try host.decrypt(tamperedTag))
        XCTAssertEqual(host.recvSeq, 0)

        // Valid decrypt succeeds and advances recvSeq to 1.
        XCTAssertEqual(try host.decrypt(frame0), Data("frame0".utf8))
        XCTAssertEqual(host.recvSeq, 1)

        // Replay of frame0 must fail!
        XCTAssertThrowsError(try host.decrypt(frame0))
        XCTAssertEqual(host.recvSeq, 1)

        // Valid frame1 succeeds.
        XCTAssertEqual(try host.decrypt(frame1), Data("frame1".utf8))
        XCTAssertEqual(host.recvSeq, 2)

        // Reflection attack (feeding host's own encrypted packet back to host, even with same keys).
        var sameKeyHost = try PartySessionCipher(sendKey: k1, recvKey: k1, isHost: true)
        let hostOut = try sameKeyHost.encrypt(Data("reflected".utf8))
        XCTAssertThrowsError(try sameKeyHost.decrypt(hostOut))
    }

    // MARK: - Rate Limiter & Auto-Rotation

    func testRateLimiterThrottlesAndTriggersRotationAfterFiveFailures() {
        let limiter = PartyRateLimiter()
        let ip = "192.168.1.99"

        XCTAssertTrue(limiter.canAttempt(from: ip, now: 100))
        XCTAssertFalse(limiter.recordFailure(from: ip, now: 100)) // 1st failure (0s cooldown)
        XCTAssertTrue(limiter.canAttempt(from: ip, now: 100))

        XCTAssertFalse(limiter.recordFailure(from: ip, now: 101)) // 2nd failure (1s cooldown)
        XCTAssertFalse(limiter.canAttempt(from: ip, now: 101.5))
        XCTAssertTrue(limiter.canAttempt(from: ip, now: 102.1))

        XCTAssertFalse(limiter.recordFailure(from: ip, now: 103)) // 3rd failure (3s cooldown)
        XCTAssertFalse(limiter.canAttempt(from: ip, now: 105))

        XCTAssertFalse(limiter.recordFailure(from: "192.168.1.100", now: 106)) // 4th global
        XCTAssertFalse(limiter.shouldRotateRoomCode)

        // 5th global failure triggers rotation!
        XCTAssertTrue(limiter.recordFailure(from: "192.168.1.101", now: 107))
        XCTAssertTrue(limiter.shouldRotateRoomCode)

        limiter.resetForNewRoomCode()
        XCTAssertFalse(limiter.shouldRotateRoomCode)
        XCTAssertEqual(limiter.globalFailures, 0)
        // Existing IP cooldown still enforced after rotation.
        XCTAssertFalse(limiter.canAttempt(from: ip, now: 105.5))
    }

    // MARK: - Local-IP-Only Enforcement

    func testLocalIPOnlyEnforcement() {
        // Allowed private/link-local/loopback IPv4
        for ip in ["10.0.0.1", "10.255.255.254", "172.16.0.1", "172.31.255.254",
                   "192.168.0.1", "192.168.1.42", "169.254.1.2", "127.0.0.1", "127.1.2.3"] {
            XCTAssertTrue(PartyAddress.isAllowedLocalIP(ip), "Should allow \(ip)")
        }

        // Allowed IPv6 loopback, ULA, link-local, IPv4-mapped private
        for ip in ["::1", "fc00::1", "fd12:3456:789a::1", "fe80::1", "fe80::1%en0", "::ffff:192.168.1.5"] {
            XCTAssertTrue(PartyAddress.isAllowedLocalIP(ip), "Should allow \(ip)")
        }

        // Rejected public/invalid IPv4 & IPv6
        for ip in ["8.8.8.8", "1.1.1.1", "172.15.255.255", "172.32.0.1", "192.167.1.1",
                   "100.64.0.1", "0.0.0.0", "224.0.0.1", "255.255.255.255", "010.0.0.1",
                   "2001:4860:4860::8888", "2606:4700:4700::1111", "::", "ff02::1",
                   "fec0::1", "fbff::1", "::ffff:8.8.8.8", "example.com", ""] {
            XCTAssertFalse(PartyAddress.isAllowedLocalIP(ip), "Must reject \(ip)")
        }

        // Host:port parsing
        let parsed4 = PartyAddress.parseHostPort("192.168.1.42:54321")
        XCTAssertEqual(parsed4?.host, "192.168.1.42")
        XCTAssertEqual(parsed4?.port, 54321)

        let parsed6 = PartyAddress.parseHostPort("[fe80::1]:41234")
        XCTAssertEqual(parsed6?.host, "fe80::1")
        XCTAssertEqual(parsed6?.port, 41234)

        XCTAssertNil(PartyAddress.parseHostPort("8.8.8.8:443"))
        XCTAssertNil(PartyAddress.parseHostPort("192.168.1.42:0"))
        XCTAssertNil(PartyAddress.parseHostPort("192.168.1.42"))

        // Socket connect must refuse public IP immediately without dialing!
        XCTAssertThrowsError(try PartyTCPSocket.connect(host: "8.8.8.8", port: 443, timeoutSeconds: 1)) { err in
            XCTAssertEqual(err as? PartyNetworkError, .nonLocalAddressRejected)
        }
    }

    // MARK: - Bounded RLE Sprite Codec & PartyBeat Validation

    func testBoundedRLESpriteCodecRoundTripAndSecurityBounds() throws {
        // 1. All transparent
        let blank = Data(repeating: 0, count: PartySprite.byteCount)
        let encBlank = try XCTUnwrap(PartySprite.encodePixels(blank))
        XCTAssertLessThan(encBlank.count, 800) // ~141 runs * 5 bytes = 706 bytes
        XCTAssertEqual(PartySprite.decodePixels(encBlank), blank)

        // 2. Worst-case incompressible random pixels (0 runs)
        let noisy = try PartyCrypto.randomBytes(PartySprite.byteCount)
        let encNoisy = try XCTUnwrap(PartySprite.encodePixels(noisy))
        XCTAssertLessThanOrEqual(encNoisy.count, PartySprite.maxEncodedBytes)
        XCTAssertEqual(PartySprite.decodePixels(encNoisy), noisy)

        // 3. Mixed pattern (runs + literals)
        var mixed = [UInt8](repeating: 0, count: PartySprite.byteCount)
        for p in 0..<PartySprite.pixelCount {
            if p % 7 == 0 {
                mixed[p * 4] = UInt8(p & 0xff)
                mixed[p * 4 + 1] = 0x55
                mixed[p * 4 + 2] = 0xaa
                mixed[p * 4 + 3] = 0xff
            }
        }
        let mixedData = Data(mixed)
        let encMixed = try XCTUnwrap(PartySprite.encodePixels(mixedData))
        XCTAssertEqual(PartySprite.decodePixels(encMixed), mixedData)

        // 4. Reject invalid inputs & decompression bombs
        XCTAssertNil(PartySprite.encodePixels(Data(repeating: 0, count: PartySprite.byteCount - 4)))
        XCTAssertNil(PartySprite.decodePixels(Data()))
        XCTAssertNil(PartySprite.decodePixels(Data([0x00, 0x80, 1, 2, 3, 4]))) // wrong magic
        XCTAssertNil(PartySprite.decodePixels(Data(encBlank.dropLast(1)))) // truncated
        XCTAssertNil(PartySprite.decodePixels(encBlank + Data([0x80, 0, 0, 0, 0]))) // trailing / overflow bomb
        XCTAssertNil(PartySprite.decodePixels(Data(repeating: 0xFF, count: PartySprite.maxEncodedBytes + 1))) // oversized

        // Explicit decompression bomb: 200 runs of 128 pixels = 25,600 pixels > 18,000!
        var bomb = Data([0x50])
        for _ in 0..<200 { bomb.append(contentsOf: [0xFF, 1, 2, 3, 4]) }
        XCTAssertNil(PartySprite.decodePixels(bomb))
    }

    func testPartyBeatRejectsNonFiniteAndOutOfRangeValues() {
        let valid = PartyBeat(level: 0.5, beats: 10, strength: 0.7, audible: true, features: .init(bass: 0.8))
        XCTAssertNotNil(valid.snapshot)

        let nanLevel = PartyBeat(level: .nan, beats: 10, strength: 0.5, audible: true, features: .init())
        XCTAssertNil(nanLevel.snapshot)

        let infFeature = PartyBeat(level: 0.5, beats: 10, strength: 0.5, audible: true, features: .init(kick: .infinity))
        XCTAssertNil(infFeature.snapshot)

        let outOfRange = PartyBeat(level: 0.5, beats: 10, strength: 1.2, audible: true, features: .init())
        XCTAssertNil(outOfRange.snapshot)

        let negativeBeats = PartyBeat(level: 0.5, beats: -1, strength: 0.5, audible: true, features: .init())
        XCTAssertNil(negativeBeats.snapshot)
    }

    // MARK: - Real Loopback TCP End-to-End Encrypted Party Tests

    func testLoopbackTCPEndToEndAuthenticatedAndApprovedParty() throws {
        let queue = DispatchQueue(label: "test.party.e2e")
        let server = try PartyHostServer(
            hostName: "Test Host",
            bindAddress: "127.0.0.1",
            enableDiscovery: false,
            pbkdf2Iterations: 2000,
            callbackQueue: queue
        )
        let client = PartyGuestClient(pbkdf2Iterations: 2000, callbackQueue: queue)

        let started = expectation(description: "Host started")
        let approvalRequested = expectation(description: "Host asked to approve authenticated guest")
        let hostReceivedSprite = expectation(description: "Host decrypted guest sprite over TCP")
        let guestReceivedLeave = expectation(description: "Guest decrypted host control message over TCP")

        var hostPort: UInt16 = 0
        var roomCode = ""
        var hostConn: PartyConnection?
        var guestConn: PartyConnection?

        let testSprite = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0) })

        server.onStarted = { port, code in
            hostPort = port
            roomCode = code
            started.fulfill()
        }
        server.onApprovalRequested = { request in
            XCTAssertEqual(request.guestName, "Test Guest")
            XCTAssertEqual(request.peerIP, "127.0.0.1")
            approvalRequested.fulfill()
            request.approve()
        }
        server.onGuestConnected = { _, guestName, conn in
            XCTAssertEqual(guestName, "Test Guest")
            hostConn = conn
            conn.received = { packet in
                if case .sprite(let data) = packet {
                    XCTAssertEqual(data, testSprite)
                    hostReceivedSprite.fulfill()
                    conn.send(.control(.leave))
                }
            }
            conn.open()
        }

        client.onConnected = { _, hostName, conn in
            XCTAssertEqual(hostName, "Test Host")
            guestConn = conn
            conn.received = { packet in
                if case .control(.leave) = packet {
                    guestReceivedLeave.fulfill()
                }
            }
            conn.open()
            conn.send(.sprite(testSprite))
        }
        client.onFailed = { reason in
            XCTFail("Unexpected guest failure: \(reason)")
        }

        try server.start()
        defer {
            guestConn?.close()
            hostConn?.close()
            client.stop()
            server.stop()
        }

        wait(for: [started], timeout: 3)
        client.connect(host: "127.0.0.1", port: hostPort, roomCode: roomCode, guestName: "Test Guest")
        wait(for: [approvalRequested, hostReceivedSprite, guestReceivedLeave], timeout: 5)
    }

    func testLoopbackTCPWrongRoomCodeFailsAndNeverRequestsApproval() throws {
        let queue = DispatchQueue(label: "test.party.wrongcode")
        let server = try PartyHostServer(
            hostName: "Host",
            roomCode: "ABCD-2345",
            bindAddress: "127.0.0.1",
            enableDiscovery: false,
            pbkdf2Iterations: 2000,
            callbackQueue: queue
        )
        let client = PartyGuestClient(pbkdf2Iterations: 2000, callbackQueue: queue)

        let started = expectation(description: "Host started")
        let authFailedOnHost = expectation(description: "Host recorded failed auth")
        let guestFailed = expectation(description: "Guest rejected on wrong room code")

        var hostPort: UInt16 = 0
        server.onStarted = { port, _ in hostPort = port; started.fulfill() }
        server.onApprovalRequested = { _ in
            XCTFail("Unauthenticated guest must NEVER reach host approval!")
        }
        server.onAuthFailed = { ip, _ in
            XCTAssertEqual(ip, "127.0.0.1")
            authFailedOnHost.fulfill()
        }
        client.onConnected = { _, _, _ in
            XCTFail("Wrong room code must never connect!")
        }
        client.onFailed = { _ in
            guestFailed.fulfill()
        }

        try server.start()
        defer { client.stop(); server.stop() }

        wait(for: [started], timeout: 3)
        client.connect(host: "127.0.0.1", port: hostPort, roomCode: "WXYZ-6789", guestName: "Intruder")
        wait(for: [authFailedOnHost, guestFailed], timeout: 5)
    }

    func testLoopbackTCPHostDenyRejectsGuest() throws {
        let queue = DispatchQueue(label: "test.party.deny")
        let server = try PartyHostServer(
            hostName: "Host",
            roomCode: "ABCD-2345",
            bindAddress: "127.0.0.1",
            enableDiscovery: false,
            pbkdf2Iterations: 2000,
            callbackQueue: queue
        )
        let client = PartyGuestClient(pbkdf2Iterations: 2000, callbackQueue: queue)

        let started = expectation(description: "Host started")
        let denied = expectation(description: "Guest notified of host denial")

        var hostPort: UInt16 = 0
        server.onStarted = { port, _ in hostPort = port; started.fulfill() }
        server.onApprovalRequested = { req in
            req.deny()
        }
        server.onGuestConnected = { _, _, _ in
            XCTFail("Denied guest must never connect!")
        }
        client.onConnected = { _, _, _ in
            XCTFail("Denied guest must never connect!")
        }
        client.onFailed = { _ in
            denied.fulfill()
        }

        try server.start()
        defer { client.stop(); server.stop() }

        wait(for: [started], timeout: 3)
        client.connect(host: "127.0.0.1", port: hostPort, roomCode: "ABCD-2345", guestName: "Uninvited")
        wait(for: [denied], timeout: 5)
    }

    func testEncryptedStreamClosesImmediatelyOnTamperedTCPFrame() throws {
        let (listener, port) = try PartyTCPSocket.listen(bindAddress: "127.0.0.1", port: 0)
        defer { listener.close() }

        let attackerSock = try PartyTCPSocket.connect(host: "127.0.0.1", port: port, timeoutSeconds: 3)
        let accepted = try XCTUnwrap(listener.acceptConnection(timeoutMs: 2000))
        let victimSock = accepted.socket

        let k1 = try PartyCrypto.randomBytes(32)
        let k2 = try PartyCrypto.randomBytes(32)
        let victimCipher = try PartySessionCipher(sendKey: k1, recvKey: k2, isHost: true)
        var senderCipher = try PartySessionCipher(sendKey: k2, recvKey: k1, isHost: false)

        let closedExp = expectation(description: "Victim stream closed on tampered AEAD frame")
        let callbackQueue = DispatchQueue(label: "test.party.tampered")
        let victimStream = PartyStream(socket: victimSock, cipher: victimCipher, callbackQueue: callbackQueue)
        victimStream.received = { _ in
            XCTFail("Tampered AEAD frame must never be delivered!")
        }
        victimStream.ended = {
            closedExp.fulfill()
        }
        victimStream.open()
        defer { victimStream.close(); attackerSock.close() }

        // Encrypt a legitimate packet, then flip 1 bit in the ciphertext before sending over TCP.
        let body = try XCTUnwrap(PartyPacket.control(.leave).encodedBody())
        var sealed = try senderCipher.encrypt(body)
        sealed[0] ^= 0x01
        try attackerSock.writeFramedMessage(sealed, deadline: ProcessInfo.processInfo.systemUptime + 3)

        wait(for: [closedExp], timeout: 3)
    }

    // MARK: - Hardening Regression Tests (H1, H3, H4, M1, LOW)

    func testHandshakeRejectsMITMRewritingGuestOrHostDisplayName() throws {
        // 1. Active MITM rewrites guestName in ClientHello -> host verification must fail.
        do {
            let host = try PartyHostHandshake(roomCode: "ABCD-2345", hostName: "Real Host", iterations: 1000)
            let guest = try PartyGuestHandshake(roomCode: "ABCD-2345", guestName: "Real Guest", iterations: 1000)

            let clientHello = try guest.start()
            guard case .clientHello(let v, let pub, let nonce, _) = clientHello else {
                return XCTFail("Expected clientHello")
            }
            let spoofedHello = PartyHandshakeMessage.clientHello(
                version: v,
                clientPub: pub,
                clientNonce: nonce,
                guestName: "Trusted Friend"
            )
            let serverHello = try host.handleClientHello(spoofedHello)
            let (clientAuth, _) = try guest.handleServerHello(serverHello)

            XCTAssertThrowsError(try host.handleClientAuth(clientAuth)) { err in
                XCTAssertEqual(err as? PartyHandshakeError, .authenticationFailed)
            }
            XCTAssertEqual(host.state, .failed(.authenticationFailed))
        }

        // 2. Active MITM rewrites hostName in ServerHello -> handshake verification must fail.
        do {
            let host = try PartyHostHandshake(roomCode: "ABCD-2345", hostName: "Real Host", iterations: 1000)
            let guest = try PartyGuestHandshake(roomCode: "ABCD-2345", guestName: "Real Guest", iterations: 1000)

            let serverHello = try host.handleClientHello(try guest.start())
            guard case .serverHello(let v, let pub, let nonce, let salt, _) = serverHello else {
                return XCTFail("Expected serverHello")
            }
            let spoofedServerHello = PartyHandshakeMessage.serverHello(
                version: v,
                serverPub: pub,
                serverNonce: nonce,
                salt: salt,
                hostName: "Evil Impersonator"
            )
            let (clientAuth, _) = try guest.handleServerHello(spoofedServerHello)

            XCTAssertThrowsError(try host.handleClientAuth(clientAuth)) { err in
                XCTAssertEqual(err as? PartyHandshakeError, .authenticationFailed)
            }
            XCTAssertEqual(host.state, .failed(.authenticationFailed))
        }
    }

    func testPreAuthCooldownDoesNotRotateRoomCodeAndPerIPPendingCapEnforced() throws {
        // 1. Unit check: pre-auth failures throttle per-IP without rotating the room code,
        //    while 5 failed ClientAuth attempts still trigger rotation.
        let limiter = PartyRateLimiter()
        let attackerIP = "192.168.1.200"
        for i in 0..<10 {
            limiter.recordPreAuthFailure(from: attackerIP, now: Double(100 + i * 100))
        }
        XCTAssertFalse(limiter.canAttempt(from: attackerIP, now: 1010))
        XCTAssertEqual(limiter.globalFailures, 0)
        XCTAssertFalse(limiter.shouldRotateRoomCode)

        // 5 failed ClientAuth attempts still rotate.
        for i in 0..<4 {
            XCTAssertFalse(limiter.recordFailure(from: "192.168.1.\(10 + i)", now: 2000))
        }
        XCTAssertTrue(limiter.recordFailure(from: "192.168.1.14", now: 2000))
        XCTAssertTrue(limiter.shouldRotateRoomCode)

        // 2. Integration check on loopback PartyHostServer:
        //    Max 2 concurrent pending handshakes per IP (3rd silent socket is rejected immediately),
        //    and pre-auth timeouts apply per-IP cooldown WITHOUT rotating the room code.
        let queue = DispatchQueue(label: "test.party.perip.cap")
        let initialCode = "ABCD-2345"
        let server = try PartyHostServer(
            hostName: "Host",
            roomCode: initialCode,
            bindAddress: "127.0.0.1",
            enableDiscovery: false,
            clientHelloTimeout: 0.4,
            handshakeTimeout: 2.0,
            pbkdf2Iterations: 1000,
            callbackQueue: queue
        )

        let started = expectation(description: "Host started")
        var hostPort: UInt16 = 0
        server.onStarted = { port, _ in hostPort = port; started.fulfill() }
        server.onRoomCodeRotated = { _, _ in
            XCTFail("Pre-auth timeouts / malformed hellos must never rotate the room code!")
        }

        try server.start()
        defer { server.stop() }
        wait(for: [started], timeout: 3)

        // Open 2 silent sockets from 127.0.0.1 (fills maxPendingPerIP = 2).
        let s1 = try PartyTCPSocket.connect(host: "127.0.0.1", port: hostPort, timeoutSeconds: 2)
        let s2 = try PartyTCPSocket.connect(host: "127.0.0.1", port: hostPort, timeoutSeconds: 2)
        defer { s1.close(); s2.close() }

        // Give acceptLoop a moment to accept both s1 and s2 into pendingPerIP.
        Thread.sleep(forTimeInterval: 0.15)

        // 3rd concurrent socket from same IP should be closed immediately by per-IP cap.
        let s3 = try PartyTCPSocket.connect(host: "127.0.0.1", port: hostPort, timeoutSeconds: 2)
        defer { s3.close() }
        var probeBuf = [UInt8](repeating: 0, count: 16)
        let s3Deadline = ProcessInfo.processInfo.systemUptime + 1.5
        var s3Closed = false
        while ProcessInfo.processInfo.systemUptime < s3Deadline {
            let p = s3.pollEvents(wantRead: true, wantWrite: false, timeoutMs: 25)
            if p.error { s3Closed = true; break }
            if p.readable {
                switch s3.tryRead(into: &probeBuf) {
                case .closed, .error:
                    s3Closed = true
                default:
                    break
                }
                if s3Closed { break }
            }
        }
        XCTAssertTrue(s3Closed, "3rd concurrent pending connection from same IP must be closed immediately")

        // Wait for s1 and s2 to hit clientHelloTimeout (0.4s) -> pre-auth cooldown applies, room code unchanged!
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(server.roomCode, initialCode)
        XCTAssertEqual(server.rateLimiter.globalFailures, 0)
        XCTAssertFalse(server.rateLimiter.canAttempt(from: "127.0.0.1", now: ProcessInfo.processInfo.systemUptime))
    }

    func testRoomCodeRotationInvalidatesPendingApprovalAndInFlightHandshake() throws {
        // 1. Rotating room code invalidates a guest awaiting host approval.
        do {
            let queue = DispatchQueue(label: "test.party.rotate.pending")
            let initialCode = "ABCD-2345"
            let server = try PartyHostServer(
                hostName: "Host",
                roomCode: initialCode,
                bindAddress: "127.0.0.1",
                enableDiscovery: false,
                pbkdf2Iterations: 1000,
                callbackQueue: queue
            )
            let client = PartyGuestClient(pbkdf2Iterations: 1000, callbackQueue: queue)

            let started = expectation(description: "Host started")
            let approvalRequested = expectation(description: "Approval requested")
            let approvalExpired = expectation(description: "Pending approval expired on rotation")
            let guestRejected = expectation(description: "Guest rejected after room code rotation")

            var hostPort: UInt16 = 0
            server.onStarted = { port, _ in hostPort = port; started.fulfill() }
            server.onApprovalRequested = { request in
                approvalRequested.fulfill()
                let rotated = server.rotateRoomCode(automatic: false)
                XCTAssertNotNil(rotated)
                XCTAssertNotEqual(rotated, initialCode)
                // Even if UI races and calls approve() right after rotation, it must NOT establish!
                request.approve()
            }
            server.onApprovalExpired = { _ in
                approvalExpired.fulfill()
            }
            server.onGuestConnected = { _, _, conn in
                conn.close()
                XCTFail("Pending guest from old room code must NEVER connect after rotation!")
            }
            client.onConnected = { _, _, conn in
                conn.close()
                XCTFail("Guest from old room code must NEVER connect after rotation!")
            }
            client.onFailed = { _ in
                guestRejected.fulfill()
            }

            try server.start()
            defer { client.stop(); server.stop() }

            wait(for: [started], timeout: 3)
            client.connect(host: "127.0.0.1", port: hostPort, roomCode: initialCode, guestName: "Stale Guest")
            wait(for: [approvalRequested, approvalExpired, guestRejected], timeout: 5)
        }

        // 2. Rotating room code mid-handshake (between ServerHello and ClientAuth) rejects the handshake.
        do {
            let queue = DispatchQueue(label: "test.party.rotate.inflight")
            let initialCode = "EFGH-6789"
            let server = try PartyHostServer(
                hostName: "Host",
                roomCode: initialCode,
                bindAddress: "127.0.0.1",
                enableDiscovery: false,
                pbkdf2Iterations: 1000,
                callbackQueue: queue
            )

            let started = expectation(description: "Host started")
            var hostPort: UInt16 = 0
            server.onStarted = { port, _ in hostPort = port; started.fulfill() }
            server.onApprovalRequested = { _ in
                XCTFail("In-flight handshake from revoked room code must never reach approval!")
            }

            try server.start()
            defer { server.stop() }
            wait(for: [started], timeout: 3)

            let sock = try PartyTCPSocket.connect(host: "127.0.0.1", port: hostPort, timeoutSeconds: 3)
            defer { sock.close() }

            let guest = try PartyGuestHandshake(roomCode: initialCode, guestName: "InFlight", iterations: 1000)
            let deadline = ProcessInfo.processInfo.systemUptime + 5
            try sock.writeFramedMessage(try guest.start().encode(), deadline: deadline)
            let serverHelloData = try sock.readFramedMessage(maxSize: PartyHandshakeMessage.maxEncodedSize, deadline: deadline)
            let serverHelloMsg = try PartyHandshakeMessage.decode(serverHelloData)
            let (clientAuth, _) = try guest.handleServerHello(serverHelloMsg)

            // Rotate room code BEFORE sending ClientAuth!
            _ = server.rotateRoomCode(automatic: false)

            try sock.writeFramedMessage(try clientAuth.encode(), deadline: deadline)
            let responseData = try sock.readFramedMessage(maxSize: PartyHandshakeMessage.maxEncodedSize, deadline: deadline)
            let responseMsg = try PartyHandshakeMessage.decode(responseData)
            guard case .reject = responseMsg else {
                return XCTFail("Expected .reject after room code rotation, got \(responseMsg)")
            }
        }
    }

    func testDiscoveryBrowserCapsTotalAndPerIPHosts() throws {
        let browser = PartyDiscoveryBrowser(callbackQueue: DispatchQueue(label: "test.party.discovery"))

        func makeBeacon(id: UUID = UUID(), name: String = "Host", port: UInt16 = 50000) throws -> Data {
            try JSONEncoder().encode(PartyDiscoveryPayload(
                v: PartyHandshakeCore.protocolVersion,
                id: id,
                name: name,
                port: port
            ))
        }

        // Same IP cannot register more than 2 hosts.
        let ip1 = "192.168.1.10"
        XCTAssertTrue(browser.ingestDatagram(try makeBeacon(name: "H1"), from: ip1, now: 100).changed)
        XCTAssertTrue(browser.ingestDatagram(try makeBeacon(name: "H2"), from: ip1, now: 100).changed)
        XCTAssertFalse(browser.ingestDatagram(try makeBeacon(name: "H3"), from: ip1, now: 100).changed)
        XCTAssertEqual(browser.currentHostsSnapshot().count, 2)

        // Total hosts capped at 32 across many local IPs.
        for subnet in 11..<50 {
            let ip = "192.168.1.\(subnet)"
            _ = browser.ingestDatagram(try makeBeacon(name: "A\(subnet)"), from: ip, now: 100)
            _ = browser.ingestDatagram(try makeBeacon(name: "B\(subnet)"), from: ip, now: 100)
        }
        XCTAssertEqual(browser.currentHostsSnapshot().count, PartyDiscoveryBrowser.maxDiscoveredHosts)

        // Stale expiry removes all entries after staleTimeout.
        XCTAssertTrue(browser.expireStale(now: 100 + PartyDiscoveryConstants.staleTimeout + 1))
        XCTAssertTrue(browser.currentHostsSnapshot().isEmpty)
    }

    func testHostDenyAfterEstablishedIsIgnoredAndPBKDF2BoundsChecked() throws {
        let host = try PartyHostHandshake(roomCode: "ABCD-2345", hostName: "Host", iterations: 1000)
        let guest = try PartyGuestHandshake(roomCode: "ABCD-2345", guestName: "Guest", iterations: 1000)
        let serverHello = try host.handleClientHello(try guest.start())
        let (clientAuth, _) = try guest.handleServerHello(serverHello)
        _ = try host.handleClientAuth(clientAuth)
        _ = try host.approve()
        XCTAssertEqual(host.state, .established(guestName: "Guest"))

        // Calling deny() after .established must not alter the established state.
        _ = host.deny(reason: "Too late")
        XCTAssertEqual(host.state, .established(guestName: "Guest"))

        // PBKDF2 rejects invalid/excessive key lengths.
        XCTAssertThrowsError(try PartyCrypto.pbkdf2HMACSHA256(
            password: Data("pw".utf8),
            salt: Data("salt".utf8),
            iterations: 1,
            keyLength: 0
        )) { err in
            XCTAssertEqual(err as? PartyCryptoError, .invalidParameters)
        }
        XCTAssertThrowsError(try PartyCrypto.pbkdf2HMACSHA256(
            password: Data("pw".utf8),
            salt: Data("salt".utf8),
            iterations: 1,
            keyLength: PartyCrypto.maxPBKDF2KeyLength + 1
        )) { err in
            XCTAssertEqual(err as? PartyCryptoError, .invalidParameters)
        }
    }
}
