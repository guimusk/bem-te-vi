#!/usr/bin/env python3
"""Makes the bird's song from scratch, without using any recording.

To replace the app's sound:
    python3 tools/song.py /tmp/song.wav && afconvert -f caff -d LEI16 /tmp/song.wav Resources/bem-te-vi.caf
If you change the start of a note, change `Performance.notes` in Sources/BirdKit/Pose.swift too.
The lengths there are a little shorter: they count only the audible part, without the fading end.
"""

import array
import math
import random
import sys
import wave

RATE = 48_000
LENGTH = 1.50  # the song and what is left of the echo
LEAD = 0.52  # silence while the bird turns its face: Performance.sing in Swift
PEAK = 0.17  # a discreet notification: loud enough to hear, not to startle
# name, start, length, power, pitch curve in Hz (fraction of the time, pitch), brightness
SYLLABLES = [
    ("bem", 0.02, 0.19, 0.78, [(0, 1380), (0.40, 1760), (1, 1520)], 0.16),
    ("te", 0.25, 0.12, 0.62, [(0, 1540), (0.45, 1800), (1, 1600)], 0.12),
    ("vi", 0.40, 0.46, 1.00, [(0, 1560), (0.28, 2220), (0.50, 2100), (1, 1360)], 0.24),
]
# The walls of a backyard: the delay of each one, in seconds.
WALLS = [0.0297, 0.0371, 0.0411, 0.0437]


def curve(points, x):
    """Goes through the points without corners."""
    for (x0, y0), (x1, y1) in zip(points, points[1:]):
        if x <= x1:
            k = (x - x0) / (x1 - x0)
            return y0 + (y1 - y0) * (k * k * (3 - 2 * k))
    return points[-1][1]


def swell(t, length):
    """The note rises and dies slowly: that is what keeps it from startling."""
    attack, release = min(1, t / 0.028), min(1, (length - t) / (length * 0.62))
    return math.sin(attack * math.pi / 2) ** 2 * math.sin(release * math.pi / 2) ** 2


def notes():
    rng = random.Random(7)
    out = [0.0] * int(RATE * LENGTH)
    for _, start, length, power, pitch, bright in SYLLABLES:
        phase, breath = 0.0, 0.0
        for i in range(int(length * RATE)):
            t = i / RATE
            shape = swell(t, length)
            tremble = 1 + 0.004 * math.sin(2 * math.pi * 26 * t)
            phase += 2 * math.pi * curve(pitch, t / length) * tremble / RATE
            # Almost a whistle. The overtones only appear mid-note, when the beak opens.
            tone = math.sin(phase)
            tone += bright * shape * math.sin(2 * phase + 0.6)
            tone += 0.18 * bright * shape * math.sin(3 * phase + 1.1)
            breath += 0.25 * (rng.uniform(-1, 1) - breath)
            out[int(start * RATE) + i] += power * shape * (tone + 0.035 * breath)
    return out


def yard(dry):
    """A short, soft echo, so the song comes from outside and not from inside the computer."""
    wet = [0.0] * len(dry)
    for wall in WALLS:
        size = int(wall * RATE)
        ring, soft = [0.0] * size, 0.0
        for i, value in enumerate(dry):
            back = ring[i % size]
            soft += 0.30 * (back - soft)
            ring[i % size] = value + 0.70 * soft
            wet[i] += back
    return [d + 0.075 * w for d, w in zip(dry, wet)]


def render():
    out = yard(notes())
    fade = int(0.25 * RATE)
    for i in range(fade):
        out[-1 - i] *= (i / fade) ** 2
    top = max(map(abs, out))
    return [0.0] * int(LEAD * RATE) + [v / top * PEAK for v in out]


if __name__ == "__main__":
    with wave.open(sys.argv[1], "wb") as f:
        f.setnchannels(1)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(array.array("h", (round(v * 32767) for v in render())).tobytes())
