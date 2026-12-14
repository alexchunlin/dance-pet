#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif
#if os(Windows)
import ucrt
#endif

/// Everything a pet needs to know to dance. The app rebuilds this 60 times a second.
struct DanceState {
    /// Seconds since the app started. Use this for animation instead of the wall clock.
    var time: Double
    /// How loud the music is right now, 0...1, smoothed. 0 in silence.
    var level: Double
    /// 1 while music is playing; fades slowly to 0 after it stops.
    var awake: Double
    /// Goes up by one on every beat.
    var beatCount: Int
    /// Seconds since the last beat.
    var sinceBeat: Double
    /// Estimated seconds between beats (0.5 = 120 BPM).
    var beatInterval: Double
    /// How hard the last beat hit, 0...1.
    var beatStrength: Double
    /// +1 or -1, flips on every beat. Handy for left/right moves.
    var side: Double
    /// Seconds since someone last clicked the pet.
    var sinceBoop: Double

    /// The current whole-pet move and its audio drivers.
    var move: DanceMove = .kickBounce
    var audio = DanceAudio()
    var moveBlend = 0.0
    var motion: DanceMotion?

    /// True when no music has played for a while.
    var isAsleep: Bool { awake < 0.35 }
    /// 0 at the beat, 1 when the next beat is due.
    var beatPhase: Double { min(sinceBeat / beatInterval, 1) }
    /// 0...1 jump curve: rises after each beat and lands on the next one.
    var hop: Double { beatPhase < 1 ? sin(.pi * beatPhase) * beatStrength * awake : 0 }
    /// 0...1 spike right on the beat that dies away fast. Use it for squash and impact.
    var landing: Double { exp(-sinceBeat * 14) * beatStrength * awake }
    /// True for a moment after a click.
    var isBooped: Bool { sinceBoop < 0.45 }
}

/// A dancing pet. Add your own by making a class that conforms to this, then list it in `PetRegistry`.
protocol Pet: AnyObject {
    /// Short unique name used on the command line: `swift run DancePet --pet <id>`.
    static var id: String { get }
    /// Name shown in the right-click menu.
    static var displayName: String { get }
    /// Your GitHub handle.
    static var author: String { get }

    init()

    func makeRoutine() -> PetRoutine?
    func animatesBody(for move: DanceMove) -> Bool

    /// Draw one frame. The canvas is `PetCanvas.size` points (200 x 250), origin at the bottom-left,
    /// and is cleared before every frame. Keep the pet's feet near y = 0.
    func draw(in g: CGContext, dance: DanceState)

    /// Called once on every beat. Optional.
    func beat(_ dance: DanceState)

    /// Called when someone clicks the pet. Optional.
    func booped(_ dance: DanceState)
}

extension Pet {
    func animatesBody(for move: DanceMove) -> Bool { self is any RiggedPet }
    func makeRoutine() -> PetRoutine? { nil }
    func beat(_ dance: DanceState) {}
    func booped(_ dance: DanceState) {}
}

enum PetCanvas {
    static let size = CGSize(width: 200, height: 250)
}
