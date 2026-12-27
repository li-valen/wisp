#!/usr/bin/env python3
"""Writes Wisp's own cues: a soft rising pair when it starts to listen, a quieter falling pair when it stops, and the same note twice with a
higher one after it when it asks before a risky step."""
import math, pathlib, struct, wave

RATE = 48_000
OUT = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "Sounds"
# (start in seconds, frequency in Hz, loudness, decay in seconds)
CUES = {
    "listen": (0.30, [(0.000, 587.33, 0.30, 0.055), (0.062, 880.00, 0.34, 0.085)]),
    "heard": (0.26, [(0.000, 783.99, 0.20, 0.045), (0.055, 587.33, 0.20, 0.070)]),
    "ask": (0.46, [(0.000, 659.26, 0.26, 0.050), (0.110, 659.26, 0.26, 0.050), (0.220, 987.77, 0.30, 0.095)]),
}


def note(t, frequency, loudness, decay):
    if t < 0:
        return 0.0
    attack = min(1.0, t / 0.004)
    wood = math.sin(2 * math.pi * frequency * t) + 0.22 * math.sin(2 * math.pi * frequency * 3.93 * t) * math.exp(-t / 0.012)
    air = 0.10 * math.sin(2 * math.pi * frequency * 2 * t) * math.exp(-t / 0.05)
    return loudness * attack * math.exp(-t / decay) * (wood + air)


for name, (length, notes) in CUES.items():
    count = int(RATE * length)
    samples = [sum(note(i / RATE - s, f, a, d) for s, f, a, d in notes) * min(1.0, (count - i) / (RATE * 0.02)) for i in range(count)]
    OUT.mkdir(parents=True, exist_ok=True)
    with wave.open(str(OUT / f"{name}.wav"), "wb") as file:
        file.setnchannels(1); file.setsampwidth(2); file.setframerate(RATE)
        file.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767)) for s in samples))
    print(name, f"peak {max(map(abs, samples)):.2f}")
