# Dance Pet

Dance Pet puts a character on your macOS, Windows, or Linux desktop that dances to the music already playing through your speakers or headphones. Try Chomper’s swaying leaves, watch Visor’s feet slide through Running Man, turn Orbit Sprout around to see the backpack behind its cracked helmet, watch Sunny’s propeller spin, or watch Thor throw and recall Mjolnir.

| Chomper | Visor | Orbit Sprout | Sunny | Thor |
|:-:|:-:|:-:|:-:|:-:|
| <img src="docs/pets/chomper.png" width="110" alt="Chomper, a spotted plant wearing sunglasses"> | <img src="docs/pets/visor.gif" width="110" alt="Visor dancing in a white suit"> | <img src="docs/pets/astronaut.png" width="110" alt="Orbit Sprout, an astronaut with a plant growing from its helmet"> | <img src="docs/pets/sunny.png" width="110" alt="Sunny, a yellow pixel-art penguin in a propeller cap"> | <img src="docs/pets/thor-dance.gif" width="110" alt="Thor throwing and recalling Mjolnir"> |
| `chomper` | `visor` | `astronaut` | `sunny` | `thor` |

## Try it

### macOS

You need macOS 14 or newer and Swift 5.9 or newer. Install Xcode or the Command Line Tools (`xcode-select --install`), then run the silent demo.

```bash
git clone https://github.com/alexchunlin/dance-pet.git
cd dance-pet
swift run DancePet --demo --pet visor
```

Dance Studio opens alongside the pet and starts the tour. To let the pet pick its own moves, choose **Automatic choreography** at the top of the move picker. This stops the tour and lets the music director choose on phrase boundaries. The demo uses a simulated beat and requires no audio-capture permission. To jump straight to the Shoot, run `swift run DancePet --demo --pet astronaut --move daBlocBoy`.

**To dance to your music**, run `swift run DancePet` and play a song. This starts in automatic mode. When macOS prompts you, grant Screen & System Audio Recording access to the terminal app you used, then quit and reopen that terminal. Dance Pet uses ScreenCaptureKit’s audio output. Right-click the pet to switch character, resize it, open Dance Studio, or quit. Drag it to place it on your desktop, and click to boop it.

**To run it as a Mac app**, use `scripts/build-app.sh` and open `build/Dance Pet.app`. Add `--install` to copy the build into `/Applications`. The app requests its own capture permission. If a rebuilt ad-hoc-signed app keeps prompting, `tccutil reset ScreenCapture dev.local.dancepet` clears its old grant so you can authorize it again.

### Windows 10 / 11

You need Windows 10 or 11 with the [Swift toolchain for Windows](https://www.swift.org/install/windows/) (Swift 5.9 or newer).

```powershell
git clone https://github.com/alexchunlin/dance-pet.git
cd dance-pet
swift run DancePet --demo --pet visor
```

**To dance to your music**, run `swift run DancePet` and play a song through your speakers or headphones. Dance Pet captures system playback directly via Windows WASAPI loopback — no extra privacy prompts or virtual audio cables required. Drag the transparent desktop pet anywhere, click to boop it, or right-click to switch pets, resize, open Dance Studio, or start a Wi-Fi Dance Party.

### Linux

The same code runs on Linux. The pet’s window, menu, Dance Studio, and Wi-Fi Dance Party use GTK 3, drawing goes through cairo, and the audio comes from PulseAudio, which PipeWire also provides. You need:

- Swift 6 or newer from [swift.org/install](https://www.swift.org/install/linux/). Tested with Swift 6 on Ubuntu 22.04 and 24.04.
- The GTK 3 and PulseAudio development packages:

  ```bash
  sudo apt install libgtk-3-dev libpulse-dev          # Debian, Ubuntu
  sudo dnf install gtk3-devel pulseaudio-libs-devel   # Fedora
  ```

- A desktop with a compositor, so the window can be transparent. GNOME, KDE Plasma and most others have one built in.

Then use the same commands as on macOS. Linux needs no permission prompt: Dance Pet records the monitor of your default output device, which is what you hear, never the microphone. To listen to a different output, set `DANCE_PET_SOURCE` to a source name from `pactl list short sources`. Settings live in `~/.config/DancePet.plist`.

The Linux window has been tested on X11. On a Wayland session it runs through XWayland, and whether it stays on top or remembers its position depends on your compositor.

## Bring a friend’s pet to your desktop

[Watch the two-screen teleport preview](docs/pets/nearby-party.gif)

Wi-Fi Dance Party works across **macOS, Windows, and Linux** on the same local Wi-Fi or LAN (no Bluetooth required). Your friend can run their own build with a custom pet registered—the host does not need the guest’s pet installed.

1. **On the computer playing music**, right-click the pet, open **Wi-Fi Dance Party…**, and choose **Host a Party**. Up to four friends can visit at once. Share the generated 8-character **Room Code** (`XXXX-XXXX`) with your friend (and the shown `IP:port` if your network blocks local multicast discovery).
2. **On each friend’s computer**, select their pet first. Right-click it, open **Wi-Fi Dance Party…**, choose **Find Wi-Fi Parties**, pick the host (or type their local `IP:port`), enter the host’s **Room Code**, and click **Send My Pet**.
3. **Approve the visitor on the host**: after cryptographic verification succeeds, the host sees an **Allow / Deny** prompt before any pet appears on screen.
4. Watch the pet dissolve on its home screen and materialize beside the host. Its owner’s Dance Studio now follows the host’s audio. Choose **Bring My Pet Home** on the guest or **End Party** on the host to beam the pet back. If Wi-Fi drops, a four-second lease automatically returns the pet home.

**Security by design:** Every Wi-Fi party session is mutually authenticated with an ephemeral X25519 key exchange bound to the room code via salted PBKDF2-HMAC-SHA256 + HKDF-SHA256, and every packet is end-to-end encrypted with ChaCha20-Poly1305 AEAD and strict replay protection. Connections are restricted to local/private LAN addresses only, failed auth attempts are rate-limited with automatic room-code rotation, and the wire carries only beat envelopes and bounded transparent pixel-RLE sprites—never recorded audio or executable code.

## Thor

Thor throws and recalls Mjolnir in a 16-beat routine with lightning and a thunderclap on release and catch on macOS, Windows, and Linux. Play system music to drive his steps. [Watch the routine with sound](docs/pets/thor-thunder.mp4)

Run `swift run DancePet --pet thor` and play a song through your speakers or headphones.

Pass `--claude` to have Thor follow local Claude Code activity instead. This mode reads the live session status files written by recent Claude Code versions. On macOS, run `./scripts/install-thunder-hook` once for thunder when you submit a Claude prompt.

## What the engine can do

| Capability | Where to see it |
|---|---|
| Follow a song | Multi-band comb-filter beat tracking locks onto BPM across kicks, snares, and acoustic strums. Dance Studio displays live BPM, detected genre, mood, and eight spectral meters (kick, snare, hi-hat, bass, vocal-range energy, treble, onsets, and brightness). |
| Choose choreography | Real-time genre detection adapts choreography to **Country**, **Hip-Hop / Rap**, **Rock & Roll**, **Electronic**, **Pop / Funk**, and **Acoustic / Ballad** while scaling with section mood (Chill, Groove, Bass & hats, Driving). The director selects on phrase boundaries and tracks recent moves. |
| Retarget 41 moves | Visor and Orbit Sprout share a score. Two-bone inverse kinematics (IK) places each character’s hands and feet using its own segment lengths. Compare the planted foot in Running Man, the supporting palm in a CC Kick-Out, and the chest-to-ankle wave in The Worm. [Full comparison reel](docs/pets/dance-reel.mp4) |
| Show turns and isolations | Hips, ribs and head can face different directions. Eight views, knee bends and independent shoulder movement let a skin show its side and back. [Directional sheet](docs/pets/directional-views.png) · [Turns and hips](docs/pets/turns-and-hips.mp4) · [Hip-hop isolations](docs/pets/isolations.mp4) |
| Handle props and longer actions | Lighter Sway strikes a lighter and carries it in the raised hand. Chomper starts planting after three minutes in one spot and can grow four companions. Right-click Chomper and choose **Preview a planting** to see the sequence. [Party and breaking tour](docs/pets/party-and-breaking.mp4) |

<details>
<summary>All 41 moves in Dance Studio tour order</summary>

| Tour position | Moves |
|---|---|
| 1–5 | Kick Bounce, Snare Snap, Hi-Hat Shuffle, Bass Roll, Vocal Sway |
| 6–10 | Treble Twinkle, Onset Pop, Bright Spin, Double Hop, Moonwalk |
| 11–15 | Body Wave, Robot, Twist, Stomp, Float |
| 16–20 | Shimmy, Slide, Freeze Frame, Disco, Confetti Finale |
| 21–25 | Chill Sway, Step Touch, Dougie, Squat Twerk, Grapevine |
| 26–30 | Running Man, House Jack, Cabbage Patch, Chest Hit, Rib Slide |
| 31–35 | Fresno, Boogaloo Roll Walk, Down Lock, Da Bloc Boy (Shoot), The Sprinkler |
| 36–40 | Toprock Cross Step, CC Kick-Out, Overhead Clap, Lighter Sway, The Worm |
| 41 | Toe-Heel |

The tour spends five seconds on each move. Use the picker to stay on one move while you work on your skin. [Running Man on Visor and Orbit Sprout](docs/pets/running-man.gif)

</details>

Each move has a dancer reference under **Watch dancer reference ↗** in Dance Studio. The app samples bundled joint measurements in beat time. The tracking audit gives the source passages and joint coverage. To rebuild them, place the source videos in one directory as `<video ID>.mp4`, install ffmpeg and uv, and run `uv run --with numpy python scripts/motion/build.py /path/to/videos` on macOS. [Tracking audit](docs/motion-tracking.md) · [Video IDs](scripts/motion/references.json) · [100-move research catalog](docs/dance-references.md)

## Make a pet that uses the engine

A custom pet compiles into the Swift app. It needs a character file and one registry entry. The example below draws a small signal lamp with articulated limbs. Once registered, it can perform every move in Dance Studio.

### 1. Draw your character on a rig

Create `Sources/DancePet/Pets/Beacon.swift` and paste the following code. Give your character a unique lowercase `id`, a menu name and your author handle.

```swift
#if canImport(Cocoa)
import Cocoa
#else
import Foundation
#endif

final class Beacon: RiggedPet {
    static let id = "beacon"
    static let displayName = "Beacon"
    static let author = "your-github-handle"
    static let rig = CharacterRig.biped

    func draw(in g: CGContext, pose: RigPose, dance: DanceState) {
        let shell = NSColor(hex: 0x227c83)
        let lens = dance.isBooped ? NSColor.white : NSColor(hex: 0xffc857)
        let nearSide = pose.body.ribs.nearSide

        func drawLimb(_ part: LimbPose) {
            g.setStrokeColor(shell.cgColor)
            g.setLineWidth(part.limb.role == .foot ? 10 : 7)
            g.setLineCap(.round)
            g.setLineJoin(.round)
            g.beginPath()
            g.addLines(between: [part.start, part.joint, part.tip])
            g.strokePath()
            Draw.ellipse(g, part.tip.x, part.tip.y, 12, 9, fill: lens)
        }

        for part in pose.limbs where part.limb.role == .foot || part.limb.side != nearSide {
            drawLimb(part)
        }

        g.saveGState()
        g.concatenate(pose.chest)
        Draw.ellipse(g, 100, 129, 48, 69, fill: shell)
        Draw.ellipse(g, 100, 166, 44, 39, fill: shell)
        if pose.body.head.frontal > 0 {
            let eyeX = 100 + 12 * pose.body.head.lateral
            Draw.ellipse(g, eyeX, 168, 19, dance.isAsleep ? 3 : 13, fill: lens)
        }
        g.restoreGState()

        for part in pose.limbs where part.limb.role == .hand && part.limb.side == nearSide {
            drawLimb(part)
        }
    }
}
```

The transparent canvas is **200 × 250 points**, with the origin at the bottom left. Each solved limb already has a socket (`start`), elbow or knee (`joint`), and hand or foot (`tip`) in drawing coordinates. Apply `pose.chest` to upper-body artwork and `pose.torso` to pelvis artwork. The rig’s draw wrapper applies the stage transform for floorwork. Visor shows how to layer clothing over the joints. [Character rig](Sources/DancePet/Core/CharacterRig.swift) · [Visor skin](Sources/DancePet/Pets/Visor.swift)

### 2. Register it

Append `Beacon.self` to `PetRegistry.all`. The same list supplies the right-click menu, `--pet`, `--list` and snapshot rendering. [PetRegistry.swift](Sources/DancePet/Pets/PetRegistry.swift)

```swift
static let all: [Pet.Type] = [
    Chomper.self,
    Visor.self,
    Astronaut.self,
    Thor.self,
    Beacon.self,
]
```

### 3. Check it in motion

```bash
swift run DancePet --list
swift run DancePet --demo --pet beacon --move runningMan
```

In Dance Studio, try **Bright Spin** to check your layer order and **The Worm** to see whether the head and limbs clear the floor. Press **Ctrl-C** to stop the app, edit your skin, and rerun. For repeatable stills and a test run, run these commands.

```bash
swift run DancePet --pet beacon --snapshot snapshots
open snapshots/beacon-groove.png
swift test
```

The snapshot command writes asleep, groove, beat, loud and booped poses. For a silent fixed tempo, use `swift run DancePet --fake-bpm 90 --pet beacon`. To check the same pet against a real track, use `swift run DancePet --pet beacon`.

### 4. Adapt the example to your art

- **Different proportions or anatomy.** The engine includes `.biped`, `.compact`, `.quadruped` and `.winged` skeletons. Pick the roles your skin draws, or define a `CharacterRig` with custom shoulder and hip sockets, rest tips, segment lengths, bend directions and sides. Limbs with the same gait side step together. Orbit Sprout defines its own proportions and draws pixel sleeves and boots around the solved joints. [Astronaut.swift](Sources/DancePet/Pets/Astronaut.swift)
- **Directional art.** Use `pose.body.hips` for the lower body, `pose.body.ribs` for the chest and `pose.body.head` for the face. Each provides an `octant` for eight-direction art and `nearSide` for drawing order. [BodyMovement.swift](Sources/DancePet/Core/BodyMovement.swift)
- **Music reactions.** Use `dance.audio.bass` for a pulse, `dance.audio.vocal` for mouth movement, and `dance.awake` to fade into an idle pose. `dance.time` is the animation clock. Implement `beat(_:)` or `booped(_:)` to spawn a particle once per event. [Pet.swift](Sources/DancePet/Core/Pet.swift)
- **Pixel or non-humanoid characters.** Draw using Core Graphics or build a 40 × 50 `PixelCanvas` and call `render(in:)`. A skin can also conform directly to `Pet` and implement `draw(in:dance:)`. Chomper uses that path for its potted body, solved stalk and leaf gestures. [Drawing helpers](Sources/DancePet/Core/Drawing.swift) · [Chomper.swift](Sources/DancePet/Pets/Chomper.swift)
- **Persistent behavior.** Implement `makeRoutine()` to return a `PetRoutine`. The view advances its clock independently of the music, calls `relocated()` when the pet moves and draws the routine after the dance. Store any progress your character should remember. [Routine interface](Sources/DancePet/Core/PetRoutine.swift) · [Chomper’s garden](Sources/DancePet/Pets/PlantGarden.swift)

### Contribute your pet

Start a branch with `git switch -c pet/beacon`. Include one original character per PR, its registry entry and a preview. Copy its groove snapshot to `docs/pets/<id>.png` and add it to the gallery above. Try a real track, run `swift build` and fill out the PR template. Skins draw through the Core Graphics calls on `CGContext`. On Linux these come from a cairo-backed stand-in that covers only the calls the current pets use, so if your skin needs another call, add it to [Graphics.swift](Sources/DancePet/Linux/Graphics.swift) or say in your PR that you could not test on Linux. For changes to the shared audio, choreography or window code, open an issue first to discuss the effect on other pets. [Pet PR template](.github/pull_request_template.md)

## Inside the engine

| Component | Responsibility |
|---|---|
| [AudioAnalyzer](Sources/DancePet/Audio/AudioAnalyzer.swift) | Extracts live envelopes and beat evidence from system audio. |
| [MusicDirector](Sources/DancePet/Core/MusicDirector.swift) | Classifies the section and chooses the next phrase. |
| [DanceScore](Sources/DancePet/Core/DanceScore.swift) | Samples dancer measurements, schedules foot contacts and adds musical accents. |
| [CharacterRig](Sources/DancePet/Core/CharacterRig.swift) | Fits the pelvis to the contacts, solves limb targets and applies floorwork. |
| [PetView](Sources/DancePet/App/PetView.swift) | Advances the engine, renders the selected skin and manages interaction and routines on macOS. |
| [LinuxApp](Sources/DancePet/Linux/LinuxApp.swift) | Does the same on Linux with GTK, and [LinuxSystemAudio](Sources/DancePet/Linux/LinuxSystemAudio.swift) captures audio through PulseAudio. |
| [Graphics](Sources/DancePet/Linux/Graphics.swift) | Provides the Core Graphics calls the skins use on Linux, drawn with cairo. |
