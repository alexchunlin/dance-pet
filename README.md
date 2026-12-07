# Dance Pet

A little creature that sits on your Mac desktop and dances to whatever your computer is playing: Spotify, YouTube Music, a game, anything. It hears the audio before it goes to your speakers or Bluetooth headphones, so there's nothing to set up.

Everyone can add their own pet. Pick one from the right-click menu.

| Chomper | Blobby | Boxy |
|:-:|:-:|:-:|
| <img src="docs/pets/chomper.png" width="140"> | <img src="docs/pets/blobby.png" width="140"> | <img src="docs/pets/boxy.png" width="140"> |
| `chomper` by alexchunlin | `blobby` by alexchunlin | `boxy` by alexchunlin (starter template) |

## What you need

- A Mac on macOS 14 or newer
- Swift 5.9 or newer: install Xcode, or just the command line tools with `xcode-select --install`

## Run it

```bash
git clone git@github.com:alexchunlin/dance-pet.git
cd dance-pet
swift run DancePet --fake-bpm 120
```

The first build takes about a minute; after that, rebuilds take a few seconds. `--fake-bpm` makes the pet dance to a fake metronome, so it needs no permissions and no music playing. It's the mode you'll use most while making a pet.

To dance to real music, drop the flag:

```bash
swift run DancePet
```

macOS will ask to let **your terminal app** (Terminal, iTerm, VS Code…) record the screen and system audio. That's how the pet hears your music; it never records the screen. Allow it, then quit and reopen the terminal, because macOS only applies the permission after a restart.

Using the pet:
- **Drag** it anywhere. It remembers where you leave it.
- **Click** it to boop it.
- **Right-click** to switch pets, change the size, or quit. There's no Dock icon.
- Press **Ctrl-C** in the terminal to stop a dev run.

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
        Blobby.self,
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

Keep particles in an array on your class, remove the old ones in `draw`, and use `d.time` for their age. `Chomper` and `Blobby` both do this with music notes.

### Two drawing styles

**Vector:** draw with Core Graphics directly. `Draw.ellipse(...)` and `Draw.text(...)` are small helpers. See [`Blobby.swift`](Sources/DancePet/Pets/Blobby.swift) and [`Boxy.swift`](Sources/DancePet/Pets/Boxy.swift).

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
- Real songs are messier than the fake metronome. Check your pet with `swift run DancePet` and some actual music before opening a PR.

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

That builds `build/Dance Pet.app` and copies it to `/Applications`, where Spotlight finds it. The app asks for Screen & System Audio Recording permission for itself the first time it runs, then restarts on its own once you allow it.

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
  Audio/SystemAudio     captures system audio with ScreenCaptureKit and finds beats in the bass
  Audio/FakeAudio       the --fake-bpm metronome
  Core/DanceEngine      turns beats into a smooth DanceState every frame
  Core/Pet              the Pet protocol and DanceState
  Core/Drawing          color, vector and PixelCanvas helpers
  Pets/                 one file per pet, plus PetRegistry
```

The beat detector is deliberately simple: it low-passes the audio at about 150 Hz and calls it a beat when the bass jumps well above its recent average. Songs with little bass still get a gentle groove from the loudness alone.
