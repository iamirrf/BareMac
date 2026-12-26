#!/usr/bin/env python3
"""Synthesises BareMac's interface sounds. Nothing is sampled, so nothing needs a licence.

    python3 Scripts/make-sounds.py Resources/Sounds

Every sound is a few soft, struck tones (like a felt mallet on glass): a short attack, sine
partials that fade at different speeds, a touch of stereo width and a short room. They are
quiet on purpose, and none lasts longer than about a second and a half.
"""
import sys, wave
from pathlib import Path
import numpy as np

RATE = 48_000


def tone(freq, length, start=0.0, level=1.0, decay=0.25, partials=((1, 1.0, 1.0), (2.76, 0.16, 0.45), (5.4, 0.05, 0.22)), attack=0.004, pan=0.0):
    """One struck note. Each partial is (ratio, level, how long it rings compared to the first)."""
    t = np.arange(int(RATE * length)) / RATE - start
    on = t >= 0
    t = np.where(on, t, 0)
    wave_ = sum(a * np.sin(2 * np.pi * freq * r * t) * np.exp(-t / (decay * d)) for r, a, d in partials)
    rise = 0.5 - 0.5 * np.cos(np.pi * np.clip(t / attack, 0, 1))
    mono = wave_ * rise * on * level
    return np.stack([mono * np.sqrt(0.5 * (1 - pan)), mono * np.sqrt(0.5 * (1 + pan))])


def tap(length, level, colour, decay, seed):
    """The soft knock at the front of a click: a very short breath of filtered noise."""
    rng = np.random.default_rng(seed)
    n = int(RATE * length)
    spectrum = np.fft.rfft(rng.normal(size=n))
    f = np.fft.rfftfreq(n, 1 / RATE)
    spectrum *= np.exp(-((np.log2(np.maximum(f, 1) / colour)) ** 2) / 0.9)
    noise = np.fft.irfft(spectrum, n)
    t = np.arange(n) / RATE
    noise *= np.exp(-t / decay) * np.clip(t / 0.0008, 0, 1)
    noise *= level / np.abs(noise).max()
    return np.stack([noise, noise])


def room(x, amount, size=0.09, seed=7):
    """A small, dark room, so notes don't stop dead."""
    rng = np.random.default_rng(seed)
    n = int(RATE * size * 4)
    t = np.arange(n) / RATE
    out = np.array(x)
    for channel in range(2):
        tail = rng.normal(size=n) * np.exp(-t / size) * np.clip(t / 0.006, 0, 1)
        tail = np.convolve(tail, np.hanning(24) / np.hanning(24).sum(), "same")
        tail /= np.sqrt((tail ** 2).sum())
        size_ = len(x[channel]) + n
        wet = np.fft.irfft(np.fft.rfft(x[channel], size_) * np.fft.rfft(tail, size_), size_)[: len(x[channel])]
        out[channel] += wet * amount
    return out


def save(folder, name, x, peak):
    x = x * (peak / np.abs(x).max())
    fade = int(RATE * 0.012)
    x[:, -fade:] *= 0.5 + 0.5 * np.cos(np.linspace(0, np.pi, fade))
    data = (np.clip(x, -1, 1).T * 32767).round().astype("<i2").tobytes()
    with wave.open(str(folder / f"{name}.wav"), "wb") as file:
        file.setnchannels(2); file.setsampwidth(2); file.setframerate(RATE)
        file.writeframes(data)
    print(f"{name:8} {x.shape[1] / RATE:.2f} s, peak {20 * np.log10(peak):.0f} dB")


C, D, E, G, A = 523.25, 587.33, 659.26, 783.99, 880.00
WARM = ((1, 1.0, 1.0), (2, 0.20, 0.6), (3.01, 0.07, 0.35), (5.4, 0.03, 0.15))

if __name__ == "__main__":
    folder = Path(sys.argv[1]); folder.mkdir(parents=True, exist_ok=True)
    # A press: mostly knock, a hint of pitch.
    save(folder, "tap", tap(0.09, 1.0, 1900, 0.006, 1) + tone(1180, 0.09, level=0.35, decay=0.012), 0.16)
    # Ticking a box goes up a little; unticking comes back down.
    save(folder, "on", tap(0.14, 0.5, 2600, 0.004, 2) + tone(1318, 0.14, level=0.5, decay=0.026) + tone(1760, 0.14, start=0.028, level=0.42, decay=0.030), 0.14)
    save(folder, "off", tap(0.14, 0.5, 1700, 0.004, 3) + tone(1174, 0.14, level=0.5, decay=0.024) + tone(880, 0.14, start=0.028, level=0.40, decay=0.028), 0.12)
    # A scan begins: two notes opening upwards.
    save(folder, "start", room(tone(C, 0.95, level=0.8, decay=0.22, partials=WARM, attack=0.012, pan=-0.25) + tone(G, 0.95, start=0.10, level=0.7, decay=0.26, partials=WARM, attack=0.012, pan=0.25), 0.30), 0.17)
    # Results are in: one clear glass note with its octave.
    save(folder, "ready", room(tone(A, 1.1, level=0.8, decay=0.30, attack=0.006) + tone(A * 2, 1.1, start=0.075, level=0.28, decay=0.24, attack=0.006, pan=0.3), 0.32), 0.17)
    # Cleaned: a rising major chord that settles.
    chord = [(C, 0.0, 0.75, -0.3), (E, 0.085, 0.70, -0.1), (G, 0.17, 0.70, 0.12), (C * 2, 0.275, 0.80, 0.3)]
    save(folder, "success", room(sum(tone(f, 1.6, start=s, level=l, decay=0.42, partials=WARM, attack=0.008, pan=p) for f, s, l, p in chord), 0.38), 0.22)
    # Put back: the same idea, returning home.
    back = [(G, 0.0, 0.7, 0.25), (E, 0.09, 0.65, 0.0), (C, 0.18, 0.8, -0.25)]
    save(folder, "undo", room(sum(tone(f, 1.0, start=s, level=l, decay=0.26, partials=WARM, attack=0.008, pan=p) for f, s, l, p in back), 0.30), 0.16)
