import Cocoa

/// Long-running behavior ticks independently of drawing, beats, and the selected move.
protocol PetRoutine: AnyObject {
    func advance(by seconds: Double)
    func relocated()
    func save()
    func draw(in g: CGContext, dance: DanceState)
    var previewTitle: String { get }
    func preview()
}
