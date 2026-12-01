#!/usr/bin/env python3
"""Generates every sound of the app (music stems, jingle and sound effects) from code.

Nothing here is sampled or recorded: each sound is built from sine, saw, square and noise
oscillators, envelopes and filters, with a fixed random seed, so running the script again
rebuilds the same files bit for bit. The output is original material owned by the project.

    python3 tools/audio/generate_audio.py            # writes app/audio/**.wav and bank.json

Direction "Rebuliço": Saturday-afternoon TV game show pop, 124 BPM, F major (tension in D minor),
present mids for phone speakers, no vocals. Music is a set of loop-aligned stems (pre-start,
base, tension, climax) that the offline mixer and the live preview layer by match phase.

Requires Python 3.9+ and numpy.
"""

from __future__ import annotations

import json
import os
import struct
import sys

import numpy as np

SR = 48_000
BPM = 124
BEAT = 23_226             # samples per beat (48000 * 60 / 124 = 23225.8, rounded: 123.999 BPM)
BAR = BEAT * 4
STEP = BEAT // 4          # 16th note (5806 samples; the 2-sample remainder per beat goes to the
                          # last 16th so every beat starts exactly on its grid line)

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "app", "audio")

rng = np.random.default_rng(124)


# ---------------------------------------------------------------- helpers
def t_axis(n: int) -> np.ndarray:
    return np.arange(n) / SR


def secs(s: float) -> int:
    return int(round(s * SR))


def midi_hz(m: float) -> float:
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


NOTE = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6,
        "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}


def n(name: str) -> int:
    """'F3' -> MIDI number."""
    pitch, octave = name[:-1], int(name[-1])
    return 12 * (octave + 1) + NOTE[pitch]


def phase_of(freq) -> np.ndarray:
    """Phase (in cycles) of an oscillator whose frequency may change per sample."""
    f = np.broadcast_to(np.asarray(freq, dtype=np.float64), np.shape(freq) or (1,))
    return np.cumsum(f) / SR


def sine(freq, length: int | None = None) -> np.ndarray:
    if np.isscalar(freq):
        return np.sin(2 * np.pi * freq * t_axis(length))
    return np.sin(2 * np.pi * phase_of(freq))


def saw(freq, length: int | None = None) -> np.ndarray:
    ph = freq * t_axis(length) if np.isscalar(freq) else phase_of(freq)
    return 2.0 * (ph - np.floor(ph + 0.5))


def square(freq, length: int | None = None, duty: float = 0.5) -> np.ndarray:
    ph = freq * t_axis(length) if np.isscalar(freq) else phase_of(freq)
    return np.where((ph % 1.0) < duty, 1.0, -1.0)


def noise(length: int) -> np.ndarray:
    return rng.uniform(-1.0, 1.0, length)


def env_exp(length: int, decay_s: float) -> np.ndarray:
    return np.exp(-t_axis(length) / max(decay_s, 1e-4))


def env_adsr(length: int, a: float, d: float, s: float, r: float) -> np.ndarray:
    """Attack/decay/sustain level/release, with the release at the end of `length`."""
    e = np.full(length, s)
    na, nd, nr = secs(a), secs(d), min(secs(r), length)
    na = min(na, length)
    e[:na] = np.linspace(0, 1, na, endpoint=False) if na else e[:na]
    nd = min(nd, length - na)
    if nd > 0:
        e[na:na + nd] = np.linspace(1, s, nd, endpoint=False)
    if nr > 0:
        e[length - nr:] *= np.linspace(1, 0, nr)
    return e


def fade_edges(x: np.ndarray, fin: float = 0.002, fout: float = 0.01) -> np.ndarray:
    a, b = min(secs(fin), len(x)), min(secs(fout), len(x))
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def spectral(x: np.ndarray, response) -> np.ndarray:
    """Zero-phase filter in the frequency domain; `response(freqs)` returns the gain per bin."""
    pad = 1 << int(np.ceil(np.log2(len(x) + 4096)))
    spec = np.fft.rfft(x, pad)
    f = np.fft.rfftfreq(pad, 1.0 / SR)
    return np.fft.irfft(spec * response(f), pad)[: len(x)]


def lowpass(x, fc, order=2):
    return spectral(x, lambda f: 1.0 / np.sqrt(1.0 + (f / fc) ** (2 * order)))


def highpass(x, fc, order=2):
    return spectral(x, lambda f: 1.0 / np.sqrt(1.0 + (fc / np.maximum(f, 1e-3)) ** (2 * order)))


def bandpass(x, lo, hi, order=2):
    return highpass(lowpass(x, hi, order), lo, order)


def peak(x, fc, q, gain_db):
    g = 10 ** (gain_db / 20.0)
    return spectral(x, lambda f: 1.0 + (g - 1.0) * np.exp(-0.5 * ((f - fc) / (fc / q)) ** 2))


def sweep_filter(x: np.ndarray, cutoff: np.ndarray, kind: str = "low", block: int = 512, width: float = 1.0) -> np.ndarray:
    """Time-varying filter: overlap-add of Hann-windowed blocks, each filtered at its own cutoff."""
    hop = block // 2
    pad = block * 4
    out = np.zeros(len(x) + block)
    win = np.hanning(block + 1)[:-1]
    f = np.fft.rfftfreq(pad, 1.0 / SR)
    for start in range(0, len(x), hop):
        seg = x[start:start + block]
        if len(seg) < block:
            seg = np.pad(seg, (0, block - len(seg)))
        fc = cutoff[min(start + hop, len(cutoff) - 1)]
        if kind == "low":
            h = 1.0 / np.sqrt(1.0 + (f / fc) ** 4)
        else:  # band around fc
            h = np.exp(-0.5 * (np.log2(np.maximum(f, 1.0) / fc) / (0.5 * width)) ** 2)
        y = np.fft.irfft(np.fft.rfft(seg * win, pad) * h, pad)
        end = min(start + pad, len(out))
        out[start:end] += y[: end - start]
    return out[: len(x)]


def soft_clip(x, drive=1.0):
    return np.tanh(x * drive) / np.tanh(drive)


def normalize(x: np.ndarray, peak_db: float = -1.0) -> np.ndarray:
    m = np.max(np.abs(x))
    return x if m == 0 else x * (10 ** (peak_db / 20.0) / m)


def mix_at(dst: np.ndarray, src: np.ndarray, at: int, gain: float = 1.0, wrap: bool = False) -> None:
    """Adds src into dst starting at sample `at`. With wrap, whatever runs past the end of dst
    is folded back to its start (seamless loops)."""
    if src.ndim == 1 and dst.ndim == 2:
        src = np.stack([src, src], axis=1)
    end = at + len(src)
    if end <= len(dst):
        dst[at:end] += src * gain
        return
    head = len(dst) - at
    if head > 0:
        dst[at:] += src[:head] * gain
    if wrap:
        rest = src[max(head, 0):]
        while len(rest):
            k = min(len(rest), len(dst))
            dst[:k] += rest[:k] * gain
            rest = rest[k:]


def pan(mono: np.ndarray, p: float) -> np.ndarray:
    """Equal-power pan, p in -1..1."""
    a = (p + 1) * np.pi / 4
    return np.stack([mono * np.cos(a), mono * np.sin(a)], axis=1)


def step_at(bar: int, sixteenth: int) -> int:
    beat, sub = divmod(sixteenth, 4)
    return bar * BAR + beat * BEAT + sub * STEP


def write_wav(path: str, data: np.ndarray) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = np.clip(data, -1.0, 1.0)
    ch = 1 if data.ndim == 1 else data.shape[1]
    pcm = np.round(data * 32767.0).astype("<i2").tobytes()
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 36 + len(pcm)) + b"WAVE")
        f.write(b"fmt " + struct.pack("<IHHIIHH", 16, 1, ch, SR, SR * ch * 2, ch * 2, 16))
        f.write(b"data" + struct.pack("<I", len(pcm)) + pcm)


# ---------------------------------------------------------------- drum and instrument voices
def kick(level=1.0) -> np.ndarray:
    L = secs(0.32)
    t = t_axis(L)
    f = 52 + 120 * np.exp(-t / 0.035)
    body = sine(f) * env_exp(L, 0.13)
    click = highpass(noise(L), 2500) * env_exp(L, 0.004) * 0.35
    # Second harmonic + gentle saturation so the kick still reads on a phone speaker (>150 Hz).
    x = soft_clip((body + 0.25 * sine(2 * f) * env_exp(L, 0.06) + click) * 1.4, 1.6)
    return fade_edges(x * level)


def clap(level=1.0) -> np.ndarray:
    L = secs(0.28)
    e = np.zeros(L)
    for k, off in enumerate([0.0, 0.011, 0.022]):
        s = secs(off)
        e[s:] += env_exp(L - s, 0.006) * (0.8 if k < 2 else 1.0)
    e += 0.6 * np.concatenate([np.zeros(secs(0.022)), env_exp(L - secs(0.022), 0.07)])
    x = bandpass(noise(L), 900, 3200) * e
    return fade_edges(normalize(x, -2) * level)


def hat(open_=False, level=1.0) -> np.ndarray:
    L = secs(0.22 if open_ else 0.06)
    x = highpass(noise(L), 7000, 3) * env_exp(L, 0.07 if open_ else 0.016)
    # metallic shimmer
    x += 0.15 * sum(square(fr, L) for fr in (5400, 7980, 10230)) * env_exp(L, 0.02)
    return fade_edges(normalize(x, -3) * level)


def agogo(high: bool, level=1.0) -> np.ndarray:
    L = secs(0.25)
    f0 = midi_hz(n("C6") if high else n("G5"))
    x = sum(a * sine(f0 * r, L) * env_exp(L, d) for r, a, d in ((1, 1, 0.12), (2.76, 0.35, 0.05), (5.4, 0.15, 0.025)))
    return fade_edges(normalize(x, -2) * level)


def bass_note(midi: float, length: int, glide_from: float | None = None) -> np.ndarray:
    f = np.full(length, midi_hz(midi))
    if glide_from is not None:
        g = min(secs(0.05), length)
        f[:g] = np.linspace(midi_hz(glide_from), midi_hz(midi), g)
    x = 0.6 * saw(f * 0.997) + 0.6 * saw(f * 1.003) + 0.4 * square(f / 2)
    cut = 400 + 1600 * env_exp(length, 0.06)
    x = sweep_filter(x, cut, "low")
    x = soft_clip(x * 1.2, 1.5) * env_adsr(length, 0.003, 0.08, 0.7, 0.02)
    return x


def pluck(midi: float, length: int, bright=1.0) -> np.ndarray:
    f = midi_hz(midi)
    x = saw(f, length) + 0.5 * square(f * 2, length, 0.3)
    x = sweep_filter(x, 500 + 5000 * bright * env_exp(length, 0.05), "low")
    return x * env_exp(length, 0.16) * env_adsr(length, 0.002, 0.0, 1.0, 0.02)


def brass(midis, length: int, swell=0.04) -> np.ndarray:
    x = np.zeros(length)
    for m in midis:
        f = midi_hz(m)
        vib = 1 + 0.004 * np.sin(2 * np.pi * 5.5 * t_axis(length))
        for det in (0.995, 1.0, 1.006):
            x += saw(f * det * vib)
    cut = 600 + 2600 * (1 - np.exp(-t_axis(length) / swell)) * env_exp(length, 0.5)
    x = sweep_filter(x / (3 * len(midis)), cut, "low")
    return soft_clip(x * 1.5, 1.3) * env_adsr(length, 0.012, 0.08, 0.75, 0.04)


def pad_chord(midis, length: int) -> np.ndarray:
    x = np.zeros(length)
    for m in midis:
        f = midi_hz(m)
        for det in (0.993, 1.0, 1.008):
            x += saw(f * det, length)
    x = lowpass(x / (3 * len(midis)), 1400, 2)
    return x * env_adsr(length, 0.25, 0.3, 0.8, 0.35)


def lead(midi: float, length: int) -> np.ndarray:
    t = t_axis(length)
    vib = 1 + 0.008 * np.sin(2 * np.pi * 6 * t) * np.clip((t - 0.12) / 0.1, 0, 1)
    f = midi_hz(midi) * vib
    x = square(f, duty=0.35) * 0.6 + saw(f * 1.004) * 0.4
    x = lowpass(x, 3500, 2)
    return x * env_adsr(length, 0.008, 0.1, 0.8, 0.05)


def riser(length: int) -> np.ndarray:
    t = t_axis(length)
    cut = 300 * (12000 / 300) ** (t / t[-1])
    x = sweep_filter(noise(length), cut, "band", width=1.2)
    x += 0.25 * saw(200 * (8 ** (t / t[-1])))
    return x * np.linspace(0.05, 1, length) ** 2


# Chords for the 8-bar loop: F - Dm - Bb - C (I vi IV V), twice. Roots for the bass.
CHORDS = [
    ("F2", ["F3", "A3", "C4"]), ("D2", ["D3", "F3", "A3"]),
    ("Bb1", ["Bb2", "D3", "F3"]), ("C2", ["C3", "E3", "G3"]),
] * 2


# ---------------------------------------------------------------- music stems
def stem(bars: int) -> np.ndarray:
    return np.zeros((bars * BAR, 2))


def music_pre() -> np.ndarray:
    """Before the start: pad + agogô, 4 bars."""
    out = stem(4)
    for b in range(4):
        _, triad = CHORDS[b]
        mix_at(out, pan(pad_chord([n(x) + 12 for x in triad], BAR), 0.0), b * BAR, 0.5, wrap=True)
        for s16, high in ((0, True), (3, False), (6, True), (8, False), (10, True), (12, False), (14, False)):
            mix_at(out, pan(agogo(high), 0.35 if high else -0.35), step_at(b, s16), 0.35, wrap=True)
    return out


def music_base() -> np.ndarray:
    """Drums + bass: four-on-the-floor kick, offbeat hats, claps on 2 and 4, bouncing bass."""
    out = stem(8)
    k, c, h, ho = kick(), clap(), hat(), hat(True)
    for b in range(8):
        for beat in range(4):
            mix_at(out, k, b * BAR + beat * BEAT, 0.95, wrap=True)
            mix_at(out, pan(h, 0.25), step_at(b, beat * 4 + 2), 0.35, wrap=True)
        for beat in (1, 3):
            mix_at(out, pan(c, -0.1), b * BAR + beat * BEAT, 0.55, wrap=True)
        if b % 2 == 1:
            mix_at(out, pan(ho, 0.3), step_at(b, 14), 0.25, wrap=True)
        root = n(CHORDS[b][0])
        # 8th-note bass: root, root, octave, root ... with a glide into the octave
        pattern = [(0, 0, 2), (2, 0, 2), (4, 12, 2), (6, 0, 1), (7, 7, 1), (8, 0, 2), (10, 12, 2), (12, 0, 2), (14, 10, 2)]
        prev = None
        for s16, interval, dur in pattern:
            m = root + interval
            note = bass_note(m, dur * STEP - 200, glide_from=prev if interval == 12 else None)
            mix_at(out, pan(note, 0.0), step_at(b, s16), 0.42, wrap=True)
            prev = m
    return out


def music_tension() -> np.ndarray:
    """16th-note hats, minor stabs on the offbeats, a riser into the loop point."""
    out = stem(8)
    h = hat(level=0.8)
    for b in range(8):
        for s16 in range(16):
            if s16 % 4 == 2:
                continue  # the base already has the offbeat hat
            mix_at(out, pan(h, -0.3 if s16 % 2 else 0.3), step_at(b, s16), 0.3 + 0.1 * (s16 % 2 == 0), wrap=True)
        # Stabs lean on D minor whatever the bar: D-F-A with the bar's root colour.
        triad = [n("D4"), n("F4"), n("A4")] if b % 4 in (0, 1) else [n(x) + 12 for x in CHORDS[b][1]]
        for s16 in (3, 6, 11, 14):
            mix_at(out, pan(pluck(triad[0], STEP * 2) + pluck(triad[1], STEP * 2) + pluck(triad[2], STEP * 2), 0.15),
                   step_at(b, s16), 0.42, wrap=True)
    r = riser(BAR * 2)
    mix_at(out, pan(r, 0.0), 6 * BAR, 0.5, wrap=True)
    return out


MELODY = [  # (bar, 16th, midi, length in 16ths): a bouncy 8-bar hook in F major
    (0, 0, "C5", 3), (0, 3, "A4", 3), (0, 6, "C5", 2), (0, 8, "F5", 4), (0, 12, "E5", 2), (0, 14, "D5", 2),
    (1, 0, "D5", 3), (1, 3, "A4", 3), (1, 6, "D5", 2), (1, 8, "F5", 6),
    (2, 0, "D5", 3), (2, 3, "Bb4", 3), (2, 6, "D5", 2), (2, 8, "F5", 3), (2, 11, "G5", 3), (2, 14, "F5", 2),
    (3, 0, "E5", 4), (3, 4, "C5", 4), (3, 8, "G5", 8),
    (4, 0, "C5", 3), (4, 3, "A4", 3), (4, 6, "C5", 2), (4, 8, "F5", 4), (4, 12, "G5", 2), (4, 14, "A5", 2),
    (5, 0, "A5", 3), (5, 3, "F5", 3), (5, 6, "D5", 2), (5, 8, "F5", 6),
    (6, 0, "Bb5", 3), (6, 3, "A5", 3), (6, 6, "G5", 2), (6, 8, "F5", 3), (6, 11, "D5", 3), (6, 14, "F5", 2),
    (7, 0, "G5", 4), (7, 4, "E5", 4), (7, 8, "C6", 6),
]


def music_climax() -> np.ndarray:
    """Brass stabs, the lead hook and doubled claps."""
    out = stem(8)
    c = clap(0.9)
    for b in range(8):
        _, triad = CHORDS[b]
        voicing = [n(x) + 12 for x in triad]
        for s16, dur in ((0, 3), (6, 2), (10, 2)):
            mix_at(out, pan(brass(voicing, dur * STEP), -0.2), step_at(b, s16), 0.55, wrap=True)
        for s16 in (6, 14):
            mix_at(out, pan(c, 0.25), step_at(b, s16), 0.5, wrap=True)
    for bar, s16, name, dur in MELODY:
        mix_at(out, pan(lead(n(name), dur * STEP - 300), 0.1), step_at(bar, s16), 0.45, wrap=True)
    return out


def jingle_victory() -> np.ndarray:
    """2.5 s fanfare in F: pickup arpeggio, a big held F chord, drum fill and crash."""
    L = secs(2.5)
    out = np.zeros((L, 2))
    s8 = BEAT // 2
    for i, name in enumerate(["C5", "F5", "A5"]):
        mix_at(out, pan(brass([n(name)], s8 - 400), -0.1), i * s8, 0.5)
        mix_at(out, pan(kick(0.6), 0), i * s8, 0.5)
    hold = L - 3 * s8
    mix_at(out, pan(brass([n("F4"), n("A4"), n("C5"), n("F5")], hold - secs(0.05), swell=0.08), 0), 3 * s8, 0.75)
    mix_at(out, pan(lead(n("C6"), hold - secs(0.2)), 0.15), 3 * s8, 0.25)
    mix_at(out, pan(kick(), 0), 3 * s8, 0.9)
    crash = highpass(noise(secs(1.6)), 4000, 2) * env_exp(secs(1.6), 0.45)
    mix_at(out, pan(crash, 0.2), 3 * s8, 0.25)
    for k in range(6):  # little snare roll into the hold
        mix_at(out, pan(clap(0.6), -0.2), 3 * s8 - (6 - k) * (STEP // 2), 0.2 + 0.05 * k)
    out[-secs(0.3):] *= np.linspace(1, 0, secs(0.3))[:, None]
    return out


# ---------------------------------------------------------------- sound effects
def sfx_hit_light(v: int) -> np.ndarray:
    """Short rubber boing with a touch of wood, 90-140 ms."""
    L = secs(0.09 + 0.01 * v)
    f0 = [520, 590, 470, 640, 550, 500][v]
    t = t_axis(L)
    f = f0 * (1 + 0.6 * np.exp(-t / 0.012)) * (1 - 0.25 * t / t[-1])
    x = sine(f) * env_exp(L, 0.04) + 0.3 * sine(2.01 * f) * env_exp(L, 0.02)
    wood = bandpass(noise(L), 1800, 4200) * env_exp(L, 0.006) * 0.5
    return fade_edges(normalize(x + wood, -1))


def sfx_hit_heavy(v: int) -> np.ndarray:
    """Pan 'bonk' on a spring: inharmonic metal partials with a wobble, 220-320 ms."""
    L = secs(0.22 + 0.033 * v)
    t = t_axis(L)
    f0 = [210, 235, 190, 255][v]
    wob = 1 + 0.05 * np.sin(2 * np.pi * (18 + 3 * v) * t) * env_exp(L, 0.08)
    x = np.zeros(L)
    for r, a, d in ((1.0, 1.0, 0.12), (2.32, 0.6, 0.07), (3.91, 0.35, 0.05), (5.43, 0.2, 0.03)):
        x += a * sine(f0 * r * wob) * env_exp(L, d)
    thud = sine(90 * (1 + np.exp(-t / 0.01))) * env_exp(L, 0.05)
    x = soft_clip(x * 0.7 + 0.6 * thud, 1.4)
    return fade_edges(normalize(peak(x, 1500, 1.5, 3), -1))


def sfx_hit_charge(v: int) -> np.ndarray:
    """A dash that lands: low 'whomp' + spring bonk + a cartoon crack, 320-400 ms."""
    L = secs(0.32 + 0.025 * v)
    t = t_axis(L)
    whomp = sine(70 * (1 + 2.5 * np.exp(-t / 0.02))) * env_exp(L, 0.09)
    bonk = sfx_hit_heavy(v)
    crack_len = secs(0.05)
    crack = bandpass(noise(crack_len), 1500, 7000) * env_exp(crack_len, 0.008)
    x = soft_clip(1.1 * whomp, 1.6) * 0.8
    mix_at(x, normalize(bonk, -2) * 0.75, 0)
    mix_at(x, normalize(crack, -3) * 0.6, 0)
    return fade_edges(normalize(peak(x, 1800, 1.3, 2), -1))


def sfx_whoosh(v: int) -> np.ndarray:
    """Dash launch: band-passed air rushing up then away, 260 ms."""
    L = secs(0.26)
    t = t_axis(L)
    peak_t = 0.09 + 0.02 * v
    fc = 500 + 2600 * np.exp(-((t - peak_t) / 0.07) ** 2) * [1.0, 1.2, 0.85][v]
    x = sweep_filter(noise(L), fc, "band", width=1.0)
    x *= np.exp(-((t - peak_t) / 0.08) ** 2)
    return fade_edges(normalize(x, -1))


def sfx_wall(v: int) -> np.ndarray:
    """Rubber drum plunk, 120 ms; pitch by variant."""
    L = secs(0.12)
    t = t_axis(L)
    f0 = [170, 150, 190, 135][v]
    f = f0 * (1 + 0.8 * np.exp(-t / 0.008))
    x = sine(f) * env_exp(L, 0.035) + 0.35 * sine(f * 2.7) * env_exp(L, 0.012)
    x += bandpass(noise(L), 600, 2400) * env_exp(L, 0.004) * 0.4
    return fade_edges(normalize(soft_clip(x * 1.3, 1.2), -1))


def sfx_bumper(v: int) -> np.ndarray:
    """Spring BOING off a bumper: rising chirp then a wobbling tail."""
    L = secs(0.30)
    t = t_axis(L)
    f0 = [330, 370, 300][v]
    f = f0 * (1 + 0.9 * np.clip(t / 0.03, 0, 1)) * (1 + 0.08 * np.sin(2 * np.pi * 22 * t))
    f *= 1 - 0.3 * np.clip((t - 0.03) / 0.27, 0, 1)
    x = (sine(f) * 0.8 + 0.3 * square(f, duty=0.3)) * env_exp(L, 0.11)
    return fade_edges(normalize(lowpass(x, 4000), -1))


def sfx_poof(v: int) -> np.ndarray:
    """Descending filtered noise puff + a bubble pop, 380 ms."""
    L = secs(0.38)
    t = t_axis(L)
    k = [1.0, 1.1, 0.9][v]
    cut = 4500 * k * np.exp(-t / 0.12) + 300
    puff = sweep_filter(noise(L), cut, "band", width=1.6) * env_adsr(L, 0.01, 0.05, 0.8, 0.2) * env_exp(L, 0.18)
    pop_len = secs(0.06)
    pt = t_axis(pop_len)
    pop = sine(900 * k * (1 + 1.5 * pt / pt[-1])) * env_exp(pop_len, 0.012)
    x = normalize(puff, -3)
    mix_at(x, pop * 0.8, secs(0.015))
    return fade_edges(normalize(x, -1))


def sfx_elim(v: int) -> np.ndarray:
    """Game-show buzzer horn, two notes going down, 600 ms."""
    L = secs(0.6)
    notes = [(n("A3"), n("F3")), (n("G3"), n("Eb3"))][v]
    x = np.zeros(L)
    half = L // 2
    for i, m in enumerate(notes):
        seg = brass([m, m + 7], half if i == 0 else L - half, swell=0.02)
        mix_at(x, seg, i * half)
    t = t_axis(L)
    x *= 1 + 0.25 * np.sin(2 * np.pi * 7 * t)  # wah wobble
    return fade_edges(normalize(peak(x, 1200, 1.2, 4), -1))


def sfx_fall(v: int) -> np.ndarray:
    """Slide whistle going down + a distant 'ploft', 700 ms."""
    L = secs(0.7)
    t = t_axis(L)
    f0 = [1500, 1300, 1700][v]
    f = f0 * (0.25 ** np.clip(t / 0.55, 0, 1)) * (1 + 0.012 * np.sin(2 * np.pi * 7 * t))
    whistle = (sine(f) + 0.08 * noise(L)) * env_adsr(L, 0.02, 0.0, 1.0, 0.15)
    whistle[secs(0.55):] *= 0.0
    pl_len = secs(0.15)
    plt = t_axis(pl_len)
    ploft = lowpass(noise(pl_len), 700) * env_exp(pl_len, 0.04) + 0.6 * sine(110 * (1 + np.exp(-plt / 0.01))) * env_exp(pl_len, 0.04)
    x = whistle * 0.6
    mix_at(x, normalize(ploft, -2) * 0.55, secs(0.55))
    return fade_edges(normalize(x, -1))


def sfx_countdown(go: bool) -> np.ndarray:
    """Start signal: blip on A4; GO is an octave up with a brass chord (sound logo)."""
    if not go:
        L = secs(0.18)
        x = (square(midi_hz(n("A4")), L, 0.5) * 0.4 + sine(midi_hz(n("A4")), L)) * env_adsr(L, 0.003, 0.02, 0.8, 0.06)
        return fade_edges(normalize(lowpass(x, 5000), -1))
    L = secs(0.6)
    x = (square(midi_hz(n("A5")), L, 0.5) * 0.3 + sine(midi_hz(n("A5")), L)) * env_adsr(L, 0.003, 0.05, 0.6, 0.3)
    x = lowpass(x, 6000) * 0.6 + brass([n("F4"), n("A4"), n("C5")], L, swell=0.02) * 0.9
    return fade_edges(normalize(x, -1))


def sfx_red(v: int) -> np.ndarray:
    """RED light: two low horn honks, 450 ms."""
    L = secs(0.45)
    x = np.zeros(L)
    m = [n("D3"), n("C#3")][v]
    for i in range(2):
        seg = brass([m, m + 6], secs(0.17), swell=0.01)
        mix_at(x, seg, i * secs(0.22))
    return fade_edges(normalize(peak(x, 900, 1.5, 5), -1))


def sfx_green(v: int) -> np.ndarray:
    """GREEN light: short high whistle + rising 'plim', 300 ms."""
    L = secs(0.3)
    t = t_axis(L)
    wf = [2400, 2600][v] * (1 + 0.03 * np.sin(2 * np.pi * 30 * t))
    whistle = (sine(wf) + 0.05 * noise(L)) * env_adsr(L, 0.005, 0.0, 1.0, 0.03)
    whistle[secs(0.12):] = 0
    x = whistle * 0.5
    for i, name in enumerate(["C6", "F6"]):
        pl = sine(midi_hz(n(name)), secs(0.16)) * env_exp(secs(0.16), 0.05)
        mix_at(x, pl * 0.7, secs(0.1) + i * secs(0.06))
    return fade_edges(normalize(x, -1))


def sfx_freeze(v: int) -> np.ndarray:
    """High crystal glissando + an ice crack, 500 ms."""
    L = secs(0.5)
    x = np.zeros(L)
    base = [n("C6"), n("D6"), n("Bb5")][v]
    for i, iv in enumerate([0, 4, 7, 12, 16, 19, 24]):
        nl = secs(0.3)
        tone = sum(a * sine(midi_hz(base + iv) * r, nl) for r, a in ((1, 1), (3.01, 0.2))) * env_exp(nl, 0.08)
        mix_at(x, tone * 0.4, i * secs(0.03))
    crack_len = secs(0.12)
    crack = highpass(noise(crack_len), 2500) * (env_exp(crack_len, 0.01) + 0.4 * (rng.uniform(0, 1, crack_len) > 0.985))
    mix_at(x, crack * 0.6, secs(0.25))
    return fade_edges(normalize(x, -1))


def applause(length: int, density=900) -> np.ndarray:
    x = np.zeros(length)
    clap_len = secs(0.02)
    c = bandpass(noise(clap_len), 800, 4000) * env_exp(clap_len, 0.004)
    count = int(density * length / SR)
    for at in rng.integers(0, length - clap_len, count):
        x[at:at + clap_len] += c * rng.uniform(0.3, 1.0)
    return x * env_adsr(length, 0.05, 0.1, 0.8, length / SR * 0.6)


def sfx_finish(place: int) -> np.ndarray:
    """Crossing the line: bell (1st, 2nd, 3rd) + short applause, 900 ms."""
    L = secs(0.9)
    m = [n("F6"), n("C6"), n("A5")][place]
    bell = sum(a * sine(midi_hz(m) * r, L) * env_exp(L, d) for r, a, d in ((1, 1, 0.35), (2.0, 0.5, 0.2), (2.76, 0.3, 0.12), (5.4, 0.15, 0.05)))
    x = normalize(bell, -3) + normalize(applause(L), -6) * 0.5
    return fade_edges(normalize(x, -1))


def sfx_ui(kind: str, v: int) -> np.ndarray:
    if kind == "tap":
        L = secs(0.03)
        x = bandpass(noise(L), 1500 + 400 * v, 6000) * env_exp(L, 0.004) + sine(1800 + 200 * v, L) * env_exp(L, 0.006) * 0.5
    elif kind == "confirm":
        L = secs(0.16)
        x = np.zeros(L)
        for i, name in enumerate([("C6", "F6"), ("D6", "G6")][v]):
            nl = secs(0.09)
            tone = (sine(midi_hz(n(name)), nl) + 0.3 * sine(midi_hz(n(name)) * 4, nl)) * env_exp(nl, 0.03)  # marimba-ish
            mix_at(x, tone, i * secs(0.07))
    else:  # error
        L = secs(0.22)
        x = np.zeros(L)
        for i, name in enumerate(["E4", "C4"]):
            nl = secs(0.11)
            tone = (square(midi_hz(n(name)), nl, 0.4) * 0.5 + sine(midi_hz(n(name)), nl)) * env_adsr(nl, 0.005, 0.02, 0.8, 0.03)
            mix_at(x, lowpass(tone, 2500), i * secs(0.11))
    return fade_edges(normalize(x, -3), 0.001, 0.005)


# ---------------------------------------------------------------- build
def main() -> int:
    files: dict[str, list[str]] = {}

    def save(group: str, name: str, data: np.ndarray) -> None:
        rel = f"{'music' if group.startswith(('music', 'jingle')) else 'sfx'}/{name}.wav"
        write_wav(os.path.join(OUT, rel), data)
        files.setdefault(group, []).append(rel)
        print(f"  {rel:32s} {len(data) / SR:6.2f} s")

    print("music")
    save("music_pre", "music_pre", normalize(music_pre(), -3))
    base = music_base()
    tension = music_tension()
    climax = music_climax()
    # One reference for the three stems that play together, so their balance holds when layered.
    ref = np.max(np.abs(base + tension + climax))
    for name, s in (("music_base", base), ("music_tension", tension), ("music_climax", climax)):
        save(name, name, s * (10 ** (-1 / 20) / ref))
    save("jingle_victory", "jingle_victory", normalize(jingle_victory(), -1))

    print("sfx")
    for v in range(6):
        save("hit_light", f"hit_light_{v + 1}", sfx_hit_light(v))
    for v in range(4):
        save("hit_heavy", f"hit_heavy_{v + 1}", sfx_hit_heavy(v))
        save("wall", f"wall_{v + 1}", sfx_wall(v))
    for v in range(3):
        save("bumper", f"bumper_{v + 1}", sfx_bumper(v))
        save("poof", f"poof_{v + 1}", sfx_poof(v))
        save("fall", f"fall_{v + 1}", sfx_fall(v))
        save("freeze", f"freeze_{v + 1}", sfx_freeze(v))
        save(f"finish_{v + 1}", f"finish_{v + 1}", sfx_finish(v))
        save("ui_tap", f"ui_tap_{v + 1}", sfx_ui("tap", v))
    for v in range(2):
        save("elim", f"elim_{v + 1}", sfx_elim(v))
        save("red", f"red_{v + 1}", sfx_red(v))
        save("green", f"green_{v + 1}", sfx_green(v))
        save("ui_confirm", f"ui_confirm_{v + 1}", sfx_ui("confirm", v))
    save("countdown", "countdown", sfx_countdown(False))
    save("go", "go", sfx_countdown(True))
    save("ui_error", "ui_error", sfx_ui("error", 0))
    # Added for the engine v2 dashes. Kept last so the random stream of the earlier files is unchanged.
    for v in range(4):
        save("hit_charge", f"hit_charge_{v + 1}", sfx_hit_charge(v))
    for v in range(3):
        save("whoosh", f"whoosh_{v + 1}", sfx_whoosh(v))

    bank = {
        "sample_rate": SR,
        "bpm": BPM,
        "beat_samples": BEAT,
        "bar_samples": BAR,
        "generator": "tools/audio/generate_audio.py",
        "groups": files,
    }
    with open(os.path.join(OUT, "bank.json"), "w") as f:
        json.dump(bank, f, indent=1, sort_keys=True)
        f.write("\n")
    print(f"wrote {sum(len(v) for v in files.values())} files to {os.path.relpath(OUT, ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
