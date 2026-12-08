# Dance Pet

A pixel-art Thor sits on your Mac or Linux desktop. He dances with Mjolnir while any local Claude Code session is working, then settles into his idle pose when the last one finishes or waits for input. This fork of Alex Chunlin’s Dance Pet also includes the original music-driven dances.

```bash
swift run DancePet
```

Thor checks Claude Code’s per-process status files in `~/.claude/sessions` twice a second (or under `CLAUDE_CONFIG_DIR` when set). Live sessions reporting `busy` drive the dance. Sessions in shell mode leave Thor idle. This requires a Claude Code version that publishes session status. For lightning and a short thunderclap when you submit a Claude Code prompt, run `./scripts/install-thunder-hook` once. It adds a user-level `UserPromptSubmit` hook that touches a local timestamp file. If an already-open Claude session doesn’t pick up the hook, restart that session. Linux sound uses `paplay` or `aplay`.

Thor’s 16-beat routine opens with a spinning hammer throw and recall, switches to running-man footwork and heel kicks, then finishes with an overhead hammer drop and a low freeze. Two-link inverse kinematics sets the elbows and knees from wrist and ankle targets. Thunder sounds and lightning flashes when Mjolnir leaves his hand and again when he catches it. Both desktop apps use the same frames and a matching lightning overlay that follows Mjolnir. To rebuild the frames after editing the choreography, run `python3 scripts/motion/thor.py` with Pillow installed.

## Run Thor on Linux

From the repo, run `./linux/dance-pet`. For an immediate ten-second dance, launch with `./linux/dance-pet --preview`. Thor then follows Claude activity automatically. On Linux he opens on the first secondary monitor when one is connected. Drag him to move him, or right-click to preview the dance again or quit.

The Linux pet uses Python 3, GTK 3, PyGObject, and Cairo. On Ubuntu or Debian, install missing dependencies with `sudo apt install python3-gi python3-gi-cairo gir1.2-gtk-3.0`. On Wayland, window placement and always-on-top behavior depend on the compositor.

## macOS pets and music mode

Everyone can add their own pet. Pick one from the right-click menu.

| Thor | Chomper | Visor | Copper Hound | Ribbon Finch | Boxy | Orbit Sprout |
|:-:|:-:|:-:|:-:|:-:|:-:|:-:|
| <img src="docs/pets/thor-dance.gif" width="75"> | <img src="docs/pets/chomper.png" width="95"> | <img src="docs/pets/visor.gif" width="95"> | <img src="docs/pets/hound.png" width="95"> | <img src="docs/pets/finch.png" width="95"> | <img src="docs/pets/boxy.png" width="95"> | <img src="docs/pets/astronaut.png" width="95"> |
| `thor` | `chomper` | `visor` | `hound` | `finch` | `boxy` | `astronaut` |

## What you need on macOS

- A Mac on macOS 14 or newer
- Swift 5.9 or newer: install Xcode, or just the command line tools with `xcode-select --install`

## Try all 28 dances

```bash
swift run DancePet --demo
```

Chomper appears with the Dance Studio panel. The silent tour spends five seconds on each move and loops after 140 seconds. Pick a move to hold it, pick **Automatic choreography** to let the simulated track drive the selection, or click **Tour all 28** to start over. Add `--pet boxy` or `--pet visor` to try the same choreography on a different pet.

| | Moves in tour order |
|---|---|
| 1–5 | Kick Bounce, Snare Snap, Hi-Hat Shuffle, Bass Roll, Vocal Sway |
| 6–10 | Treble Twinkle, Onset Pop, Bright Spin, Double Hop, Moonwalk |
| 11–15 | Body Wave, Robot, Twist, Stomp, Float |
| 16–20 | Shimmy, Slide, Freeze Frame, Disco, Confetti Finale |
| 21–24 | Chill Sway, Step Touch, Dougie, Squat Twerk |
| 25–28 | Grapevine, Running Man, House Jack, Cabbage Patch |

**Automatic choreography** listens over several seconds and shows its current mood in Dance Studio. Sparse attacks favor a chill sway, even on a loud sustained passage. Strong bass with busy hats and a spaced snare favors Dougie and Squat Twerk. Driving percussion favors House Jack and Running Man. Each mood has a short repertoire, a repeat penalty and a phrase length. A two-beat Step Touch connects a traveling move to or from a low twerk stance. These are musical heuristics, so different genres with similar drum patterns can share moves. The [100-move research catalog](docs/dance-references.md) links the teachers, demonstrations, and syllabi used for the designs.

For your own music, run `swift run DancePet --music`, play a track, then right-click the pet and choose **Open Dance Studio…**. The meters show kick, snare, hi-hat, bass, vocal estimate, treble, onset (a new sound starting), and brightness. These are estimates from the mixed audio. A guitar or keyboard in the vocal range can move the vocal meter too.

Preview a specific move with `swift run DancePet --demo --pet astronaut --move runningMan`. [Running Man on Visor and Orbit Sprout](docs/pets/running-man.gif)

## Run it

```bash
git clone git@github.com:prajapatisarvesh/dance-pet.git
cd dance-pet
swift run DancePet --fake-bpm 120
```

The first build takes about a minute; after that, rebuilds take a few seconds. `--fake-bpm` makes the pet dance to a fake metronome, so it needs no permissions and no music playing. It's the mode you'll use most while making a pet.

To dance to real music, use audio mode:

```bash
swift run DancePet --music
```

macOS will ask to let **your terminal app** (Terminal, iTerm, VS Code…) record the screen and system audio. That's how the pet hears your music; it never records the screen. Allow it, then quit and reopen the terminal, because macOS only applies the permission after a restart.

Using the pet:
- **Drag** it anywhere. It remembers where you leave it.
- **Click** it to boop it.
- **Right-click** to switch pets, change the size, or quit. There's no Dock icon.
- Press **Ctrl-C** in the terminal to stop a dev run.

## Dancer references

[Watch the full comparison reel](docs/pets/dance-reel.mp4). Each move gets four seconds at 120 BPM, starting with Running Man. The left panel draws the measured joints from the source video. The other two panels use the same Visor and Orbit Sprout renderers as the desktop app. Choose **Watch dancer reference ↗** in Dance Studio to open the example for the current move. The [tracking audit](docs/motion-tracking.md) links directly to each dancer and lists the exact passage.

The shared score samples a dancer’s wrists, elbows, shoulder line, hips, knees and ankles in beat time. The IK solver fits those measurements to each pet. The score keeps step contacts and adds kick and snare accents. Running Man reserves a grounded shoe for the backslide, the Twist pivots on planted feet, and Bright Spin uses shoulder separation and ankle lift for its turn and jump. Disco and Shimmy use close-up upper-body tracks with procedural feet.

To rebuild the motion data on macOS, place each reference video in a directory as `<video ID>.mp4` using the IDs in [references.json](scripts/motion/references.json). With Xcode command line tools, ffmpeg and uv installed, run `uv run --with numpy python scripts/motion/build.py /path/to/videos`. This reruns Apple Vision, rebuilds the motion resource and writes the tracking audit. The shipped app reads the joint data offline.

## Turns and hip movement

Choose **Tour turns & hips** in Dance Studio to loop through Bright Spin, Squat Twerk, Body Wave, House Jack, and Running Man. Watch how the astronaut’s visor gives way to the backpack during the turn, and how the hips rise against a steadier chest in the squat. [20-second playback](docs/pets/turns-and-hips.mp4) · [Eight views of all six pets](docs/pets/directional-views.png)

The score gives the hips and ribs separate headings, plus hip lift, roll, backward travel and torso pitch. These depth cues are authored over the 2D dancer tracks. A skin can read the continuous heading or select one of eight directions, in 45-degree increments, from `pose.body.ribs.octant`. Use `pose.body.hips` for trousers, tail, or boots, and `nearSide` to decide which limbs to draw in front. [BodyMovement.swift](Sources/DancePet/Core/BodyMovement.swift)

## Skeletons and IK

Run `swift run DancePet --music --pet visor` and play music to see the white-suited procedural dancer. Use `--fake-bpm 120` for a silent practice beat. The preview GIF above is rendered from the same solver as the desktop pet.

[DanceScore.swift](Sources/DancePet/Core/DanceScore.swift) plans a landing for each step and retains the other foot’s stage position. Its beat clock adjusts toward incoming beats while the current step finishes. The selected move, energy and audio envelopes shape crossing steps, traveling steps, knee lifts, shuffles, pivots, glides and arm accents. Bass deepens the dip, kicks raise the stepping foot, and snares sharpen the hand accents.

[CharacterRig.swift](Sources/DancePet/Core/CharacterRig.swift) maps these normalized targets onto each character’s proportions. It fits the pelvis to reachable contacts, counter-rotates the chest, and solves each two-bone chain. Humanoid knees can swing toward the camera during a turn. The projected bones appear shorter while their spatial lengths stay fixed.

To add a skin, conform to `RiggedPet`, choose `.biped`, `.compact`, `.quadruped` or `.winged`, and implement `draw(in:pose:dance:)`. Draw limbs through their `start`, `joint`, and `tip` points. Draw body geometry with `pose.torso` and upper-body geometry with `pose.chest`. For a custom rig, declare sockets, rest endpoints, segment lengths, bend directions and gait sides. Feet with the same gait side step together. [Visor.swift](Sources/DancePet/Pets/Visor.swift) draws a pixel skin over the biped. [RigPets.swift](Sources/DancePet/Pets/RigPets.swift) adapts the score to paws and wings. Chomper uses the two-bone solver directly to bend its stalk from a fixed socket in its pot.

## Chomper’s garden

Leave Chomper in one spot for three minutes. A vine slides out a pot, tosses a seed, and grows a companion over 16 seconds. Chomper starts the next pot after two more minutes, growing up to four companions. Moving the window restarts the current planting cycle and carries the grown companions along. Progress counts while Chomper is active, even in silence, and resumes when you return. Right-click Chomper and choose **Preview a planting** to see the sequence immediately. The preview leaves your saved garden intact.

Other pets can opt into long-running behavior by implementing `makeRoutine()`. The view advances the routine independently of audio, tells it when the pet moves, and draws it in stage coordinates after the dance. [PlantGarden.swift](Sources/DancePet/Pets/PlantGarden.swift) includes the progression, persistence, and preview.

## Make your own pet

A pet is one Swift file in `Sources/DancePet/Pets/` with a class that draws one frame. The app calls it 60 times a second with a `DanceState` that says what the music is doing.

### 1. Copy the starter pet

```bash
cp Sources/DancePet/Pets/Boxy.swift Sources/DancePet/Pets/MyPet.swift
```

Rename the class and fill in the three names at the top:

```swift
final class MyPet: Pet {
    static let id = "mypet"              // lowercase, no spaces; used by --pet
    static let displayName = "My Pet"    // shown in the right-click menu
    static let author = "your-github-handle"

    init() {}

    func draw(in g: CGContext, dance d: DanceState) {
        // draw here
    }
}
```

### 2. Register it

Add one line at the end of the list in [`Sources/DancePet/Pets/PetRegistry.swift`](Sources/DancePet/Pets/PetRegistry.swift):

```swift
    static let all: [Pet.Type] = [
        Chomper.self,
        Boxy.self,
        MyPet.self,
    ]
```

### 3. Iterate

```bash
swift run DancePet --fake-bpm 120 --pet mypet
```

Edit, press Ctrl-C, run again. To see every pose at once without waiting for the right moment, render snapshots:

```bash
swift run DancePet --snapshot snapshots --pet mypet
open snapshots
```

That writes `mypet-asleep.png`, `-groove`, `-beat`, `-loud` and `-booped`.

### The canvas

- You draw into a **200 × 250 point** canvas with the origin at the **bottom-left** (y goes up). Keep the pet's feet near `y = 0` so it sits on the Dock.
- The canvas is cleared before every frame. Anything outside it is cut off, so leave room above the pet for jumps and particles.
- `g` is a normal Core Graphics `CGContext`. Anything Core Graphics can draw works. The pet's window is transparent, so don't fill the background.

### `DanceState`: what the music is doing

| Field | Range | What it's for |
|---|---|---|
| `time` | seconds | Animation clock. Use it instead of `Date()` so snapshots come out the same every time. |
| `level` | 0…1 | How loud the music is right now, smoothed. Mouth size, glow, wiggle amount. |
| `awake` | 0…1 | 1 while music plays; fades to 0 a few seconds after it stops. Blend between dancing and idle. |
| `audio` | normalized signals | Use `audio.vocal` for mouth movement, `audio.hiHat` for quick accents, or `audio.bass` for sway. |
| `move` | DanceMove | The currently selected choreography. |
| `isAsleep` | Bool | `awake < 0.35`. Show a sleeping pose. |
| `hop` | 0…1 | Jump curve: rises after each beat and lands on the next one. Already scaled by beat strength and `awake`. |
| `landing` | 0…1 | Spike right on the beat that dies away fast. Squash-and-stretch, impacts, flashes. |
| `side` | +1 / −1 | Flips on every beat. Lean, step, wave or look left and right. |
| `beatPhase` | 0…1 | Where we are between this beat and the next. |
| `sinceBeat` | seconds | Time since the last beat, for your own timing. |
| `beatInterval` | seconds | Estimated time between beats (0.5 = 120 BPM). |
| `beatStrength` | 0…1 | How hard the last beat hit. |
| `beatCount` | Int | Counts beats. `beatCount % 4 == 0` gives you the start of a bar. |
| `isBooped` / `sinceBoop` | Bool / seconds | Someone just clicked the pet. |

Two optional hooks run once per event, which is the place to spawn particles:

```swift
func beat(_ d: DanceState) { /* every beat */ }
func booped(_ d: DanceState) { /* every click */ }
```

Keep particles in an array on your class, remove the old ones in `draw`, and use `d.time` for their age. `Chomper` does this with music notes.

### Two drawing styles

**Vector:** draw with Core Graphics directly. `Draw.ellipse(...)` and `Draw.text(...)` are small helpers. See [`Boxy.swift`](Sources/DancePet/Pets/Boxy.swift).

**Pixel art:** build each frame on a `PixelCanvas`, a 40 × 50 grid of 5-point pixels, then call `render(in: g)`. It has `set`, `hline`, `ellipse` and `sprite`. Sprites are lists of strings, and each character maps to a color through a palette:

```swift
let leaf = ["...hgg",
            ".hggd.",
            "ggd..."]
cv.sprite(leaf, x: 22, top: 17, palette: ["g": 0x3fae4a, "h": 0x7bd36b, "d": 0x2a7a35])
```

Move things in whole pixels so the art stays crisp. See [`Chomper.swift`](Sources/DancePet/Pets/Chomper.swift).

### Tips

- Give the pet three looks: **asleep**, **grooving** and **booped**. Blend with `awake` so it wakes up and dozes off smoothly instead of snapping.
- Small amounts of motion read best. A 5–10° lean and a 30–50 point hop already look like dancing.
- Colors: `NSColor(hex: 0xe2683c)`.
- Real songs are messier than the fake metronome. Check your pet with `swift run DancePet --music` and some actual music before opening a PR.

## Opening a pull request

1. Make a branch: `git switch -c pet/mypet`.
2. Keep it to **one pet per PR**: your new file in `Pets/`, the one line in `PetRegistry.swift`, and a snapshot.
3. Add a picture for the README: `swift run DancePet --snapshot snapshots --pet mypet`, then copy `snapshots/mypet-groove.png` to `docs/pets/mypet.png` and add a column to the table at the top of this README.
4. Make sure `swift build` passes with no errors.
5. Open the PR and fill in the template.

**Original pets only:** no characters from games, shows or brands, even redrawn. Make something of your own.

Want to change the shared parts (the audio, the beat detection, `DanceState`, the window)? Open an issue first so we can talk it over. Every pet depends on them.

## Build the real app

When you want the pet running all the time instead of from a terminal:

```bash
scripts/build-app.sh --install
```

That builds `build/Dance Pet.app` and copies it to `/Applications`, where Spotlight finds it. The app opens in Claude activity mode. To launch the bundle in music mode, quit it and run `open -a "Dance Pet" --args --music`. Music mode requests Screen & System Audio Recording permission.

### If the permission prompt keeps coming back

The app is signed ad hoc (no Apple developer account), so macOS treats every rebuild as a brand-new app and forgets the old permission. After rebuilding, clear the old entries and allow it once more:

```bash
tccutil reset ScreenCapture dev.local.dancepet
```

## How it works

```
Sources/DancePet/
  main.swift            starts the app or runs --list / --snapshot
  App/                  window, right-click menu, command-line options, snapshots
  Audio/SystemAudio     captures system audio with ScreenCaptureKit
  Audio/AudioAnalyzer   measures frequency bands and estimates musical events
  Audio/FakeAudio       the --fake-bpm metronome
  Core/DanceEngine      turns beats into a smooth DanceState every frame
  Core/Pet              the Pet protocol and DanceState
  Core/Drawing          color, vector and PixelCanvas helpers
  Pets/                 one file per pet, plus PetRegistry
```

The dance engine combines beat timing with the audio estimates to choose choreography. Pets can use the same signals to animate individual features.
