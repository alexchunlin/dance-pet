#if os(macOS)
import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let options: Options
    private var window: NSWindow!
    private var audio: AudioSource!

    init(options: Options) { self.options = options }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let waiting = (window?.contentView as? PetView)?.party.returnPetsBeforeQuit {
            sender.reply(toApplicationShouldTerminate: true)
        }
        return waiting == true ? .terminateLater : .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        (window?.contentView as? PetView)?.saveRoutine()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let defaults = UserDefaults.standard
        let bpm = options.fakeBPM ?? (options.demo ? 120 : nil)
        if let bpm {
            audio = FakeAudio(bpm: bpm)
        } else if options.claude {
            audio = ClaudeActivity()
        } else {
            audio = SystemAudio()
        }

        let saved = defaults.double(forKey: "scale")
        let scale = saved > 0 ? saved : 1
        let size = NSSize(width: PetCanvas.size.width * scale, height: PetCanvas.size.height * scale)
        let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame

        window = NSWindow(contentRect: NSRect(x: vf.maxX - size.width - 40, y: vf.minY + 4, width: size.width, height: size.height),
                          styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let petKey = audio is ClaudeActivity ? "claudePet" : "pet"
        let defaultPet = audio is ClaudeActivity ? "thor" : PetRegistry.all[0].id
        let savedPet = options.demo ? nil : defaults.string(forKey: petKey)
        let petType = PetRegistry.find(options.petID ?? savedPet ?? defaultPet) ?? PetRegistry.all[0]
        let view = PetView(audio: audio, pet: petType.init())
        view.engine.manualMove = options.move
        view.scale = scale
        window.contentView = view
        window.setFrameAutosaveName("DancePetWindow")   // remembers where you dragged it
        window.setContentSize(size)
        window.orderFrontRegardless()

        audio.start()
        if options.demo { view.openStudio(touring: options.move == nil) }
    }
}
#endif
