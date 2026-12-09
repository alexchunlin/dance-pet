#if os(macOS)
// Nearby parties use AppKit and CoreBluetooth, so they are part of the Mac app only.
import Cocoa
import Compression
import QuartzCore

/// Only the host's analyzed envelopes and beat counter cross the link.
struct PartyBeat: Codable {
    let level: Float
    let beats: Int
    let strength: Float
    let audible: Bool
    let features: AudioFeatures

    init(_ snapshot: AudioState.Snapshot) {
        level = snapshot.level
        beats = snapshot.beats
        strength = snapshot.strength
        audible = CACurrentMediaTime() - snapshot.lastAudio < 1.5
        features = snapshot.features
    }

    var snapshot: AudioState.Snapshot? {
        let values = [Double(level), Double(strength), features.kick, features.snare, features.hiHat,
                      features.bass, features.vocal, features.treble, features.onset, features.brightness]
        guard beats >= 0, values.allSatisfy({ (0...1).contains($0) }) else { return nil }
        return .init(level: level, beats: beats, strength: strength,
                     lastAudio: audible ? CACurrentMediaTime() : -100, features: features)
    }
}

enum PartyMessage: Codable {
    case probe
    case clock(Double)
    case music(PartyBeat, lease: Double)
    case travel(visiting: Bool, start: Double)
    case leave
}

/// A 120 × 150 premultiplied RGBA sprite. A fixed-size decode buffer bounds peer input.
enum PartySprite {
    static let width = 120, height = 150
    private static let byteCount = width * height * 4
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
        var compressed = [UInt8](repeating: 0, count: byteCount + 1024)
        let size = compression_encode_buffer(&compressed, compressed.count,
                                             pixels.assumingMemoryBound(to: UInt8.self), byteCount, nil, COMPRESSION_LZFSE)
        return size > 0 ? Data(compressed.prefix(size)) : nil
    }

    static func decode(_ data: Data) -> CGImage? {
        // One extra byte distinguishes an oversized decompressed frame from an exact fit.
        var pixels = [UInt8](repeating: 0, count: byteCount + 1)
        let size = data.withUnsafeBytes { raw -> Int in
            guard let bytes = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_decode_buffer(&pixels, pixels.count, bytes, raw.count, nil, COMPRESSION_LZFSE)
        }
        guard size == byteCount, let provider = CGDataProvider(data: Data(pixels.prefix(size)) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}

enum PartyPacket {
    case control(PartyMessage)
    case sprite(Data)

    func framed() -> Data? {
        var body = Data()
        switch self {
        case .control(let message):
            guard let data = try? JSONEncoder().encode(message) else { return nil }
            body.append(0)
            body.append(data)
        case .sprite(let data):
            body.append(1)
            body.append(data)
        }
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
            guard (1...75000).contains(length) else { throw Invalid.packet }
            guard buffer.count >= length + 4 else { break }
            let body = buffer.dropFirst(4).prefix(length)
            switch body.first {
            case 0 where length < 4096:
                result.append(.control(try JSONDecoder().decode(PartyMessage.self, from: body.dropFirst())))
            case 1: result.append(.sprite(Data(body.dropFirst())))
            default: throw Invalid.packet
            }
            buffer.removeFirst(length + 4)
        }
        return result
    }
}
#endif
