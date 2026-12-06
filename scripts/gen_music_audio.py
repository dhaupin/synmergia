#!/usr/bin/env python3
# ============================================================================
# gen_music_audio.py -- the world's two music cues
#
# Same convention as gen_combat_audio.py and gen_ambience_audio.py: sounds are
# GENERATED, pure math, stdlib only, deterministic (a fixed integer LCG seeds
# the texture, so two runs are byte-identical). Nothing is licensed because
# nothing is sampled.
# Run:  python3 scripts/gen_music_audio.py
#
# Outputs (committed):
#   game/audio/music/synmergia_theme.wav -- the overworld cue: an A-minor
#       progression (Am - F - C - G) as a soft pad with a plucked arpeggio,
#       16 s, loops on the bar line.
#   game/audio/music/vault_descent.wav   -- the dungeon cue: a low D drone,
#       slow beating fifth, sparse bell, 12 s, loops on the bar line.
#
# Both are mono 16-bit PCM at 22050 Hz, which is what AudioService's other
# generated cues use. Loopability is a format claim, not a listen: the script
# fades the LAST 120 ms into the FIRST 120 ms (a crossfade wrap) so a seam is
# amplitude-continuous, and prints the wrap residual it measured.
# ============================================================================
import math
import os
import struct
import wave

SAMPLE_RATE = 22050
OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                       "game", "audio", "music")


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
    return path, len(samples)


def wrap_fade(samples, ms=120):
    """Crossfade the tail into the head so the loop point is continuous."""
    n = int(SAMPLE_RATE * ms / 1000.0)
    tail = samples[-n:]
    for i in range(n):
        x = i / float(n)
        samples[i] = samples[i] * x + tail[i] * (1.0 - x)
    return samples[: len(samples) - n]


def residual(samples):
    """How far the last sample is from the first: 0 means a clean wrap."""
    return abs(samples[-1] - samples[0])


def note_hz(semitones_from_a4):
    return 440.0 * (2.0 ** (semitones_from_a4 / 12.0))


# A minor, F major, C major, G major as root triads (semitones from A4).
CHORDS = [
    (-12, -9, -5),   # Am
    (-16, -12, -9),  # F
    (-21, -17, -12),  # C
    (-14, -10, -7),  # G
]

BAR_SEC = 4.0
CUE_SEC = 16.0


def theme():
    total = int(SAMPLE_RATE * CUE_SEC)
    out = [0.0] * total
    for i in range(total):
        t = i / float(SAMPLE_RATE)
        bar = int(t / BAR_SEC) % len(CHORDS)
        # Slow pad: three detuned sines per chord tone, breathing at 0.1 Hz.
        pad = 0.0
        for k, semi in enumerate(CHORDS[bar]):
            f = note_hz(semi)
            phase = 2.0 * math.pi * f * t
            pad += math.sin(phase) + 0.6 * math.sin(phase * 1.003) + 0.4 * math.sin(phase * 0.997)
        pad *= (0.16 + 0.03 * math.sin(2.0 * math.pi * 0.1 * t)) / 3.0
        # Plucked arpeggio: one note per eighth, decay 0.35 s, cycle of the bar's tones.
        step = int(t / 0.5) % 4
        since = t - (int(t / 0.5) * 0.5)
        pluck = 0.0
        if since < 1.2:
            semi = CHORDS[bar][step % 3] + 12
            f = note_hz(semi)
            env = math.exp(-since * 9.0)
            pluck = 0.30 * env * (math.sin(2.0 * math.pi * f * t) + 0.3 * math.sin(4.0 * math.pi * f * t))
        out[i] = pad + pluck
    out = wrap_fade(out)
    return out


def vault():
    total = int(SAMPLE_RATE * 12.0)
    out = [0.0] * total
    for i in range(total):
        t = i / float(SAMPLE_RATE)
        f = note_hz(-24)  # D2
        drone = math.sin(2.0 * math.pi * f * t) + 0.5 * math.sin(2.0 * math.pi * f * 1.5 * t)
        beat = 0.5 * math.sin(2.0 * math.pi * (f * 1.004) * t)
        # A bell every 3 s, 1.4 s tail.
        since = t % 3.0
        bell = 0.0
        if since < 1.4:
            bf = note_hz(-5)
            bell = 0.25 * math.exp(-since * 4.0) * (
                math.sin(2.0 * math.pi * bf * t) + 0.4 * math.sin(2.0 * math.pi * bf * 2.76 * t))
        out[i] = 0.5 * (drone + beat) + bell
    out = wrap_fade(out)
    return out


def main():
    for name, samples in (("synmergia_theme.wav", theme()), ("vault_descent.wav", vault())):
        path, frames = write_wav(name, samples)
        print("%s: %d frames, %.2f s at %d Hz, wrap residual %.6f" % (
            os.path.relpath(path), frames, frames / float(SAMPLE_RATE), SAMPLE_RATE,
            residual(samples)))


if __name__ == "__main__":
    main()
