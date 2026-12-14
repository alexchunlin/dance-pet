import Foundation
#if canImport(Security)
import Security
#elseif os(Windows)
import CWinPlatform
#elseif os(Linux)
import Glibc
#endif

enum PartyCryptoError: Error, Equatable {
    case randomGenerationFailed
    case invalidKeyLength
    case invalidNonceLength
    case lowOrderPoint
    case authenticationFailed
    case sequenceOverflow
    case invalidCiphertext
    case invalidParameters
}

/// 8-character room code using a 32-character unambiguous alphabet (40 bits of entropy).
enum PartyRoomCode {
    static let alphabet: [Character] = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ") // 32 chars exact
    private static let alphabetSet: Set<Character> = Set(alphabet)
    static let length = 8

    static func generate() throws -> String {
        let random = try PartyCrypto.randomBytes(length)
        var chars = [Character]()
        chars.reserveCapacity(length + 1)
        for (index, byte) in random.enumerated() {
            if index == 4 { chars.append("-") }
            // 256 is an exact multiple of 32, so masking has zero modulo bias.
            chars.append(alphabet[Int(byte & 0x1F)])
        }
        return String(chars)
    }

    /// Normalizes user input (uppercase, strips hyphens/whitespace) to 8 canonical characters, or nil if invalid.
    static func normalize(_ input: String) -> String? {
        let stripped = input.uppercased().filter { ch in
            ch != "-" && ch != " " && ch != "\t" && ch != "\n" && ch != "\r"
        }
        guard stripped.count == length, stripped.allSatisfy({ alphabetSet.contains($0) }) else {
            return nil
        }
        return stripped
    }

    static func format(_ input: String) -> String? {
        guard let norm = normalize(input) else { return nil }
        let idx = norm.index(norm.startIndex, offsetBy: 4)
        return "\(norm[..<idx])-\(norm[idx...])"
    }

    static func isValid(_ input: String) -> Bool {
        normalize(input) != nil
    }
}

/// Pure-Swift, zero-dependency, cross-platform cryptographic primitives (macOS, Windows & Linux).
enum PartyCrypto {
    // MARK: - OS CSPRNG

    static func randomBytes(_ count: Int) throws -> Data {
        guard count >= 0 else { throw PartyCryptoError.invalidParameters }
        if count == 0 { return Data() }
        var bytes = [UInt8](repeating: 0, count: count)
        #if canImport(Security)
        let status = bytes.withUnsafeMutableBytes { buf -> OSStatus in
            guard let base = buf.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, base)
        }
        guard status == errSecSuccess else { throw PartyCryptoError.randomGenerationFailed }
        return Data(bytes)
        #elseif os(Windows)
        let ok = bytes.withUnsafeMutableBufferPointer { buf -> Bool in
            guard let base = buf.baseAddress else { return false }
            return dpw_random_bytes(base, count)
        }
        guard ok else { throw PartyCryptoError.randomGenerationFailed }
        return Data(bytes)
        #elseif os(Linux)
        var fd: Int32 = -1
        repeat {
            fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC)
        } while fd < 0 && errno == EINTR
        guard fd >= 0 else { throw PartyCryptoError.randomGenerationFailed }
        defer { _ = close(fd) }
        var total = 0
        while total < count {
            let (n, readErr) = bytes.withUnsafeMutableBytes { buf -> (Int, Int32) in
                guard let base = buf.baseAddress else { return (-1, EINVAL) }
                let got = Glibc.read(fd, base.advanced(by: total), count - total)
                return (got, got < 0 ? errno : 0)
            }
            if n > 0 {
                total += n
            } else if n < 0 && readErr == EINTR {
                continue
            } else {
                throw PartyCryptoError.randomGenerationFailed
            }
        }
        return Data(bytes)
        #else
        throw PartyCryptoError.randomGenerationFailed
        #endif
    }

    // MARK: - Constant-Time Comparison

    static func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        let aBytes = [UInt8](a)
        let bBytes = [UInt8](b)
        var diff: UInt8 = (aBytes.count == bBytes.count) ? 0 : 1
        let minCount = min(aBytes.count, bBytes.count)
        for i in 0..<minCount {
            diff |= aBytes[i] ^ bBytes[i]
        }
        return diff == 0
    }

    // MARK: - SHA-256 (FIPS 180-4)

    fileprivate struct SHA256State {
        var h0: UInt32 = 0x6a09e667
        var h1: UInt32 = 0xbb67ae85
        var h2: UInt32 = 0x3c6ef372
        var h3: UInt32 = 0xa54ff53a
        var h4: UInt32 = 0x510e527f
        var h5: UInt32 = 0x9b05688c
        var h6: UInt32 = 0x1f83d9ab
        var h7: UInt32 = 0x5be0cd19

        private static let k: [UInt32] = [
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
            0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
            0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
            0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
            0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
        ]

        @inline(__always)
        private static func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 {
            (x >> n) | (x << (32 - n))
        }

        mutating func compressBlock(_ bytes: UnsafePointer<UInt8>, schedule w: inout [UInt32]) {
            for i in 0..<16 {
                let j = i * 4
                w[i] = (UInt32(bytes[j]) << 24)
                    | (UInt32(bytes[j + 1]) << 16)
                    | (UInt32(bytes[j + 2]) << 8)
                    | UInt32(bytes[j + 3])
            }
            compressSchedule(&w)
        }

        mutating func compressSchedule(_ w: inout [UInt32]) {
            for i in 16..<64 {
                let s0 = Self.rotr(w[i - 15], 7) ^ Self.rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = Self.rotr(w[i - 2], 17) ^ Self.rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }

            var a = h0, b = h1, c = h2, d = h3
            var e = h4, f = h5, g = h6, h = h7

            for i in 0..<64 {
                let s1 = Self.rotr(e, 6) ^ Self.rotr(e, 11) ^ Self.rotr(e, 25)
                let ch = (e & f) ^ ((~e) & g)
                let temp1 = h &+ s1 &+ ch &+ Self.k[i] &+ w[i]
                let s0 = Self.rotr(a, 2) ^ Self.rotr(a, 13) ^ Self.rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ maj

                h = g
                g = f
                f = e
                e = d &+ temp1
                d = c
                c = b
                b = a
                a = temp1 &+ temp2
            }

            h0 = h0 &+ a
            h1 = h1 &+ b
            h2 = h2 &+ c
            h3 = h3 &+ d
            h4 = h4 &+ e
            h5 = h5 &+ f
            h6 = h6 &+ g
            h7 = h7 &+ h
        }

        func digestBytes() -> [UInt8] {
            var out = [UInt8](repeating: 0, count: 32)
            let words = [h0, h1, h2, h3, h4, h5, h6, h7]
            for i in 0..<8 {
                let v = words[i]
                out[i * 4] = UInt8(truncatingIfNeeded: v >> 24)
                out[i * 4 + 1] = UInt8(truncatingIfNeeded: v >> 16)
                out[i * 4 + 2] = UInt8(truncatingIfNeeded: v >> 8)
                out[i * 4 + 3] = UInt8(truncatingIfNeeded: v)
            }
            return out
        }
    }

    static func sha256(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        return Data(sha256Bytes(bytes))
    }

    private static func sha256Bytes(_ bytes: [UInt8], initialState: SHA256State = SHA256State(),
                                    prefixByteCount: UInt64 = 0) -> [UInt8] {
        var state = initialState
        var schedule = [UInt32](repeating: 0, count: 64)
        let count = bytes.count
        var offset = 0

        bytes.withUnsafeBufferPointer { buf in
            if let base = buf.baseAddress {
                while offset + 64 <= count {
                    state.compressBlock(base.advanced(by: offset), schedule: &schedule)
                    offset += 64
                }
            }
        }

        var tail = [UInt8](repeating: 0, count: 64)
        let remaining = count - offset
        for i in 0..<remaining {
            tail[i] = bytes[offset + i]
        }
        tail[remaining] = 0x80

        let totalBits = (prefixByteCount &+ UInt64(count)) &* 8
        if remaining >= 56 {
            tail.withUnsafeBufferPointer { buf in
                state.compressBlock(buf.baseAddress!, schedule: &schedule)
            }
            for i in 0..<64 { tail[i] = 0 }
        }
        for i in 0..<8 {
            tail[56 + i] = UInt8(truncatingIfNeeded: totalBits >> (56 - i * 8))
        }
        tail.withUnsafeBufferPointer { buf in
            state.compressBlock(buf.baseAddress!, schedule: &schedule)
        }
        return state.digestBytes()
    }

    // MARK: - HMAC-SHA256 (RFC 2104)

    static func hmacSHA256(key: Data, message: Data) -> Data {
        let (ipadState, opadState) = hmacMidstates(key: [UInt8](key))
        let inner = sha256Bytes([UInt8](message), initialState: ipadState, prefixByteCount: 64)
        let outer = sha256Bytes(inner, initialState: opadState, prefixByteCount: 64)
        return Data(outer)
    }

    private static func hmacMidstates(key: [UInt8]) -> (ipad: SHA256State, opad: SHA256State) {
        var keyBlock = [UInt8](repeating: 0, count: 64)
        let normalizedKey = key.count > 64 ? sha256Bytes(key) : key
        for i in 0..<normalizedKey.count {
            keyBlock[i] = normalizedKey[i]
        }
        var ipad = [UInt8](repeating: 0, count: 64)
        var opad = [UInt8](repeating: 0, count: 64)
        for i in 0..<64 {
            ipad[i] = keyBlock[i] ^ 0x36
            opad[i] = keyBlock[i] ^ 0x5c
        }
        var ipadState = SHA256State()
        var opadState = SHA256State()
        var schedule = [UInt32](repeating: 0, count: 64)
        ipad.withUnsafeBufferPointer { ipadState.compressBlock($0.baseAddress!, schedule: &schedule) }
        opad.withUnsafeBufferPointer { opadState.compressBlock($0.baseAddress!, schedule: &schedule) }
        return (ipadState, opadState)
    }

    // MARK: - PBKDF2-HMAC-SHA256 (RFC 2898)

    static let maxPBKDF2KeyLength = 1024 * 1024

    static func pbkdf2HMACSHA256(password: Data, salt: Data, iterations: Int, keyLength: Int) throws -> Data {
        guard iterations > 0, keyLength > 0, keyLength <= maxPBKDF2KeyLength else {
            throw PartyCryptoError.invalidParameters
        }
        let (ipadState, opadState) = hmacMidstates(key: [UInt8](password))
        let saltBytes = [UInt8](salt)
        let blockCount = (keyLength + 31) / 32
        var derived = [UInt8]()
        derived.reserveCapacity(blockCount * 32)
        var schedule = [UInt32](repeating: 0, count: 64)

        for blockIndex in 1...blockCount {
            var firstInput = saltBytes
            let be = UInt32(blockIndex)
            firstInput.append(UInt8(truncatingIfNeeded: be >> 24))
            firstInput.append(UInt8(truncatingIfNeeded: be >> 16))
            firstInput.append(UInt8(truncatingIfNeeded: be >> 8))
            firstInput.append(UInt8(truncatingIfNeeded: be))

            let inner1 = sha256Bytes(firstInput, initialState: ipadState, prefixByteCount: 64)
            let u1 = sha256Bytes(inner1, initialState: opadState, prefixByteCount: 64)

            // Convert 32-byte digest into 8 UInt32 words for zero-allocation inner loop.
            var u0 = loadBE32(u1, 0), u1w = loadBE32(u1, 4), u2 = loadBE32(u1, 8), u3 = loadBE32(u1, 12)
            var u4 = loadBE32(u1, 16), u5 = loadBE32(u1, 20), u6 = loadBE32(u1, 24), u7 = loadBE32(u1, 28)
            var t0 = u0, t1 = u1w, t2 = u2, t3 = u3, t4 = u4, t5 = u5, t6 = u6, t7 = u7

            if iterations > 1 {
                for _ in 2...iterations {
                    // Inner: SHA256(ipad || U) where total length = 64 + 32 = 96 bytes = 768 bits.
                    var innerState = ipadState
                    schedule[0] = u0; schedule[1] = u1w; schedule[2] = u2; schedule[3] = u3
                    schedule[4] = u4; schedule[5] = u5; schedule[6] = u6; schedule[7] = u7
                    schedule[8] = 0x80000000; schedule[9] = 0; schedule[10] = 0; schedule[11] = 0
                    schedule[12] = 0; schedule[13] = 0; schedule[14] = 0; schedule[15] = 768
                    innerState.compressSchedule(&schedule)

                    // Outer: SHA256(opad || innerDigest) where total length = 64 + 32 = 96 bytes = 768 bits.
                    var outerState = opadState
                    schedule[0] = innerState.h0; schedule[1] = innerState.h1
                    schedule[2] = innerState.h2; schedule[3] = innerState.h3
                    schedule[4] = innerState.h4; schedule[5] = innerState.h5
                    schedule[6] = innerState.h6; schedule[7] = innerState.h7
                    schedule[8] = 0x80000000; schedule[9] = 0; schedule[10] = 0; schedule[11] = 0
                    schedule[12] = 0; schedule[13] = 0; schedule[14] = 0; schedule[15] = 768
                    outerState.compressSchedule(&schedule)

                    u0 = outerState.h0; u1w = outerState.h1; u2 = outerState.h2; u3 = outerState.h3
                    u4 = outerState.h4; u5 = outerState.h5; u6 = outerState.h6; u7 = outerState.h7

                    t0 ^= u0; t1 ^= u1w; t2 ^= u2; t3 ^= u3
                    t4 ^= u4; t5 ^= u5; t6 ^= u6; t7 ^= u7
                }
            }

            let words = [t0, t1, t2, t3, t4, t5, t6, t7]
            for w in words {
                derived.append(UInt8(truncatingIfNeeded: w >> 24))
                derived.append(UInt8(truncatingIfNeeded: w >> 16))
                derived.append(UInt8(truncatingIfNeeded: w >> 8))
                derived.append(UInt8(truncatingIfNeeded: w))
            }
        }
        return Data(derived.prefix(keyLength))
    }

    // MARK: - HKDF-SHA256 (RFC 5869)

    static func hkdfExtract(salt: Data, ikm: Data) -> Data {
        let actualSalt = salt.isEmpty ? Data(repeating: 0, count: 32) : salt
        return hmacSHA256(key: actualSalt, message: ikm)
    }

    static func hkdfExpand(prk: Data, info: Data, outputLength: Int) throws -> Data {
        guard prk.count >= 32, outputLength >= 0, outputLength <= 255 * 32 else {
            throw PartyCryptoError.invalidParameters
        }
        if outputLength == 0 { return Data() }
        let n = (outputLength + 31) / 32
        var okm = Data()
        okm.reserveCapacity(n * 32)
        var t = Data()
        for i in 1...n {
            var input = Data()
            input.reserveCapacity(t.count + info.count + 1)
            input.append(t)
            input.append(info)
            input.append(UInt8(i))
            t = hmacSHA256(key: prk, message: input)
            okm.append(t)
        }
        return Data(okm.prefix(outputLength))
    }

    static func hkdfSHA256(ikm: Data, salt: Data, info: Data, outputLength: Int) throws -> Data {
        let prk = hkdfExtract(salt: salt, ikm: ikm)
        return try hkdfExpand(prk: prk, info: info, outputLength: outputLength)
    }

    // MARK: - X25519 (RFC 7748)

    private typealias GF = [Int64] // 16 limbs, radix 2^16

    private static let x25519Basepoint = Data([9] + [UInt8](repeating: 0, count: 31))
    private static let gfZero: GF = [Int64](repeating: 0, count: 16)
    private static let gfOne: GF = [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    private static let gf121665: GF = [0xdb41, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

    static func generateX25519KeyPair() throws -> (privateKey: Data, publicKey: Data) {
        let priv = try randomBytes(32)
        let pub = try x25519PublicKey(privateKey: priv)
        return (priv, pub)
    }

    static func x25519PublicKey(privateKey: Data) throws -> Data {
        try x25519(privateKey: privateKey, publicKey: x25519Basepoint)
    }

    static func x25519(privateKey: Data, publicKey: Data) throws -> Data {
        guard privateKey.count == 32, publicKey.count == 32 else {
            throw PartyCryptoError.invalidKeyLength
        }
        var z = [UInt8](privateKey)
        // RFC 7748 Section 5 scalar clamping
        z[0] &= 248
        z[31] &= 127
        z[31] |= 64

        let x1 = gfUnpack([UInt8](publicKey))
        var x2 = gfOne
        var z2 = gfZero
        var x3 = x1
        var z3 = gfOne

        var swap: Int64 = 0
        for pos in stride(from: 254, through: 0, by: -1) {
            let bit = Int64((z[pos >> 3] >> (pos & 7)) & 1)
            swap ^= bit
            gfCSwap(&x2, &x3, swap)
            gfCSwap(&z2, &z3, swap)
            swap = bit

            let a = gfAdd(x2, z2)
            let aa = gfSquare(a)
            let b = gfSub(x2, z2)
            let bb = gfSquare(b)
            let e = gfSub(aa, bb)
            let c = gfAdd(x3, z3)
            let d = gfSub(x3, z3)
            let da = gfMul(d, a)
            let cb = gfMul(c, b)
            x3 = gfSquare(gfAdd(da, cb))
            z3 = gfMul(x1, gfSquare(gfSub(da, cb)))
            x2 = gfMul(aa, bb)
            z2 = gfMul(e, gfAdd(aa, gfMul(gf121665, e)))
        }
        gfCSwap(&x2, &x3, swap)
        gfCSwap(&z2, &z3, swap)

        let z2Inv = gfInvert(z2)
        let result = gfPack(gfMul(x2, z2Inv))

        // RFC 7748 Section 6.1: reject low-order points producing an all-zero shared secret.
        var nonZero: UInt8 = 0
        for byte in result { nonZero |= byte }
        guard nonZero != 0 else { throw PartyCryptoError.lowOrderPoint }
        return Data(result)
    }

    private static func gfUnpack(_ n: [UInt8]) -> GF {
        var o = [Int64](repeating: 0, count: 16)
        for i in 0..<16 {
            o[i] = Int64(n[2 * i]) + (Int64(n[2 * i + 1]) << 8)
        }
        // RFC 7748 Section 5: mask the most significant bit of the final byte.
        o[15] &= 0x7fff
        return o
    }

    private static func gfCarry(_ o: inout GF) {
        for i in 0..<16 {
            let c = o[i] >> 16
            o[i] -= c << 16
            if i < 15 {
                o[i + 1] += c
            } else {
                o[0] += c * 38
            }
        }
    }

    private static func gfCSwap(_ p: inout GF, _ q: inout GF, _ swap: Int64) {
        let mask = Int64(0) &- swap
        for i in 0..<16 {
            let t = mask & (p[i] ^ q[i])
            p[i] ^= t
            q[i] ^= t
        }
    }

    private static func gfPack(_ n: GF) -> [UInt8] {
        var t = n
        gfCarry(&t)
        gfCarry(&t)
        gfCarry(&t)
        var m = [Int64](repeating: 0, count: 16)
        for _ in 0..<2 {
            m[0] = t[0] - 0xffed
            for i in 1..<15 {
                m[i] = t[i] - 0xffff - ((m[i - 1] >> 16) & 1)
                m[i - 1] &= 0xffff
            }
            m[15] = t[15] - 0x7fff - ((m[14] >> 16) & 1)
            let borrow = (m[15] >> 16) & 1
            m[14] &= 0xffff
            gfCSwap(&t, &m, 1 - borrow)
        }
        var out = [UInt8](repeating: 0, count: 32)
        for i in 0..<16 {
            out[2 * i] = UInt8(truncatingIfNeeded: t[i] & 0xff)
            out[2 * i + 1] = UInt8(truncatingIfNeeded: t[i] >> 8)
        }
        return out
    }

    private static func gfAdd(_ a: GF, _ b: GF) -> GF {
        var o = [Int64](repeating: 0, count: 16)
        for i in 0..<16 { o[i] = a[i] + b[i] }
        return o
    }

    private static func gfSub(_ a: GF, _ b: GF) -> GF {
        var o = [Int64](repeating: 0, count: 16)
        for i in 0..<16 { o[i] = a[i] - b[i] }
        return o
    }

    private static func gfMul(_ a: GF, _ b: GF) -> GF {
        var t = [Int64](repeating: 0, count: 31)
        for i in 0..<16 {
            let ai = a[i]
            for j in 0..<16 {
                t[i + j] += ai * b[j]
            }
        }
        for i in 0..<15 {
            t[i] += 38 * t[i + 16]
        }
        var o = Array(t[0..<16])
        gfCarry(&o)
        gfCarry(&o)
        return o
    }

    private static func gfSquare(_ a: GF) -> GF {
        gfMul(a, a)
    }

    private static func gfInvert(_ i: GF) -> GF {
        // Computes i^(2^255 - 21) mod (2^255 - 19).
        var c = i
        for a in stride(from: 253, through: 0, by: -1) {
            c = gfSquare(c)
            if a != 2 && a != 4 {
                c = gfMul(c, i)
            }
        }
        return c
    }

    // MARK: - ChaCha20-Poly1305 AEAD (RFC 8439)

    static func chacha20Block(key: Data, counter: UInt32, nonce: Data) throws -> Data {
        guard key.count == 32 else { throw PartyCryptoError.invalidKeyLength }
        guard nonce.count == 12 else { throw PartyCryptoError.invalidNonceLength }
        let keyBytes = [UInt8](key)
        let nonceBytes = [UInt8](nonce)
        return Data(chacha20BlockBytes(key: keyBytes, counter: counter, nonce: nonceBytes))
    }

    static func chacha20Poly1305Seal(key: Data, nonce: Data, plaintext: Data, aad: Data) throws -> Data {
        guard key.count == 32 else { throw PartyCryptoError.invalidKeyLength }
        guard nonce.count == 12 else { throw PartyCryptoError.invalidNonceLength }

        let keyBytes = [UInt8](key)
        let nonceBytes = [UInt8](nonce)
        let ptBytes = [UInt8](plaintext)
        let aadBytes = [UInt8](aad)

        let otk = Array(chacha20BlockBytes(key: keyBytes, counter: 0, nonce: nonceBytes).prefix(32))
        let ciphertext = try chacha20XOR(key: keyBytes, initialCounter: 1, nonce: nonceBytes, input: ptBytes)
        let tag = poly1305AEADTag(otk: otk, aad: aadBytes, ciphertext: ciphertext)

        var sealed = Data()
        sealed.reserveCapacity(ciphertext.count + 16)
        sealed.append(contentsOf: ciphertext)
        sealed.append(contentsOf: tag)
        return sealed
    }

    static func chacha20Poly1305Open(key: Data, nonce: Data, ciphertextAndTag: Data, aad: Data) throws -> Data {
        guard key.count == 32 else { throw PartyCryptoError.invalidKeyLength }
        guard nonce.count == 12 else { throw PartyCryptoError.invalidNonceLength }
        guard ciphertextAndTag.count >= 16 else { throw PartyCryptoError.invalidCiphertext }

        let keyBytes = [UInt8](key)
        let nonceBytes = [UInt8](nonce)
        let aadBytes = [UInt8](aad)

        let ctLen = ciphertextAndTag.count - 16
        let ciphertext = [UInt8](ciphertextAndTag.prefix(ctLen))
        let providedTag = Data(ciphertextAndTag.suffix(16))

        let otk = Array(chacha20BlockBytes(key: keyBytes, counter: 0, nonce: nonceBytes).prefix(32))
        let expectedTag = Data(poly1305AEADTag(otk: otk, aad: aadBytes, ciphertext: ciphertext))

        guard constantTimeEqual(expectedTag, providedTag) else {
            throw PartyCryptoError.authenticationFailed
        }

        let plaintext = try chacha20XOR(key: keyBytes, initialCounter: 1, nonce: nonceBytes, input: ciphertext)
        return Data(plaintext)
    }

    static func poly1305(key: Data, message: Data) throws -> Data {
        guard key.count == 32 else { throw PartyCryptoError.invalidKeyLength }
        return Data(poly1305Bytes(key: [UInt8](key), message: [UInt8](message)))
    }

    @inline(__always)
    private static func rotl32(_ x: UInt32, _ n: UInt32) -> UInt32 {
        (x << n) | (x >> (32 - n))
    }

    @inline(__always)
    private static func quarterRound(_ state: inout [UInt32], _ a: Int, _ b: Int, _ c: Int, _ d: Int) {
        state[a] = state[a] &+ state[b]; state[d] ^= state[a]; state[d] = rotl32(state[d], 16)
        state[c] = state[c] &+ state[d]; state[b] ^= state[c]; state[b] = rotl32(state[b], 12)
        state[a] = state[a] &+ state[b]; state[d] ^= state[a]; state[d] = rotl32(state[d], 8)
        state[c] = state[c] &+ state[d]; state[b] ^= state[c]; state[b] = rotl32(state[b], 7)
    }

    private static func chacha20BlockBytes(key: [UInt8], counter: UInt32, nonce: [UInt8]) -> [UInt8] {
        let initial: [UInt32] = [
            0x61707865, 0x3320646e, 0x79622d32, 0x6b206574,
            loadLE32(key, 0), loadLE32(key, 4), loadLE32(key, 8), loadLE32(key, 12),
            loadLE32(key, 16), loadLE32(key, 20), loadLE32(key, 24), loadLE32(key, 28),
            counter,
            loadLE32(nonce, 0), loadLE32(nonce, 4), loadLE32(nonce, 8),
        ]
        var working = initial
        for _ in 0..<10 {
            // Column rounds
            quarterRound(&working, 0, 4, 8, 12)
            quarterRound(&working, 1, 5, 9, 13)
            quarterRound(&working, 2, 6, 10, 14)
            quarterRound(&working, 3, 7, 11, 15)
            // Diagonal rounds
            quarterRound(&working, 0, 5, 10, 15)
            quarterRound(&working, 1, 6, 11, 12)
            quarterRound(&working, 2, 7, 8, 13)
            quarterRound(&working, 3, 4, 9, 14)
        }
        var out = [UInt8](repeating: 0, count: 64)
        for i in 0..<16 {
            let v = working[i] &+ initial[i]
            out[i * 4] = UInt8(truncatingIfNeeded: v)
            out[i * 4 + 1] = UInt8(truncatingIfNeeded: v >> 8)
            out[i * 4 + 2] = UInt8(truncatingIfNeeded: v >> 16)
            out[i * 4 + 3] = UInt8(truncatingIfNeeded: v >> 24)
        }
        return out
    }

    private static func chacha20XOR(key: [UInt8], initialCounter: UInt32, nonce: [UInt8], input: [UInt8]) throws -> [UInt8] {
        // RFC 8439: block counter must never overflow UInt32.max.
        let maxBlocks = UInt64(UInt32.max - initialCounter) + 1
        let requiredBlocks = (UInt64(input.count) + 63) / 64
        guard requiredBlocks <= maxBlocks else {
            throw PartyCryptoError.invalidParameters
        }
        var output = [UInt8](repeating: 0, count: input.count)
        var counter = initialCounter
        var offset = 0
        while offset < input.count {
            let keystream = chacha20BlockBytes(key: key, counter: counter, nonce: nonce)
            let chunkLen = min(64, input.count - offset)
            for i in 0..<chunkLen {
                output[offset + i] = input[offset + i] ^ keystream[i]
            }
            offset += chunkLen
            if offset < input.count {
                counter += 1
            }
        }
        return output
    }

    private static func poly1305AEADTag(otk: [UInt8], aad: [UInt8], ciphertext: [UInt8]) -> [UInt8] {
        var macInput = [UInt8]()
        let aadPad = (16 - (aad.count % 16)) % 16
        let ctPad = (16 - (ciphertext.count % 16)) % 16
        macInput.reserveCapacity(aad.count + aadPad + ciphertext.count + ctPad + 16)
        macInput.append(contentsOf: aad)
        if aadPad > 0 { macInput.append(contentsOf: repeatElement(UInt8(0), count: aadPad)) }
        macInput.append(contentsOf: ciphertext)
        if ctPad > 0 { macInput.append(contentsOf: repeatElement(UInt8(0), count: ctPad)) }
        appendLE64(&macInput, UInt64(aad.count))
        appendLE64(&macInput, UInt64(ciphertext.count))
        return poly1305Bytes(key: otk, message: macInput)
    }

    private static func poly1305Bytes(key: [UInt8], message: [UInt8]) -> [UInt8] {
        // Donna-64 Poly1305 mod (2^130 - 5) using 5x26-bit limbs.
        let r0 = UInt64(loadLE32(key, 0)) & 0x3ffffff
        let r1 = (UInt64(loadLE32(key, 3)) >> 2) & 0x3ffff03
        let r2 = (UInt64(loadLE32(key, 6)) >> 4) & 0x3ffc0ff
        let r3 = (UInt64(loadLE32(key, 9)) >> 6) & 0x3f03fff
        let r4 = (UInt64(loadLE32(key, 12)) >> 8) & 0x00fffff

        let s1 = r1 * 5
        let s2 = r2 * 5
        let s3 = r3 * 5
        let s4 = r4 * 5

        var h0: UInt64 = 0, h1: UInt64 = 0, h2: UInt64 = 0, h3: UInt64 = 0, h4: UInt64 = 0

        var offset = 0
        var block = [UInt8](repeating: 0, count: 16)
        while offset < message.count {
            let remaining = message.count - offset
            let hibit: UInt64
            if remaining >= 16 {
                for i in 0..<16 { block[i] = message[offset + i] }
                hibit = 1 << 24
                offset += 16
            } else {
                for i in 0..<16 { block[i] = 0 }
                for i in 0..<remaining { block[i] = message[offset + i] }
                block[remaining] = 1
                hibit = 0
                offset = message.count
            }

            h0 += UInt64(loadLE32(block, 0)) & 0x3ffffff
            h1 += (UInt64(loadLE32(block, 3)) >> 2) & 0x3ffffff
            h2 += (UInt64(loadLE32(block, 6)) >> 4) & 0x3ffffff
            h3 += (UInt64(loadLE32(block, 9)) >> 6) & 0x3ffffff
            h4 += (UInt64(loadLE32(block, 12)) >> 8) | hibit

            let d0 = h0 * r0 + h1 * s4 + h2 * s3 + h3 * s2 + h4 * s1
            var d1 = h0 * r1 + h1 * r0 + h2 * s4 + h3 * s3 + h4 * s2
            var d2 = h0 * r2 + h1 * r1 + h2 * r0 + h3 * s4 + h4 * s3
            var d3 = h0 * r3 + h1 * r2 + h2 * r1 + h3 * r0 + h4 * s4
            var d4 = h0 * r4 + h1 * r3 + h2 * r2 + h3 * r1 + h4 * r0

            var c = d0 >> 26; h0 = d0 & 0x3ffffff
            d1 += c; c = d1 >> 26; h1 = d1 & 0x3ffffff
            d2 += c; c = d2 >> 26; h2 = d2 & 0x3ffffff
            d3 += c; c = d3 >> 26; h3 = d3 & 0x3ffffff
            d4 += c; c = d4 >> 26; h4 = d4 & 0x3ffffff
            h0 += c * 5; c = h0 >> 26; h0 &= 0x3ffffff
            h1 += c
        }

        // Full carry
        var c: UInt64
        c = h1 >> 26; h1 &= 0x3ffffff; h2 += c
        c = h2 >> 26; h2 &= 0x3ffffff; h3 += c
        c = h3 >> 26; h3 &= 0x3ffffff; h4 += c
        c = h4 >> 26; h4 &= 0x3ffffff; h0 += c * 5
        c = h0 >> 26; h0 &= 0x3ffffff; h1 += c

        // Constant-time conditional subtraction of p = 2^130 - 5
        var g0 = h0 + 5; c = g0 >> 26; g0 &= 0x3ffffff
        var g1 = h1 + c; c = g1 >> 26; g1 &= 0x3ffffff
        var g2 = h2 + c; c = g2 >> 26; g2 &= 0x3ffffff
        var g3 = h3 + c; c = g3 >> 26; g3 &= 0x3ffffff
        var g4 = h4 + c &- (1 << 26)

        let mask = (g4 >> 63) &- 1
        g0 &= mask; g1 &= mask; g2 &= mask; g3 &= mask; g4 &= mask
        let invMask = ~mask
        h0 = (h0 & invMask) | g0
        h1 = (h1 & invMask) | g1
        h2 = (h2 & invMask) | g2
        h3 = (h3 & invMask) | g3
        h4 = (h4 & invMask) | g4

        // Assemble 128-bit integer and add s mod 2^128
        h0 = (h0 | (h1 << 26)) & 0xffffffff
        h1 = ((h1 >> 6) | (h2 << 20)) & 0xffffffff
        h2 = ((h2 >> 12) | (h3 << 14)) & 0xffffffff
        h3 = ((h3 >> 18) | (h4 << 8)) & 0xffffffff

        var f = h0 + UInt64(loadLE32(key, 16)); h0 = f & 0xffffffff; f >>= 32
        f += h1 + UInt64(loadLE32(key, 20)); h1 = f & 0xffffffff; f >>= 32
        f += h2 + UInt64(loadLE32(key, 24)); h2 = f & 0xffffffff; f >>= 32
        f += h3 + UInt64(loadLE32(key, 28)); h3 = f & 0xffffffff

        var tag = [UInt8](repeating: 0, count: 16)
        storeLE32(&tag, 0, UInt32(h0))
        storeLE32(&tag, 4, UInt32(h1))
        storeLE32(&tag, 8, UInt32(h2))
        storeLE32(&tag, 12, UInt32(h3))
        return tag
    }

    // MARK: - Endian Helpers

    @inline(__always)
    private static func loadBE32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    @inline(__always)
    private static func loadLE32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    @inline(__always)
    private static func storeLE32(_ bytes: inout [UInt8], _ offset: Int, _ v: UInt32) {
        bytes[offset] = UInt8(truncatingIfNeeded: v)
        bytes[offset + 1] = UInt8(truncatingIfNeeded: v >> 8)
        bytes[offset + 2] = UInt8(truncatingIfNeeded: v >> 16)
        bytes[offset + 3] = UInt8(truncatingIfNeeded: v >> 24)
    }

    @inline(__always)
    private static func appendLE64(_ bytes: inout [UInt8], _ v: UInt64) {
        for shift in stride(from: 0, to: 64, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: v >> shift))
        }
    }
}

/// Authenticated directional session cipher using ChaCha20-Poly1305 with monotonic sequence nonces.
struct PartySessionCipher {
    private let sendKey: Data
    private let recvKey: Data
    private(set) var sendSeq: UInt64 = 0
    private(set) var recvSeq: UInt64 = 0
    let isHost: Bool

    init(sendKey: Data, recvKey: Data, isHost: Bool) throws {
        guard sendKey.count == 32, recvKey.count == 32 else {
            throw PartyCryptoError.invalidKeyLength
        }
        self.sendKey = sendKey
        self.recvKey = recvKey
        self.isHost = isHost
    }

    private static func makeNonce(seq: UInt64) -> Data {
        var nonce = Data(capacity: 12)
        nonce.append(contentsOf: [0, 0, 0, 0])
        var le = seq.littleEndian
        withUnsafeBytes(of: &le) { nonce.append(contentsOf: $0) }
        return nonce
    }

    private static func makeAAD(direction: UInt8, seq: UInt64, plaintextLength: Int) -> Data {
        var aad = Data(capacity: 13)
        aad.append(direction)
        var seqBE = seq.bigEndian
        withUnsafeBytes(of: &seqBE) { aad.append(contentsOf: $0) }
        var lenBE = UInt32(plaintextLength).bigEndian
        withUnsafeBytes(of: &lenBE) { aad.append(contentsOf: $0) }
        return aad
    }

    mutating func encrypt(_ plaintext: Data) throws -> Data {
        guard sendSeq < UInt64.max else { throw PartyCryptoError.sequenceOverflow }
        guard plaintext.count <= Int(UInt32.max) else { throw PartyCryptoError.invalidParameters }
        let direction: UInt8 = isHost ? 1 : 2
        let nonce = Self.makeNonce(seq: sendSeq)
        let aad = Self.makeAAD(direction: direction, seq: sendSeq, plaintextLength: plaintext.count)
        let sealed = try PartyCrypto.chacha20Poly1305Seal(key: sendKey, nonce: nonce, plaintext: plaintext, aad: aad)
        sendSeq += 1
        return sealed
    }

    mutating func decrypt(_ sealed: Data) throws -> Data {
        guard recvSeq < UInt64.max else { throw PartyCryptoError.sequenceOverflow }
        guard sealed.count >= 16 else { throw PartyCryptoError.invalidCiphertext }
        let plaintextLength = sealed.count - 16
        let direction: UInt8 = isHost ? 2 : 1
        let nonce = Self.makeNonce(seq: recvSeq)
        let aad = Self.makeAAD(direction: direction, seq: recvSeq, plaintextLength: plaintextLength)
        let plaintext = try PartyCrypto.chacha20Poly1305Open(key: recvKey, nonce: nonce, ciphertextAndTag: sealed, aad: aad)
        recvSeq += 1
        return plaintext
    }
}
