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
