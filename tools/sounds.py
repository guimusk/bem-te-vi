#!/usr/bin/env python3
"""Makes the five sounds that aren't the song, from scratch, without using any recording.

To replace the app's sounds and the site's:
    python3 tools/sounds.py /tmp
    for s in started passed failed pull merge; do
      afconvert -f caff -d LEI16 /tmp/$s.wav Resources/$s.caf
      afconvert -f WAVE -d LEI16@24000 /tmp/$s.wav site/public/sounds/$s.wav
    done
The bird moves along with each one: if you change when a note starts, change its pose in
Sources/BirdKit/Act.swift and site/public/sounds.js too.
"""

import array
import math
import random
import sys
import wave

import song

RATE = song.RATE
TURN = 2 * math.pi
PEAK = 0.60
# A run starts many times a day and asks for nothing: half as loud as the others.
QUIET = {"started": 0.5}


def silence(length):
    return [0.0] * int(length * RATE)


def whistle(out, at, length, power, pitch, overtones=(1, 0.14, 0.03), attack=0.022, fall=0.6, breath=0.03, shake=0.004, seed=3):
    """A bird's note: it follows the pitch curve and swells, with some breath in it."""
    rng, phase, air = random.Random(seed), 0.0, 0.0
    for i in range(int(length * RATE)):
        t = i / RATE
        rise, sink = min(1, t / attack), min(1, (length - t) / (length * fall))
        shape = math.sin(rise * math.pi / 2) ** 2 * math.sin(sink * math.pi / 2) ** 2
        phase += TURN * song.curve(pitch, t / length) * (1 + shake * math.sin(TURN * 24 * t)) / RATE
        air += 0.2 * (rng.uniform(-1, 1) - air)
        tone = sum(p * math.sin((k + 1) * phase + 0.5 * k) for k, p in enumerate(overtones))
        out[int(at * RATE) + i] += power * shape * (tone + breath * air)


def tap(out, at, power, body=((430, 1, 0.030), (905, 0.55, 0.018), (1720, 0.25, 0.010)), seed=9):
    """A knock on wood: each part of `body` is a pitch, how strong it is and how fast it dies."""
    rng, start = random.Random(seed), int(at * RATE)
    for i in range(int(0.16 * RATE)):
        t = i / RATE
        wood = sum(p * math.sin(TURN * f * t * (1 - 0.25 * t)) * math.exp(-t / d) for f, p, d in body)
        out[start + i] += power * min(1, t / 0.0012) * (wood + 0.35 * rng.uniform(-1, 1) * math.exp(-t / 0.0022))


def yard(dry, amount):
    """The same backyard as the song's, a little closer."""
    wet = [0.0] * len(dry)
    for wall in song.WALLS:
        size = int(wall * RATE)
        ring, soft = [0.0] * size, 0.0
        for i, value in enumerate(dry):
            back = ring[i % size]
            soft += 0.3 * (back - soft)
            ring[i % size] = value + 0.68 * soft
            wet[i] += back
    return [d + amount * w for d, w in zip(dry, wet)]


def felt(out, at, freq, power, decay):
    """A round, padded note: no click at the start and no edge on top."""
    for i in range(int(7 * decay * RATE)):
        t = i / RATE
        rise = math.sin(min(1, t / 0.010) * math.pi / 2) ** 2
        tones = ((1, 1, 1), (2, 0.10, 0.5), (3, 0.03, 0.3))
        tone = sum(p * math.exp(-t / (decay * d)) * math.sin(TURN * freq * k * t) for k, p, d in tones)
        out[int(at * RATE) + i] += power * rise * tone


def started():
    """Two small feet land on a roof tile, one and then the other."""
    out = silence(0.70)
    felt(out, 0, 415, 0.55, 0.045)
    felt(out, 0.095, 554, 0.70, 0.075)
    return yard(out, 0.05)


def passed():
    """The bird, happy: three notes going up."""
    out = silence(0.95)
    whistle(out, 0.02, 0.11, 0.6, [(0, 1250), (0.6, 1480), (1, 1440)])
    whistle(out, 0.15, 0.11, 0.7, [(0, 1480), (0.6, 1760), (1, 1720)])
    whistle(out, 0.28, 0.34, 1.0, [(0, 1760), (0.3, 2350), (1, 2217)], (1, 0.18, 0.04))
    return yard(out, 0.08)


def failed():
    """A twig snaps, and the note falls."""
    out = silence(0.95)
    tap(out, 0.02, 0.75, ((760, 1, 0.016), (1540, 0.7, 0.010), (2600, 0.4, 0.006)))
    tap(out, 0.065, 0.42, ((620, 1, 0.018), (1310, 0.6, 0.010)), 4)
    whistle(out, 0.15, 0.60, 0.62, [(0, 392), (0.25, 370), (1, 196)], (1, 0.42, 0.20, 0.07), 0.03, 0.7, 0.05, 0.010)
    return yard(out, 0.06)


def pull():
    """A woodpecker knocking at your door."""
    out = silence(0.85)
    for at, power in ((0.02, 0.80), (0.14, 0.90), (0.26, 1.0), (0.47, 0.55), (0.55, 0.42)):
        tap(out, at, power)
    # The bird turns its face before the first knock: Act.lead in Swift.
    return silence(0.14) + yard(out, 0.07)


def merge():
    """Two birds, each from its side, meet on the same note."""
    out = silence(1.05)
    whistle(out, 0.02, 0.62, 0.62, [(0, 1175), (0.18, 1190), (0.62, 1568), (1, 1568)], attack=0.03, seed=2)
    whistle(out, 0.02, 0.62, 0.62, [(0, 2093), (0.18, 2070), (0.62, 1568), (1, 1568)], attack=0.03, seed=8)
    whistle(out, 0.60, 0.28, 0.55, [(0, 1568), (0.3, 1590), (1, 1568)], (1, 0.3, 0.08), 0.03)
    return yard(out, 0.08)


# The A curve at 48 kHz: how much the ear cares about each pitch.
FEED = [0.2343017923, -0.4686035846, -0.2343017923, 0.9372071692, -0.2343017923, -0.4686035846, 0.2343017923]
BACK = [-4.113043409, 6.553121753, -4.990849294, 1.785737303, -0.2461905953, 0.01122425003]


def loudness(samples):
    """The loudest eighth of a second, as the ear hears it, so that no sound stands out from the song."""
    before, after, heard = [0.0] * 6, [0.0] * 6, []
    for value in samples:
        out = FEED[0] * value + sum(f * v for f, v in zip(FEED[1:], before)) - sum(b * v for b, v in zip(BACK, after))
        before, after = [value] + before[:5], [out] + after[:5]
        heard.append(out * out)
    size = RATE // 8
    total = most = sum(heard[:size])
    for i in range(size, len(heard)):
        total += heard[i] - heard[i - size]
        most = max(most, total)
    return math.sqrt(most / size)


def finish(samples, goal):
    fade = int(0.12 * RATE)
    for i in range(fade):
        samples[-1 - i] *= (i / fade) ** 2
    gain = min(goal / loudness(samples), PEAK / max(map(abs, samples)))
    samples = [v * gain for v in samples]
    while max(map(abs, samples[-480:])) < 2e-4:
        del samples[-480:]
    return samples


if __name__ == "__main__":
    goal = loudness(song.render())
    for make in (started, passed, failed, pull, merge):
        with wave.open(f"{sys.argv[1]}/{make.__name__}.wav", "wb") as f:
            f.setnchannels(1)
            f.setsampwidth(2)
            f.setframerate(RATE)
            f.writeframes(array.array("h", (round(v * 32767) for v in finish(make(), goal * QUIET.get(make.__name__, 1)))).tobytes())
