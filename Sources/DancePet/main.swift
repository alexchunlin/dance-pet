// Dance Pet: a little creature that sits on your desktop and dances to whatever your Mac is playing.

import Cocoa

let options = Options.parse(CommandLine.arguments)
let app = NSApplication.shared

if options.list {
    for p in PetRegistry.all { print("\(p.id)\t\(p.displayName) by \(p.author)") }
    exit(0)
}
if let dir = options.snapshotDir {
    Snapshots.render(to: dir, only: options.petID)
    exit(0)
}

let delegate = AppDelegate(options: options)
app.delegate = delegate
app.setActivationPolicy(.accessory)   // no Dock icon; right-click the pet to quit
app.run()
