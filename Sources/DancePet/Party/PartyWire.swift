import Foundation
#if canImport(Cocoa)
import Cocoa
#endif
#if canImport(QuartzCore)
import QuartzCore
#endif

/// Only the host's analyzed envelopes and beat counter cross the link.
struct PartyBeat: Codable {
    let level: Float
    let beats: Int
    let strength: Float
    let audible: Bool
    let features: AudioFeatures
    let tempoInterval: Double?

    private static func currentMediaTime() -> Double {
        CACurrentMediaTime()
    }

    init(_ snapshot: AudioState.Snapshot) {
        level = snapshot.level
        beats = snapshot.beats
        strength = snapshot.strength
        audible = Self.currentMediaTime() - snapshot.lastAudio < 1.5
        features = snapshot.features
        tempoInterval = snapshot.tempoInterval
    }

    init(
        level: Float,
        beats: Int,
        strength: Float,
        audible: Bool,
        features: AudioFeatures,
        tempoInterval: Double? = nil
    ) {
        self.level = level
        self.beats = beats
        self.strength = strength
        self.audible = audible
        self.features = features
        self.tempoInterval = tempoInterval
    }

    var snapshot: AudioState.Snapshot? {
        guard beats >= 0, level.isFinite, strength.isFinite else { return nil }
        let tempo = tempoInterval ?? 0
        guard tempo.isFinite, tempo == 0 || (0.25...1.5).contains(tempo) else { return nil }
        let values: [Double] = [
            Double(level), Double(strength),
            features.kick, features.snare, features.hiHat,
            features.bass, features.vocal, features.treble,
            features.onset, features.brightness,
            features.subBass, features.midDensity,
            features.roughness, features.pulseClarity,
        ]
        guard values.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { return nil }
        return .init(level: level, beats: beats, strength: strength,
                     lastAudio: audible ? Self.currentMediaTime() : -100,
                     features: features, tempoInterval: tempo)
    }
}

enum PartyMessage: Codable {
    case probe
    case clock(Double)
    case music(PartyBeat, lease: Double)
    case travel(visiting: Bool, start: Double)
    case leave
}

/// A 120 × 150 premultiplied RGBA8 sprite encoded with a portable, strictly bounded pixel RLE codec.
/// Zero external compression libraries and zero decompression-bomb risk.
enum PartySprite {
    static let width = 120, height = 150
    static let pixelCount = width * height
    static let byteCount = pixelCount * 4 // 72,000 bytes exact
    private static let rleMagic: UInt8 = 0x50 // 'P' for Pixel-RLE v1
    // Worst case: 1 magic byte + ceil(18000 / 128) = 141 literal headers + 72,000 raw bytes = 72,142 bytes.
    static let maxEncodedBytes = 1 + ((pixelCount + 127) / 128) + byteCount

    /// Encodes exactly 72,000 bytes of premultiplied RGBA8 pixels into bounded pixel-RLE format.
    static func encodePixels(_ rgba: Data) -> Data? {
        guard rgba.count == byteCount else { return nil }
        let bytes = [UInt8](rgba)
        var out = [UInt8]()
        out.reserveCapacity(4096)
        out.append(rleMagic)

        var idx = 0 // pixel index in 0..<pixelCount
        while idx < pixelCount {
            let p0 = idx * 4
            let r = bytes[p0], g = bytes[p0 + 1], b = bytes[p0 + 2], a = bytes[p0 + 3]

            // Measure run of identical 4-byte pixels (max 128).
            var run = 1
            while run < 128 && (idx + run) < pixelCount {
                let q = (idx + run) * 4
                if bytes[q] == r && bytes[q + 1] == g && bytes[q + 2] == b && bytes[q + 3] == a {
                    run += 1
                } else {
                    break
                }
            }

            if run >= 2 {
                out.append(0x80 | UInt8(run - 1))
                out.append(r); out.append(g); out.append(b); out.append(a)
                idx += run
            } else {
                // Accumulate literal pixels up to 128 until a run of >= 2 begins.
                let litStart = idx
                var lit = 1
                while lit < 128 && (litStart + lit) < pixelCount {
                    let cur = litStart + lit
                    if cur + 1 < pixelCount {
                        let c0 = cur * 4, c1 = (cur + 1) * 4
                        if bytes[c0] == bytes[c1] && bytes[c0 + 1] == bytes[c1 + 1]
                            && bytes[c0 + 2] == bytes[c1 + 2] && bytes[c0 + 3] == bytes[c1 + 3] {
                            break
                        }
                    }
                    lit += 1
                }
                out.append(UInt8(lit - 1))
                let byteStart = litStart * 4
                let byteEnd = (litStart + lit) * 4
                out.append(contentsOf: bytes[byteStart..<byteEnd])
                idx += lit
            }
        }
        return Data(out)
    }

    /// Decodes bounded pixel-RLE data into exactly 72,000 bytes of RGBA8 pixels, or returns nil on any error.
    static func decodePixels(_ rle: Data) -> Data? {
        guard rle.count >= 6, rle.count <= maxEncodedBytes else { return nil }
        let input = [UInt8](rle)
        guard input[0] == rleMagic else { return nil }

        var output = [UInt8](repeating: 0, count: byteCount)
        var inIndex = 1
        var outIndex = 0

        while inIndex < input.count {
            let header = input[inIndex]
            inIndex += 1
            let isRun = (header & 0x80) != 0
            let count = Int(header & 0x7F) + 1
            let span = count * 4

            // Strictly bound output BEFORE writing to guarantee zero decompression-bomb risk.
            guard outIndex + span <= byteCount else { return nil }

            if isRun {
                guard inIndex + 4 <= input.count else { return nil }
                let r = input[inIndex], g = input[inIndex + 1], b = input[inIndex + 2], a = input[inIndex + 3]
                inIndex += 4
                for _ in 0..<count {
                    output[outIndex] = r
                    output[outIndex + 1] = g
                    output[outIndex + 2] = b
                    output[outIndex + 3] = a
                    outIndex += 4
                }
            } else {
                guard inIndex + span <= input.count else { return nil }
                for j in 0..<span {
                    output[outIndex + j] = input[inIndex + j]
                }
                inIndex += span
                outIndex += span
            }
        }

        guard outIndex == byteCount else { return nil }
        return Data(output)
    }

    #if canImport(Cocoa)
    private static let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

    static func encode(draw: (CGContext) -> Void) -> Data? {
        guard let g = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: bitmapInfo), let pixels = g.data else { return nil }
        g.scaleBy(x: CGFloat(width) / PetCanvas.size.width, y: CGFloat(height) / PetCanvas.size.height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: false)
        draw(g)
        NSGraphicsContext.restoreGraphicsState()
        let raw = Data(bytes: pixels, count: byteCount)
        return encodePixels(raw)
    }

    static func decode(_ data: Data) -> CGImage? {
        guard let pixels = decodePixels(data),
              let provider = CGDataProvider(data: pixels as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
    #elseif os(Windows)
    static func encode(draw: (CGContext) -> Void) -> Data? {
        guard let g = CGContext(width: width, height: height) else { return nil }
        CGContext.withCurrent(g) {
            g.scaleBy(x: CGFloat(width) / PetCanvas.size.width, y: CGFloat(height) / PetCanvas.size.height)
            draw(g)
        }
        guard let img = g.makeImage(), let rgba = img.copyRGBA() else { return nil }
        return encodePixels(rgba)
    }

    static func decode(_ data: Data) -> CGImage? {
        guard let pixels = decodePixels(data) else { return nil }
        return CGImage.fromRGBA(width: width, height: height, data: pixels)
    }
    #elseif os(Linux)
    static func encode(draw: (CGContext) -> Void) -> Data? {
        guard let g = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.scaleBy(x: CGFloat(width) / PetCanvas.size.width, y: CGFloat(height) / PetCanvas.size.height)
        draw(g)
        guard let rgba = g.copyRGBA() else { return nil }
        return encodePixels(rgba)
    }

    static func decode(_ data: Data) -> CGImage? {
        guard let pixels = decodePixels(data) else { return nil }
        return CGImage.fromRGBA(width: width, height: height, data: pixels)
    }
    #endif
}

enum PartyPacket {
    case control(PartyMessage)
    case sprite(Data)

    static let maxControlBodySize = 4096
    static let maxBodySize = 75_000

    func encodedBody() -> Data? {
        var body = Data()
        switch self {
        case .control(let message):
            guard let data = try? JSONEncoder().encode(message) else { return nil }
            guard data.count + 1 < Self.maxControlBodySize else { return nil }
            body.append(0)
            body.append(data)
        case .sprite(let data):
            guard data.count + 1 <= Self.maxBodySize else { return nil }
            body.append(1)
            body.append(data)
        }
        return body
    }

    static func decodeBody(_ body: Data) throws -> PartyPacket {
        guard (1...maxBodySize).contains(body.count) else { throw PartyDecoder.Invalid.packet }
        switch body.first {
        case 0 where body.count < maxControlBodySize:
            return .control(try JSONDecoder().decode(PartyMessage.self, from: body.dropFirst()))
        case 1:
            return .sprite(Data(body.dropFirst()))
        default:
            throw PartyDecoder.Invalid.packet
        }
    }

    func framed() -> Data? {
        guard let body = encodedBody() else { return nil }
        var length = UInt32(body.count).bigEndian
        return withUnsafeBytes(of: &length) { Data($0) } + body
    }
}

struct PartyDecoder {
    enum Invalid: Error { case packet }
    private var buffer = Data()

    mutating func append(_ bytes: Data) throws -> [PartyPacket] {
        buffer.append(bytes)
        var result = [PartyPacket]()
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            guard (1...PartyPacket.maxBodySize).contains(length) else { throw Invalid.packet }
            guard buffer.count >= length + 4 else { break }
            let body = Data(buffer.dropFirst(4).prefix(length))
            result.append(try PartyPacket.decodeBody(body))
            buffer.removeFirst(length + 4)
        }
        return result
    }
}
