#!/usr/bin/env python3
"""Makes tick.wav, the soft sound you hear when you tick off a habit or a task.

It's three layers, the same as in the design mockup:
  - a short sine "drop" that rises quickly from 480 to 1100 Hz, which reads
    as a pop rather than a beep,
  - 15 ms of filtered noise at the start, so it feels like a physical click,
  - a faint two-note bell glint just after.

Both apps ship the file this writes:
  python3 tool/make_tick_sound.py apps/apple/App/Resources/tick.wav
  python3 tool/make_tick_sound.py apps/client/assets/sounds/tick.wav
"""

import math
import random
import struct
import sys
import wave

RATE = 44100
LENGTH = 0.5  # seconds


def envelope(t, start, peak, attack, decay):
    """Exponential rise to `peak` over `attack`, then down to silence by `decay`."""
    t -= start
    if t < 0 or t > decay:
        return 0.0
    floor = 0.0001
    if t < attack:
        return floor * (peak / floor) ** (t / attack)
    return peak * (floor / peak) ** ((t - attack) / (decay - attack))


def bandpass(samples, centre, q):
    """A simple two-pole band-pass filter (RBJ cookbook)."""
    w0 = 2 * math.pi * centre / RATE
    alpha = math.sin(w0) / (2 * q)
    b0, b2 = alpha, -alpha
    a0, a1, a2 = 1 + alpha, -2 * math.cos(w0), 1 - alpha
    out, x1, x2, y1, y2 = [], 0.0, 0.0, 0.0, 0.0
    for x in samples:
        y = (b0 * x + b2 * x2 - a1 * y1 - a2 * y2) / a0
        out.append(y)
        x2, x1, y2, y1 = x1, x, y1, y
    return out


def main(path):
    random.seed(7)  # the same click every time the file is made
    n = int(RATE * LENGTH)
    out = [0.0] * n

    # The drop: frequency rises exponentially over 40 ms.
    phase = 0.0
    for i in range(n):
        t = i / RATE
        f = 480 * (1100 / 480) ** min(t / 0.04, 1)
        phase += 2 * math.pi * f / RATE
        out[i] += math.sin(phase) * envelope(t, 0, 0.3, 0.005, 0.1)

    # The click.
    clicks = int(RATE * 0.015)
    noise = [(random.random() * 2 - 1) * (1 - i / clicks) ** 3 for i in range(clicks)]
    for i, v in enumerate(bandpass(noise, 3200, 1.4)):
        out[i] += v * 0.22

    # The glint.
    for freq, peak in ((2093, 0.03), (3136, 0.016)):
        for i in range(n):
            t = i / RATE
            out[i] += math.sin(2 * math.pi * freq * t) * envelope(t, 0.035, peak, 0.004, 0.38)

    top = max(abs(v) for v in out)
    scale = 0.7 / top
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(v * scale * 32767)) for v in out))


if __name__ == "__main__":
    main(sys.argv[1])
