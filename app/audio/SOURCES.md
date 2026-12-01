# Audio sources

Every file in this folder is **original material made for League Game Sim**. Nothing is sampled,
recorded, downloaded or taken from a library: each sound is synthesised from scratch by
[`tools/audio/generate_audio.py`](../../tools/audio/generate_audio.py) (sine, saw, square and noise
oscillators, envelopes and filters, written for this project), with a fixed random seed, so running
the script again rebuilds the same files bit for bit:

```bash
pip install numpy
python3 tools/audio/generate_audio.py
```

There is no third-party audio and so no licence to track and no Content ID risk: the tracks are not
registered with any distributor, and the project owner holds all rights.

Format: 16-bit PCM WAV, 48 kHz (mono for effects, stereo for music). The `.wav.import` files tell
Godot to keep them as they are ("Keep File"), so the app and the offline mixer read the same bytes.
`bank.json` (also written by the script) lists the files of each group; the C++ planner picks a
variant per event with a seeded hash, so the preview and the exported video use the same take.

## Direction: Rebuliço

Saturday-afternoon TV game show pop. 124 BPM, F major, tension leaning on D minor, no vocals.
Mids stay present because phone speakers play nothing useful below ~150 Hz.

## Music (`music/`)

All loops are cut on the beat grid (1 beat = 23 226 samples, 123.999 BPM), so they loop without a
seam and the stems stay locked together. Chords: F - Dm - Bb - C, twice per 8-bar loop.

| File | Length | What it is | When it plays |
| --- | --- | --- | --- |
| `music_pre.wav` | 4 bars | pad + agogô | from the first frame until GO |
| `music_base.wav` | 8 bars | four-on-the-floor kick, offbeat hats, claps on 2 and 4, bouncing synth bass | from GO (the loop starts on the GO tick) |
| `music_tension.wav` | 8 bars | 16th-note hats, D-minor pluck stabs, noise riser into the loop point | 8 bars after GO, or when half the field is out |
| `music_climax.wav` | 8 bars | brass stabs, square-lead hook, doubled claps | three left standing, or once someone crossed the line |
| `jingle_victory.wav` | 2.5 s | brass fanfare in F with drum fill and crash | on the winner's tick (the loops fade out in 150 ms) |

## Sound effects (`sfx/`)

| Group | Files | Sound | Event |
| --- | --- | --- | --- |
| `hit_light` | 6 | short rubber boing + wood tick, 90–140 ms | collision 0.8–3.5 m/s (pitch ±8 %, volume by speed) |
| `hit_heavy` | 4 | pan "bonk" on a spring, 220–320 ms | collision ≥ 3.5 m/s; also spinner hits |
| `hit_charge` | 4 | low "whomp" + spring bonk + cartoon crack, 320–400 ms | a dash that lands (collision with `extra` ≠ 0) |
| `whoosh` | 3 | band-passed air rushing past, 260 ms | dash launch |
| `wall` | 4 | rubber drum plunk, 120 ms | bounce off a wall |
| `bumper` | 3 | spring BOING, 300 ms | bounce off a bumper |
| `poof` | 3 | descending filtered-noise puff + bubble pop, 380 ms | a competitor vanishes |
| `fall` | 3 | slide whistle down + distant "ploft", 700 ms | falling off the platform (Last One Standing) |
| `elim` | 2 | game-show buzzer, two notes going down, 600 ms | elimination (other modes) |
| `freeze` | 3 | crystal glissando + ice crack, 500 ms | caught moving on red |
| `countdown` | 1 | blip on A4 | each number of the countdown |
| `go` | 1 | blip on A5 + brass chord (sound logo) | GO |
| `red` | 2 | two low horn honks, 450 ms | red light |
| `green` | 2 | short whistle + rising "plim", 300 ms | green light |
| `finish_1..3` | 1 each | bell (F6 / C6 / A5) + short synthetic applause, 900 ms | 2nd and 3rd across the line (the winner gets the fanfare); `finish_3` quieter for later places |
| `ui_tap` | 3 | plastic tick, 30 ms | interface: tap |
| `ui_confirm` | 2 | two rising marimba-like notes, 160 ms | interface: confirm |
| `ui_error` | 1 | two falling square notes, 220 ms | interface: error |

Impact sounds share a budget: at most 5 collision or bump sounds in any second (7 when a dash
lands), light touches only while fewer than 3 played, so crowded arenas stay readable.

## Mix of the exported video

Done offline by `extension/src/audio_mixer.cpp`: music 6 dB under the effects, music ducked 4 dB
for 300 ms on each elimination, music bus dipped to 32 % during red light, 90 Hz high-pass on the
master, integrated loudness normalised to −14 LUFS (ITU-R BS.1770) and a look-ahead limiter at
−1 dBFS. AAC-LC 48 kHz stereo in the MP4.
