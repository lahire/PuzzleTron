GODOT ?= godot

.PHONY: import run test export-win clean

import:
	$(GODOT) --headless --import --path .

run:
	$(GODOT) --path .

test:
	$(GODOT) --headless --path . res://tests/smoke_test.tscn

export-win:
	mkdir -p build/win
	$(GODOT) --headless --path . --export-release "Windows Desktop" build/win/PuzzleTron.exe

clean:
	rm -rf .godot build
