#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
#endif

/// All durations count time spent running with Chomper selected.
struct GardenProgress: Codable {
    var companions = 0
    var elapsed = 0.0
    var wait: Double { companions == 0 ? 180 : 120 }
    var plantingTime: Double { elapsed - wait }
    static let capacity = 4

    mutating func advance(_ seconds: Double) {
        guard companions < Self.capacity else { return }
        elapsed += seconds
        while companions < Self.capacity && plantingTime >= 16 {
            elapsed -= wait + 16
            companions += 1
        }
        if companions == Self.capacity { elapsed = 0 }
    }
}

final class PlantGarden: PetRoutine {
    private let defaults: UserDefaults
    private let key = "chomper.garden.v1"
    private(set) var progress = GardenProgress()
    private var previewTime: Double?
    let previewTitle = "Preview a planting"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key),
           let saved = try? JSONDecoder().decode(GardenProgress.self, from: data),
           (0...GardenProgress.capacity).contains(saved.companions),
           saved.elapsed.isFinite, saved.elapsed >= 0, saved.plantingTime < 16 {
            progress = saved
        }
    }

    func advance(by seconds: Double) {
        if let t = previewTime { previewTime = t + seconds < 19 ? t + seconds : nil }
        let before = progress
        progress.advance(seconds)
        if before.companions != progress.companions || Int(before.elapsed / 10) != Int(progress.elapsed / 10) {
            save()
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(progress) { defaults.set(data, forKey: key) }
    }

    func relocated() {
        guard progress.elapsed > 0 else { return }
        progress.elapsed = 0
        save()
    }

    func preview() { previewTime = 0 }

    func draw(in g: CGContext, dance d: DanceState) {
        var scene = progress
        if let previewTime {
            scene.companions = min(scene.companions, GardenProgress.capacity - 1)
            scene.elapsed = scene.wait + previewTime
        }
        let homes = [17.0, 180, 43, 154]
        for slot in 0..<scene.companions {
            drawPot(in: g, x: homes[slot], slot: slot, growth: 1, time: d.time)
        }
        let age = scene.plantingTime
        guard scene.companions < homes.count, age >= 0 else { return }
        let slot = scene.companions
        let home = homes[slot]
        let slide = min(1, age / 3)
        let x = 100 + (home - 100) * slide
        let growth = min(1, max(0, (age - 7) / 9))
        drawPot(in: g, x: x, slot: slot, growth: growth, time: d.time)
        if age < 7 {
            // A vine reaches from Chomper to carry the pot, then tosses a golden seed.
            let retreat = min(1, max(0, (age - 4) / 2))
            let hand = CGPoint(x: x + (100 - x) * retreat, y: 19 + 38 * retreat)
            if retreat < 1 {
                g.setStrokeColor(NSColor(hex: 0x409849).cgColor)
                g.setLineWidth(4)
                g.move(to: CGPoint(x: 99, y: 58))
                g.addQuadCurve(to: hand, control: CGPoint(x: x, y: 60))
                g.strokePath()
                Draw.ellipse(g, hand.x, hand.y, 12, 6, fill: NSColor(hex: 0x86cc58))
            }
            if age >= 3 {
                let t = min(1, (age - 3) / 4)
                Draw.ellipse(g, 100 + (home - 100) * t, 57 * (1-t) + 15*t + 36*sin(.pi*t),
                             6, 8, fill: NSColor(hex: 0xffcd55))
            }
        }
    }

    private func drawPot(in g: CGContext, x: Double, slot: Int, growth: Double, time: Double) {
        let colors: [UInt32] = [0xf48f86, 0xffcf63, 0xb698ee, 0x75d7dd]
        g.setFillColor(NSColor(hex: 0xba643e).cgColor)
        g.fill(CGRect(x: x-8, y: 2, width: 16, height: 12))
        g.setFillColor(NSColor(hex: 0xe69a67).cgColor)
        g.fill(CGRect(x: x-11, y: 12, width: 22, height: 5))
        g.setFillColor(NSColor(hex: 0x503529).cgColor)
        g.fill(CGRect(x: x-8, y: 15, width: 16, height: 3))
        guard growth > 0 else { return }
        let tip = CGPoint(x: x + sin(time*2 + Double(slot))*2*growth, y: 17 + growth*(20 + Double(slot)*2))
        g.setStrokeColor(NSColor(hex: 0x438446).cgColor)
        g.setLineWidth(3)
        g.move(to: CGPoint(x: x, y: 17))
        g.addLine(to: tip)
        g.strokePath()
        Draw.ellipse(g, tip.x-4*growth, tip.y-5*growth, 12*growth, 6*growth, fill: NSColor(hex: 0x80bf62))
        Draw.ellipse(g, tip.x, tip.y, 14*growth, 11*growth, fill: NSColor(hex: colors[slot]))
        Draw.ellipse(g, tip.x+2*growth, tip.y+growth, 3*growth, 3*growth, fill: .black)
    }
}
