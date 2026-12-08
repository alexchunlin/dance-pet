// swiftc -O track.swift -o track; track <ordered-jpeg-directory> <initial-subject-x, 0...1>
// Coordinates are image-height units, origin bottom-left. Confidence accompanies every point.
import Foundation
import Vision
import ImageIO

let args = CommandLine.arguments
guard args.count == 3, let subject = Double(args[2]) else { exit(2) }
let directory = URL(fileURLWithPath: args[1])
let names: [VNHumanBodyPoseObservation.JointName] = [
    .rightShoulder, .rightElbow, .rightWrist, .rightHip, .rightKnee, .rightAnkle,
    .leftShoulder, .leftElbow, .leftWrist, .leftHip, .leftKnee, .leftAnkle
]
var previous: CGPoint?
var frames: [[[Double]]] = []
for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    .filter({ $0.pathExtension == "jpg" }).sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
    let frame: [[Double]] = try autoreleasepool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return [] }
        let aspect = Double(image.width)/Double(image.height)
        let request = VNDetectHumanBodyPoseRequest()
        try VNImageRequestHandler(cgImage: image).perform([request])
        var best = Double.infinity
        var result: [[Double]] = []
        var center: CGPoint?
        for pose in request.results ?? [] {
            let pts = try pose.recognizedPoints(.all)
            guard let hip = pts[.root], hip.confidence >= 0.25 else { continue }
            let p = hip.location
            let distance = previous.map { hypot((p.x-$0.x)*aspect, p.y-$0.y) } ?? abs(p.x-subject)*aspect
            if previous != nil && distance > 0.18 { continue }
            guard distance < best else { continue }
            best = distance
            center = p
            result = names.map { name in
                guard let pt = pts[name], pt.confidence > 0.20 else { return [] }
                return [pt.location.x * aspect, pt.location.y, Double(pt.confidence)]
            }
        }
        if let center { previous = center }
        return result
    }
    frames.append(frame)
}
FileHandle.standardOutput.write(try JSONEncoder().encode(frames))
