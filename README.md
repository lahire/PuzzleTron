# PuzzleTron

An incremental 3D jigsaw puzzle game built in **Godot 4.7.2**.

🌐 **Play online:** https://lahire.github.io/PuzzleTron/

## Cloning the Repository

Because `assets/paintings/` currently bundles an offline cache of 153 public-domain paintings (~35 MB), use a shallow clone to skip full Git history:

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

## Module Documentation

Each folder includes an educational technical guide (in Spanish) covering business logic, design trade-offs, and common pitfalls:

| Folder | Contents |
| :--- | :--- |
| [`scripts/core/`](scripts/core/README.md) | `GameCatalog`, autoloads (`GameState` with the 3-mode `MANUAL`/`HYBRID`/`FULL_IDLE` loop, `SaveManager`, `SfxSynth`), `BigNumber`, and `PaintingLibrary`. |
| [`scripts/puzzle/`](scripts/puzzle/README.md) | Draradech generation, `ArrayMesh` building, 3D board (Keystones & Macro-Bags), clusters, sorting plates, tables, Atelier Hall, and `VoidFog`. |
| [`scripts/agents/`](scripts/agents/README.md) | Autonomous helpers (`AutoCursor`, `ColorSorter`, `PieceFlipper`) and Ascended Mind Blink-Teleport mode. |
| [`scripts/ui/`](scripts/ui/README.md) | `HUD` (with achievement toast stack), `ShopSidebar` (5 tabs, bulk buy, instant upgrades, Trophies), `TutorialOverlay`, and the Gallery modal. |
| [`scripts/camera/`](scripts/camera/README.md) | Orbital `TableCamera` with 1:1 table-plane panning. |
| [`shaders/`](shaders/README.md) | Spatial piece shader (per-instance `piece_state`), procedural felt shader, and `void_warp.gdshader` for `VoidFog`. |
| [`assets/ui/`](assets/ui/README.md) | Editable 9-slice UI frames, wood dividers, and 64×64 icons. |
| [`tests/`](tests/README.md) | Headless smoke test suite validating geometry, economy, agents, and save/load. |
