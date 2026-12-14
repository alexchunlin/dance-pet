// Dance Pet: a little creature that sits on your desktop and dances to whatever your computer is playing.

import Foundation
#if os(macOS)
import Cocoa
#elseif os(Windows)
import ucrt
#elseif os(Linux)
import Glibc
#endif

let options = Options.parse(CommandLine.arguments)

if options.list {
    for p in PetRegistry.all { print("\(p.id)\t\(p.displayName) by \(p.author)") }
    exit(0)
}
if let dir = options.snapshotDir {
    Snapshots.render(to: dir, only: options.petID)
    exit(0)
}

#if os(macOS)
let app = NSApplication.shared
let delegate = AppDelegate(options: options)
app.delegate = delegate
app.setActivationPolicy(.accessory)   // no Dock icon; right-click the pet to quit
app.run()
#elseif os(Windows)
WinApp(options: options).run()
#elseif os(Linux)
LinuxApp(options: options).run()
#endif
