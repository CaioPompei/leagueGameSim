# League Game Sim

A mobile platform to create competitors, build arenas, simulate physics-driven matches and record vertical (9:16) videos for Reels, TikTok and Shorts.

## Repository layout

| Path | What it is |
| --- | --- |
| `sim-core/` | C++17 simulation core built on Box2D v3, organised as an ECS. Deterministic: same config + same seed = same match on every device. Knows nothing about rendering. Also loads and validates the JSON content. |
| `extension/` | GDExtension that exposes the core to Godot (`ArenaSim`, `ContentLibrary`, `VideoEncoder`). |
| `app/` | Godot 4 app (2D): menu, match, 9:16 overlay and results. |
| `third_party/` | Submodules: Box2D v3.2.0 and godot-cpp (branch 4.5). |
| `.github/workflows/` | Determinism checks, the Android build of the extension, and the APK for every published release. |

## Game modes (MVP)

- **Crazy Race**: first across the finish line wins, with bumpers and a spinner on the way.
- **Last One Standing**: the platform shrinks over time; fall off and you're out.
- **Red Light, Green Light**: move on red and you freeze.

## Content (JSON)

Competitors, arenas, game modes, matches and video presets are JSON files in `app/content/`, one folder per type. Each file has `schemaVersion`, `id`, `version` and `authorId`, and refers to other content as `"id@version"`; a stored version never changes, so old matches replay exactly. The schemas are in `sim-core/schemas/` (JSON Schema 2020-12, compiled into the core; run `python3 sim-core/tools/embed_schemas.py` after editing one).

An arena lists the modes it supports in `supportedModes`, and each mode lists the pieces it `requires` (a race needs `spawn` and `finish`, last standing a `platform`). Loading fails if an arena lists a mode it cannot host.

```bash
./sim-core/build/arena_cli check app/content                                 # validate the folder
./sim-core/build/arena_cli match app/content/matches/demo_race.json          # play a Match file
python3 sim-core/tools/check_content.py                                      # same files, reference validator
```

In Godot:

```gdscript
var lib := ContentLibrary.new()
lib.load_folder("res://content")
var match := lib.make_match("race", "pista_maluca", ["red", "blue", "green"], 42)
var sim := ArenaSim.new()
sim.setup_match(lib, match)        # or sim.setup(lib.resolve_match(match))
```

## Running the core and its tests

```bash
git submodule update --init --recursive
cmake -S sim-core -B sim-core/build -DCMAKE_BUILD_TYPE=Release
cmake --build sim-core/build -j
./sim-core/build/arena_tests
./sim-core/build/arena_cli race 6 42          # one headless match
./sim-core/build/arena_cli race 6 1 20        # 20 seeds ranked by excitement
```

Add `-DARENA_SANITIZE=ON` to build with AddressSanitizer and UBSan.

## Running the app on desktop

```bash
pip install scons
cd extension
scons platform=linux target=template_debug    # or windows / macos
```

Then open `app/project.godot` with Godot 4.7.

For quick testing you can jump straight into a match:

```bash
godot --path app res://scenes/match.tscn -- --mode=last_standing --seed=7 --count=8 --shapes=1
```

## Exporting videos (MP4)

The match screen has an **Export video** button (also on the results card). It replays the same match (same config and seed, so the same match) off screen and writes a 1080x1920, 60 fps H.264 MP4:

- Every video frame is one sim tick (1/60 s), rendered into a `SubViewport` with `RenderingServer.force_draw()`. Godot's render loop is switched off while exporting and the window is only presented four times a second for the progress bar, so the export is not limited by the screen's refresh rate.
- **Android**: the `VideoEncoder` class in the extension (`extension/src/video_encoder.cpp`) uses the hardware encoder through the NDK (MediaCodec + MediaMuxer). On Android 8.0+ the viewport's GL texture is copied on the GPU into the encoder's input surface (`mediacodec-surface`). If that path cannot start, frames are read back and converted to YUV on the CPU (`mediacodec-buffer`). The file is written to the app folder and then copied to `Movies/LeagueGameSim` (gallery) on Android 11+.
- **Desktop**: the native encoder is Android-only; the export uses `ffmpeg` (libx264) if it is on the `PATH` or in the `FFMPEG` environment variable.

**Benchmark**: the menu's *Video export benchmark (60 s)* renders a fixed 60 s clip of the selected match and shows the time taken, the real-time factor and the per-frame split (logic, render, encode). Each run is appended as one JSON line to `user://exports/benchmarks.jsonl` and printed to the log as `EXPORT_RESULT {...}` (see it with `adb logcat -s godot`). The target is 60 s of video in at most 60 s on a mid-range phone. After a GPU run, *Try CPU path* repeats it with the buffer input to compare.

From the command line (desktop):

```bash
godot --path app res://scenes/export.tscn -- --mode=race --seed=7 --quit=1           # whole match
godot --path app res://scenes/export.tscn -- --mode=race --seed=7 --bench=1 --quit=1 # 60 s benchmark
```

## Building the APK

The `Release APK` workflow runs when a release is published from `main` and attaches the `.apk` to that release. It can also be started by hand (Actions → Release APK → Run workflow); the APK is then available as a run artifact.

To sign the APK with your own key, add these repository secrets (Settings → Secrets and variables → Actions):

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | the `.keystore` file, base64-encoded |
| `ANDROID_KEYSTORE_ALIAS` | key alias |
| `ANDROID_KEYSTORE_PASSWORD` | key password |

Without these secrets the APK is signed with a throwaway key created during the build. It installs fine, but every build has a different key (uninstall the previous version before updating) and it cannot be published on the Play Store.

## Localization

English is the source language. Every user-facing string goes through `tr()`, so adding a language only needs a translation file (CSV or PO) registered in Project Settings → Localization.

## Determinism

- No libc `sin/cos/atan2` in simulation logic: only `b2ComputeCosSin` / `b2Atan2`, which match across platforms.
- Compiled with `-ffp-contract=off` (no automatic FMA on ARM).
- Randomness only comes from PCG32 seeded by the match seed, with a separate stream per system.
- `arena_tests` compares each mode against the versioned hashes in `sim-core/tests/golden_hashes.txt`. The `Determinism` workflow runs it on every push and pull request on Linux x86_64, Linux arm64 and macOS arm64 (GCC and Clang), and every platform must match.
- When a change alters simulation behaviour on purpose, bump `kEngineVersion` and regenerate the file with `ARENA_UPDATE_GOLDEN=1 ./sim-core/build/arena_tests`.

## Commit messages

This repository follows [Conventional Commits](https://www.conventionalcommits.org/): `feat:`, `fix:`, `docs:`, `ci:`, `build:`, `refactor:`, `test:`, `chore:`, written in English in the imperative mood.
