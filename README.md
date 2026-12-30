# PuzzleTron

An incremental 3D jigsaw puzzle game built in **Godot 4.7.2**.

🌐 **Play online:** https://lahire.github.io/PuzzleTron/

## Cloning the Repository

Because `assets/paintings/` bundles an offline cache of 153 public-domain paintings (~35 MB) alongside a verified remote manifest of 203 additional Wikimedia Commons CC0/PD paintings (356 total), use a shallow clone to skip full Git history:

```bash
git clone --depth 1 https://github.com/lahire/PuzzleTron.git
cd PuzzleTron
```

## Quick Commands (`Makefile`)

```bash
make import      # Headless asset & class_name import
make run         # Launch PuzzleTron
make test        # Run the headless smoke test suite
make export-win  # Export Windows Desktop release binary
```

*(On Windows, override `GODOT` with your console binary, e.g. `GODOT="K:/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe"`.)*

## Key Features (Economy 2.0 & Infinite Gallery)

- **Economy 2.0 Marathon Curve:** 14 progressive puzzle tiers from `Mini 50` up to `Universo 1e20`, backed by Offline Progress (up to 8h–36h cap and 25%–100% passive efficiency).
- **356 Public-Domain Paintings:** 153 bundled local paintings plus 203 on-demand Wikimedia Commons CC0/PD works from `assets/paintings/remote_manifest.json`, with bounded LRU caching (24 in RAM / 100 on Desktop disk), `>= 10s` fetch cooldown, and full artist/license attribution.
- **Esc Menu & Credits Modal:** Pause/quick-action menu (`Esc`) and a Credits & Art Sources modal linking Wikimedia Commons attribution and support.
- **Manifest Tooling:** Regenerate or extend `remote_manifest.json` without downloading binaries using [`tools/build_remote_manifest.gd`](tools/build_remote_manifest.gd) (Godot headless) or [`tools/build_remote_manifest.py`](tools/build_remote_manifest.py) (Python stdlib).

## Module Documentation

Each folder includes an educational technical guide (in Spanish) covering business logic, design trade-offs, and common pitfalls:

| Folder | Contents |
| :--- | :--- |
| [`scripts/core/`](scripts/core/README.md) | `GameCatalog` (14 tiers, Economy 2.0), autoloads (`GameState` with `MANUAL`/`HYBRID`/`FULL_IDLE` & Offline Progress, `SaveManager` v3, `SfxSynth`), `BigNumber`, and `PaintingLibrary` (356 PD works + LRU cache). |
| [`scripts/puzzle/`](scripts/puzzle/README.md) | Draradech generation, `ArrayMesh` building, 3D board (Keystones & Macro-Bags), clusters, sorting plates, tables, Atelier Hall, and `VoidFog`. |
| [`scripts/agents/`](scripts/agents/README.md) | Autonomous helpers (`AutoCursor`, `ColorSorter`, `PieceFlipper`) and Ascended Mind Blink-Teleport mode. |
| [`scripts/ui/`](scripts/ui/README.md) | `HUD` (achievement toasts, Offline & Economy 2.0 Reset modals, Esc Menu, Credits & Art Sources modal), `ShopSidebar` (5 tabs, bulk buy, instant upgrades, Trophies), `TutorialOverlay`, and paginated `GalleryModal`. |
| [`scripts/camera/`](scripts/camera/README.md) | Orbital `TableCamera` with 1:1 table-plane panning. |
| [`shaders/`](shaders/README.md) | Spatial piece shader (per-instance `piece_state`), procedural felt shader, and `void_warp.gdshader` for `VoidFog`. |
| [`assets/ui/`](assets/ui/README.md) | Editable 9-slice UI frames, wood dividers, and 64×64 icons. |
| [`tests/`](tests/README.md) | Headless smoke test suite (243 assertions) validating geometry, Economy 2.0, Save v3, Offline Progress, Infinite Gallery, and UI modals. |
