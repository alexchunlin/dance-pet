import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if os(Windows)
import ucrt
#endif

/// Image-space measurements, normalized to the performer's proportions at authoring time.
/// There is no video decoder or pose detector in the desktop animation loop.
struct TrackedPose {
    fileprivate let values: [Double]
    var leftHand: CGPoint { CGPoint(x: values[0], y: values[1]) }
    var rightHand: CGPoint { CGPoint(x: values[3], y: values[4]) }
    var wormLevels: (chest: Double, hips: Double, toes: Double)? {
        values.count == 20 ? (values[17], values[18], values[19]) : nil
    }
    var lean: Double { values[6] }
    var shoulderTilt: Double { values[7] }
    var dip: Double { values[8] }
    var transfer: Double { values[9] }
    var shoulderWidth: Double { values[10] }

    func elbow(side: Double) -> Double { values[side < 0 ? 2 : 5] }
    func clearance(side: Double) -> Double { values[side < 0 ? 11 : 12] }
    func stride(side: Double) -> Double { values[side < 0 ? 13 : 15] }
    func knee(side: Double) -> Double { values[side < 0 ? 14 : 16] }

    func blended(to other: Self, amount: Double) -> Self {
        Self(values: other.values.indices.map { i in
            guard i < values.count else { return other.values[i] }
            return values[i] + (other.values[i]-values[i])*amount
        })
    }
}

struct TrackedPhrase: Decodable {
    let beats: Int
    let sourceURL: URL
    let samples: [[Int]]

    func pose(at beat: Double) -> TrackedPose {
        let count = samples.count
        let cycles = beat / Double(beats)
        let cursor = (cycles - floor(cycles)) * Double(count)
        let i = Int(cursor) % count
        let t = cursor - floor(cursor)
        let a = samples[i], b = samples[(i+1) % count]
        let values: [Double] = a.indices.map { channel in
            let delta = Double(b[channel] - a[channel])
            return (Double(a[channel]) + delta*t) * 0.001
        }
        return TrackedPose(values: values)
    }
}

enum MotionLibrary {
    static let phrases: [DanceMove: TrackedPhrase] = {
        let url = Bundle.main.url(forResource: "motion", withExtension: "json")
            ?? Bundle.module.url(forResource: "motion", withExtension: "json")
        guard let url, let data = try? Data(contentsOf: url),
              let source = try? JSONDecoder().decode([String: TrackedPhrase].self, from: data) else {
            preconditionFailure("Missing bundled dancer motion library")
        }
        return Dictionary(uniqueKeysWithValues: DanceMove.allCases.map { move in
            guard let phrase = source[move.rawValue], phrase.beats > 0, phrase.samples.count >= 2,
                  phrase.samples.allSatisfy({ $0.count == (move == .worm ? 20 : 17) }) else {
                preconditionFailure("Invalid reference phrase for " + move.rawValue)
            }
            return (move, phrase)
        })
    }()
}
