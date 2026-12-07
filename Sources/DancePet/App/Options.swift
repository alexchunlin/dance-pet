import Foundation

/// Command-line flags. Run `swift run DancePet --help` to see them.
struct Options {
    var petID: String?
    var fakeBPM: Double?
    var snapshotDir: String?
    var list = false

    static let help = """
    Usage: swift run DancePet [options]

      --pet <id>          Start with this pet (see --list)
      --fake-bpm [bpm]    Dance to a fake metronome instead of system audio (default 120).
                          No permissions needed: good for working on a pet.
      --snapshot <dir>    Render every pet (or just --pet) in a few poses to PNGs, then quit
      --list              List the pets
      --help              Show this help
    """

    static func parse(_ args: [String]) -> Options {
        var o = Options()
        var i = 1
        func value() -> String? {
            guard i + 1 < args.count, !args[i + 1].hasPrefix("--") else { return nil }
            i += 1
            return args[i]
        }
        while i < args.count {
            switch args[i] {
            case "--pet": o.petID = value()
            case "--fake-bpm": o.fakeBPM = value().flatMap(Double.init) ?? 120
            case "--snapshot": o.snapshotDir = value() ?? "snapshots"
            case "--list": o.list = true
            case "--help", "-h": print(help); exit(0)
            default:
                // macOS passes -NSDocumentRevisionsDebugMode etc. when launched from Xcode; ignore those.
                if !args[i].hasPrefix("-NS") { print("Unknown option \(args[i])\n\n\(help)"); exit(1) }
            }
            i += 1
        }
        if let id = o.petID, PetRegistry.find(id) == nil {
            print("No pet called \"\(id)\". Pets: \(PetRegistry.all.map { $0.id }.joined(separator: ", "))")
            exit(1)
        }
        return o
    }
}
