#!/usr/bin/env python3
# ============================================================================
# gen_loop_audio.py -- the sounds the MVP core loop was missing
#
# Same convention as gen_combat_audio.py / gen_door_open_audio.py: sounds are
# GENERATED, pure math, stdlib only, deterministic (no randomness -- a fixed
# integer LCG seeds the noise, so two runs are byte-identical).
# Run:  python3 scripts/gen_loop_audio.py
#
# Outputs (committed):
#   game/audio/kill_land.wav      -- a body dying: the hit thud, then the body
#       falling away from the ear (~0.55 s). Fired at the body that died.
#   game/audio/level_up.wav       -- a rising four-note arpeggio (~0.85 s).
#   game/audio/loot_pickup.wav    -- two bright blips, the second higher
#       (~0.22 s): "you picked something up".
#   game/audio/quest_complete.wav -- a three-note rising chime with a soft tail
#       (~1.0 s): a chapter closed.
#   game/audio/ui_refuse.wav      -- a short low double buzz (~0.18 s): the
#       press was refused, and here is the why on the screen.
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


def attack_of(t, ms=0.002):
    return 1.0 if t >= ms else (t / ms)


def hit(dur, body_hz, body_decay, noise_amp, noise_decay, drop_hz=0.0):
    """A struck body that falls: a low tone whose pitch slides DOWN by
    `drop_hz` over the cue, plus a one-pole lowpassed noise transient. The
    slide is what makes a death read as falling and a hit as struck."""
    n = int(dur * SAMPLE_RATE)
    out = []
    rnd = lcg(0x5EED)
    lp = 0.0
    phase = 0.0
    for i in range(n):
        t = i / SAMPLE_RATE
        hz = body_hz - drop_hz * (t / dur)
        phase += 2.0 * math.pi * hz / SAMPLE_RATE
        s = math.sin(phase) * math.exp(-t / body_decay)
        s += 0.35 * math.sin(phase * 2.02) * math.exp(-t / (body_decay * 0.5))
        lp += 0.28 * (rnd() - lp)
        s += lp * noise_amp * math.exp(-t / noise_decay)
        out.append(s * attack_of(t))
    return out


def notes(dur, seq, decay, gap=0.0, tail=0.0):
    """A sequence of (start_s, hz, amp) tones. Each tone is a sine plus a soft
    second harmonic, with an exponential decay of its own -- the shape of every
    chime in this repo."""
    n = int(dur * SAMPLE_RATE)
    out = [0.0] * n
    for start, hz, amp in seq:
        i0 = int(start * SAMPLE_RATE)
        for i in range(i0, n):
            t = (i - i0) / SAMPLE_RATE
            local = math.exp(-t / decay)
            if local < 0.0005:
                break
            s = math.sin(2.0 * math.pi * hz * t) + 0.25 * math.sin(2.0 * math.pi * hz * 2.0 * t)
            out[i] += amp * s * local * attack_of(t, 0.006)
    if tail > 0.0:
        # A little room after the last note so the cue does not stop dead.
        extra = int(tail * SAMPLE_RATE)
        out.extend([0.0] * extra)
    return out


def blips(dur, seq, decay):
    """Short square-ish blips: a sine with a strong third harmonic and a fast
    decay -- reads as UI, not as a struck body."""
    n = int(dur * SAMPLE_RATE)
    out = [0.0] * n
    for start, hz, amp in seq:
        i0 = int(start * SAMPLE_RATE)
        for i in range(i0, n):
            t = (i - i0) / SAMPLE_RATE
            local = math.exp(-t / decay)
            if local < 0.0005:
                break
            s = math.sin(2.0 * math.pi * hz * t) + 0.4 * math.sin(2.0 * math.pi * hz * 3.0 * t)
            out[i] += amp * s * local * attack_of(t, 0.001)
    return out


def main():
    # A death: the hit voice (92 Hz) with the body falling to 44 Hz.
    write_wav("kill_land.wav", hit(
        dur=0.55, body_hz=92.0, body_decay=0.12,
        noise_amp=0.55, noise_decay=0.05, drop_hz=48.0))
    # A level: four rising notes (C5, E5, G5, C6).
    write_wav("level_up.wav", notes(
        dur=0.85, seq=[
            (0.00, 523.25, 0.55),
            (0.11, 659.25, 0.55),
            (0.22, 783.99, 0.55),
            (0.33, 1046.50, 0.75),
        ], decay=0.22, tail=0.18))
    # Loot: two bright blips, the second higher.
    write_wav("loot_pickup.wav", blips(
        dur=0.22, seq=[(0.00, 880.0, 0.6), (0.075, 1318.5, 0.7)], decay=0.055))
    # A closed chapter: three rising chimes with a longer tail.
    write_wav("quest_complete.wav", notes(
        dur=1.0, seq=[
            (0.00, 659.25, 0.5),
            (0.16, 830.61, 0.5),
            (0.32, 987.77, 0.7),
        ], decay=0.30, tail=0.25))
    # A refused press: a low double buzz, never a bright sound (a refusal is
    # not a reward).
    write_wav("ui_refuse.wav", blips(
        dur=0.18, seq=[(0.00, 196.0, 0.7), (0.075, 185.0, 0.6)], decay=0.045))


if __name__ == "__main__":
    main()
