# League Game Sim

A mobile platform to create competitors, build arenas, simulate physics-driven matches and record vertical (9:16) videos for Reels, TikTok and Shorts.

## Repository layout

| Path | What it is |
| --- | --- |
| `sim-core/` | C++17 simulation core built on Box2D v3. Deterministic: same config + same seed = same match on every device. Knows nothing about rendering. |
| `extension/` | GDExtension that exposes the core to Godot (`ArenaSim` class). |
| `app/` | Godot 4 app (2D): menu, match, 9:16 overlay and results. |
| `third_party/` | Submodules: Box2D v3.2.0 and godot-cpp (branch 4.5). |
| `.github/workflows/` | Workflow that builds the APK for every published release. |

## Game modes (MVP)

- **Crazy Race**: first across the finish line wins, with bumpers and a spinner on the way.
- **Last One Standing**: the platform shrinks over time; fall off and you're out.
- **Red Light, Green Light**: move on red and you freeze.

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
