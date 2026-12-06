#!/usr/bin/env python3
# ============================================================================
# gen_combat_audio.py -- the two sounds a landed blow makes
#
# Same convention as gen_door_open_audio.py: sounds are GENERATED, pure math,
# stdlib only, deterministic (no randomness -- a fixed integer LCG seeds the
# transient noise, so two runs are byte-identical).
# Run:  python3 scripts/gen_combat_audio.py
#
# Outputs (committed):
#   game/audio/hit_land.wav  -- a body taking a normal blow: dull low thud,
#       short noise transient, fast decay (~0.18 s).
#   game/audio/hit_crit.wav  -- a critical: the same body plus a bright
#       metallic ring on top, longer tail (~0.30 s).
#
# Format: 16-bit PCM mono WAV, 22050 Hz.
# ============================================================================
import math
import os
import struct
import wave

SAMPLE_RATE = 22050
OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "game", "audio")


def write_wav(name, samples):
    os.makedirs(OUT_DIR, exist_ok=True)
    path = os.path.join(OUT_DIR, name)
    peak = max(abs(s) for s in samples) or 1.0
    norm = 0.85 / peak
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SAMPLE_RATE)
        frames = bytearray()
        for s in samples:
            v = int(max(-1.0, min(1.0, s * norm)) * 32767)
            frames += struct.pack("<h", v)
        w.writeframes(bytes(frames))
    print("wrote %s (%.2fs, %d samples)" % (path, len(samples) / SAMPLE_RATE, len(samples)))


def lcg(seed):
    """A fixed integer LCG -- the noise is deterministic, not random."""
    state = seed & 0xFFFFFFFF

    def nxt():
        nonlocal state
        state = (1103515245 * state + 12345) & 0x7FFFFFFF
        return (state / 1073741823.5) - 1.0

    return nxt


def hit(dur, body_hz, body_decay, noise_amp, noise_decay, click_hz=0.0, click_amp=0.0,
        ring_hz=0.0, ring_amp=0.0, ring_decay=0.0):
    """A struck body: a decaying low tone + a filtered noise transient, plus an
    optional click and metallic ring. All envelopes are exponentials with a
    2 ms attack so nothing clicks at sample 0."""
    n = int(dur * SAMPLE_RATE)
    out = []
    rnd = lcg(0x5EED)
    lp = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        attack = 1.0 if t >= 0.002 else (t / 0.002)
        s = 0.0
        s += math.sin(2.0 * math.pi * body_hz * t) * math.exp(-t / body_decay) * 1.0
        # A little second harmonic so the thud has some wood in it.
        s += 0.35 * math.sin(2.0 * math.pi * body_hz * 2.02 * t) * math.exp(-t / (body_decay * 0.5))
        # Filtered noise: a one-pole lowpass turns white noise into a knock.
        lp += 0.28 * (rnd() - lp)
        s += lp * noise_amp * math.exp(-t / noise_decay)
        if click_amp > 0.0:
            s += click_amp * math.sin(2.0 * math.pi * click_hz * t) * math.exp(-t / 0.012)
        if ring_amp > 0.0:
            s += ring_amp * math.sin(2.0 * math.pi * ring_hz * t) * math.exp(-t / ring_decay)
        out.append(s * attack)
    return out


def main():
    write_wav("hit_land.wav", hit(
        dur=0.18, body_hz=92.0, body_decay=0.055,
        noise_amp=0.55, noise_decay=0.020))
    write_wav("hit_crit.wav", hit(
        dur=0.30, body_hz=104.0, body_decay=0.070,
        noise_amp=0.70, noise_decay=0.026,
        click_hz=1180.0, click_amp=0.45,
        ring_hz=742.0, ring_amp=0.30, ring_decay=0.130))


if __name__ == "__main__":
    main()
