#!/usr/bin/env python3
"""From a simulator screen recording: when did the screen first change, and when did it
settle for good? Prints METRIC lines and saves the frames at those moments as evidence."""
import subprocess, sys
from pathlib import Path

video, out = sys.argv[1], Path(sys.argv[2])
FPS, W = 60, 96
CHANGE = 6.0   # mean abs difference (0-255) that counts as "the screen changed"
STILL = 2.0    # below this, a frame counts as the same as the final one

probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                        "stream=width,height", "-of", "csv=p=0", video], capture_output=True, text=True)
w, h = map(int, probe.stdout.strip().split(",")[:2])
H = round(h * W / w)
raw = subprocess.run(["ffmpeg", "-v", "error", "-i", video, "-vf", f"fps={FPS},scale={W}:{H}",
                      "-f", "rawvideo", "-pix_fmt", "gray", "-"], capture_output=True).stdout
size = W * H
frames = [raw[i:i + size] for i in range(0, len(raw) - size + 1, size)]
if len(frames) < FPS:
    sys.exit("video too short")

def diff(a, b):
    return sum(abs(x - y) for x, y in zip(a, b)) / size

first = next((i for i, f in enumerate(frames) if diff(f, frames[0]) > CHANGE), None)
if first is None:
    sys.exit("the screen never changed")
final = frames[-1]
settled = first
for i in range(len(frames) - 1, first - 1, -1):
    if diff(frames[i], final) >= STILL:
        settled = i + 1
        break
ms = (settled - first) * 1000 / FPS
print(f"METRIC splash_ms={ms:.0f}")
print(f"first change at {first / FPS:.3f}s, settled at {settled / FPS:.3f}s of the recording "
      f"({len(frames)} frames at {FPS} fps)")
for label, t in (("1-first-change", first), ("2-mid", (first + settled) // 2), ("3-settled", settled)):
    png = out / f"frame-{label}.png"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", f"{t / FPS:.3f}", "-i", video,
                    "-frames:v", "1", "-vf", "scale=400:-1", str(png)])
    print(f"EVIDENCE: {png}")
