"""Build with: uv run --with numpy python scripts/motion/build.py DIRECTORY
Put each source video in DIRECTORY/<YouTube ID>.mp4. Requires macOS Vision and ffmpeg.
Only the compact, calibrated joint controls are shipped in the app.
"""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
FPS = 16
SAMPLES_PER_BEAT = 12


def extract(video, ref, tracker, folder):
    subprocess.run(["ffmpeg", "-loglevel", "error", "-ss", str(ref["start"]), "-i", str(video),
                    "-t", str(ref["duration"]), "-vf", f"fps={FPS},scale=-2:384", "-q:v", "3",
                    str(folder / "%04d.jpg")], check=True)
    return json.loads(subprocess.check_output([tracker, folder, str(ref["subjectX"])]))


def calibrate(name, ref, frames):
    # Channels use the original image aspect ratio. Distances therefore have the same
    # units on both axes. An observation with a missing joint remains missing until QC.
    p = np.full((len(frames), 12, 2), np.nan)
    for i, row in enumerate(frames):
        for j, joint in enumerate(row):
            if joint:
                p[i, j] = joint[:2]
    # Cropped lessons use the procedural score for lower-body controls.
    upper_only = ref.get("upperBodyOnly", False)
    required = [0, 1, 2, 3, 6, 7, 8, 9] if upper_only else list(range(12))
    valid = np.isfinite(p[:, required, 0])
    observed = valid.mean()
    if observed < 0.78:
        raise ValueError(f"{name}: only {observed:.0%} of required joints detected")
    indexes = np.arange(len(p))
    for j in range(12):
        ok = np.isfinite(p[:, j, 0])
        if not ok.any():
            p[:, j] = 0
            continue
        for axis in range(2):
            v = np.interp(indexes, indexes[ok], p[ok, j, axis])
            # Median rejects isolated flashes; short symmetric FIR preserves accent timing.
            pad = np.pad(v, 1, mode="edge")
            v = np.median(np.stack([pad[:-2], pad[1:-1], pad[2:]]), axis=0)
            p[:, j, axis] = np.convolve(np.pad(v, 1, mode="edge"), [.16, .68, .16], mode="valid")
    width = p[:, 6, 0]-p[:, 0, 0]
    if np.median(width) < 0:
        p[:, :, 0] *= -1
        width *= -1
    hips = (p[:, 3]+p[:, 9])/2
    chest = (p[:, 0]+p[:, 6])/2
    torso = np.percentile(np.linalg.norm(chest-hips, axis=1), 80)
    shoulders = max(torso*.45, np.percentile(abs(width), 90))
    channels = []
    for a in [0, 6]:
        upper = p[:, a+1]-p[:, a]
        hand = p[:, a+2]-p[:, a]
        scale = max(torso*.65, np.percentile(np.linalg.norm(upper, axis=1)
                    + np.linalg.norm(hand-upper, axis=1), 85))
        channels.extend((hand/scale).T)
        # Signed elbow displacement perpendicular to the shoulder-wrist line.
        normal = np.stack([-hand[:, 1], hand[:, 0]], axis=1)
        pole = (upper*normal).sum(axis=1) / (np.linalg.norm(hand, axis=1)*scale*.32 + .00001)
        channels.append(pole)
    lean = (chest[:, 0]-hips[:, 0])/torso
    shoulder_roll = (p[:, 6, 1]-p[:, 0, 1])/shoulders
    dip = (np.percentile(hips[:, 1], 85)-hips[:, 1])/torso
    feet = (p[:, 5, 0]+p[:, 11, 0])/2
    transfer = (hips[:, 0]-feet)/torso
    transfer -= np.median(transfer)
    channels.extend([lean, shoulder_roll, dip, transfer, width/shoulders])
    for ankle in [5, 11]:
        channels.append((p[:, ankle, 1]-np.percentile(p[:, ankle, 1], 10))/torso)
    for hip, knee, ankle in [(3,4,5),(9,10,11)]:
        leg = p[:, ankle]-p[:, hip]
        thigh = p[:, knee]-p[:, hip]
        scale = max(torso, np.percentile(np.linalg.norm(thigh,axis=1)+np.linalg.norm(leg-thigh,axis=1),85))
        channels.append(leg[:,0]/scale)
        channels.append((thigh[:,1]*leg[:,0]-thigh[:,0]*leg[:,1]) /
                        (np.linalg.norm(leg,axis=1)*scale*.32+.00001))
    features = np.clip(np.stack(channels, axis=1), -1, 1)
    if upper_only:
        features[:, [9, 11, 12, 13, 14, 15, 16]] = 0
    # Pick a contiguous rhythmic phrase with a small seam (pose AND velocity).
    # Prefer clean, active passages. Never join samples across a long tracking loss.
    beats = ref["beats"]
    best = None
    for size in range(max(12, int(beats*.30*FPS)), min(len(p)-2, int(beats*.95*FPS))+1):
        for start in range(len(p)-size-1):
            end = start+size
            coverage = valid[start:end+1]
            if coverage.mean() < .85 or any(np.convolve(~col, np.ones(6), "valid").max() >= 6
                                            for col in coverage.T):
                continue
            segment = features[start:end+1]
            if name == "runningMan":
                # One cycle must contain a pickup on each side and return on the same foot.
                knees = segment[:, 11] - segment[:, 12]
                if min(knees) > -0.22 or max(knees) < 0.22 or size < 26:
                    continue
            if name == "dougie" and segment[:, [1, 4]].max() < 0.22:
                continue  # Keep the head brush in the phrase.
            seam = np.mean(abs(segment[0]-segment[-1]))
            speed_gap = np.mean(abs((segment[1]-segment[0])-(segment[-1]-segment[-2])))
            activity = np.std(segment, axis=0).mean()
            if name != "shimmy" and activity < 0.045:
                continue  # A held explanation can have excellent tracking and a perfect seam.
            if name == "shimmy" and np.ptp(segment[:, 7]) < 0.27:
                continue
            cost = seam + .3*speed_gap - .32*activity + (1-coverage.mean())*.5
            # The axel is a one-shot preparation and landing, so retain the actual turn.
            if name == "brightSpin" and not (start < 10 and end > 39):
                continue
            if best is None or cost < best[0]:
                best = cost, start, end
    if best is None:
        raise ValueError(f"{name}: no uninterrupted usable phrase")
    _, first, end = best
    # Put the tall left-leg pickup near the first offbeat of alternating footwork.
    phase = 0
    if name in {"runningMan", "grapevine", "hatShuffle", "kickBounce", "stepTouch"}:
        diff = features[first:end, 11]-features[first:end, 12]
        phase = int(diff.argmax() - (end-first)/beats*.5)
    if name == "daBlocBoy":
        # Place the first rear heel tuck at the top of the hop. This passage
        # contains three shots from the same foot before returning to the seam.
        one_beat = max(1, round((end-first)/beats))
        phase = int(features[first:first+one_beat, 11].argmax() - 0.12*one_beat)
    positions = (np.arange(beats*SAMPLES_PER_BEAT)/(beats*SAMPLES_PER_BEAT)*(end-first)+phase) % (end-first)
    if name == "worm":
        # A prone dancer's ankle lift and trunk angle cannot be recovered from
        # a standing weight transfer. Preserve the relative timing of all three peaks.
        levels = np.column_stack((chest[:, 1], hips[:, 1], (p[:, 5, 1]+p[:, 11, 1])/2))
        low, high = np.percentile(levels[first:end], [5, 95], axis=0)
        features = np.column_stack((features, np.clip((levels-low)/np.maximum(high-low, .001), 0, 1)))
    cycle = features[first:end]
    # A short overlap removes positional discontinuities on asymmetric holds or exits.
    blend = min(3, len(cycle)//8)
    cycle = cycle.copy()
    for k in range(blend):
        cycle[-blend+k] += (cycle[0]-features[end])*(k+1)/(blend+1)
    loop = np.vstack([cycle,cycle[0]])
    sampled = np.stack([np.interp(positions, np.arange(len(loop)), col) for col in loop.T], axis=1)
    report = (ref["start"]+first/FPS,ref["start"]+end/FPS,valid[first:end].mean(),len(frames))
    return {"beats": beats, "samples": np.rint(np.clip(sampled,-1,1)*1000).astype(int).tolist()}, report


def main():
    cache = Path(sys.argv[1]).resolve()
    refs = json.loads((HERE/"references.json").read_text())
    library = {}
    audit = ["# Dancer tracking audit", "", "Source times are seconds. Coverage is the share of required joint observations above the Vision threshold in the selected passage, before filling short gaps. The disco, shimmy, chest-hit and sprinkler shots crop the feet, so their coverage uses upper-body joints. Beat counts are retiming choices for the app.", "",
             "| Move | Reference action and footage | Source window | Beats | Coverage |", "|---|---|---:|---:|---:|"]
    with tempfile.TemporaryDirectory() as tmp:
        tracker = Path(tmp)/"track"
        subprocess.run(["swiftc","-O",HERE/"track.swift","-o",tracker], check=True)
        for name,ref in refs.items():
            folder = Path(tmp)/name
            folder.mkdir()
            frames = extract(cache/(ref["video"]+".mp4"),ref,tracker,folder)
            library[name], (a,b,coverage,_) = calibrate(name,ref,frames)
            url = f'https://www.youtube.com/watch?v={ref["video"]}&t={int(a)}s'
            library[name]["sourceURL"] = url
            audit.append(f'| {name} | [{ref["action"]}]({url}) | {a:.2f}–{b:.2f} | {ref["beats"]} | {coverage:.1%} |')
    (ROOT/"Sources/DancePet/Resources/motion.json").write_text(json.dumps(library,separators=(",",":"))+"\n")
    (ROOT/"docs/motion-tracking.md").write_text("\n".join(audit)+"\n")


if __name__ == "__main__":
    main()
