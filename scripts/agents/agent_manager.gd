class_name AgentManager
extends Node3D

## Spawns, resizes (including shrinking cleanly on Reincarnation!), and re-tints
## Auto-Cursors, Color Sorters, and Piece Flippers.

var board: PuzzleBoard
var cursors: Array[AutoCursor] = []
var sorters: Array[ColorSorter] = []
var flippers: Array[PieceFlipper] = []


func setup(puzzle_board: PuzzleBoard) -> void:
	board = puzzle_board
	if not GameState.automation_paused_changed.is_connected(_on_automation_paused_changed):
		GameState.automation_paused_changed.connect(_on_automation_paused_changed)
	if not GameState.cosmetic_changed.is_connected(_refresh_all_cosmetics):
		GameState.cosmetic_changed.connect(_refresh_all_cosmetics)
	sync_agents()


func _on_automation_paused_changed(paused: bool) -> void:
	if paused:
		reset_all_agents_for_new_board()


func _refresh_all_cosmetics() -> void:
	for c in cursors:
		if is_instance_valid(c):
			c.refresh_cosmetic_colors()
	for s in sorters:
		if is_instance_valid(s):
			s.refresh_cosmetic_colors()
	for f in flippers:
		if is_instance_valid(f):
			f.refresh_cosmetic_colors()


func sync_agents() -> void:
	if board == null:
		return

	var target_cursors: int = GameState.get_upgrade_level("auto_cursor")
	while cursors.size() > target_cursors:
		var old_c: AutoCursor = cursors.pop_back()
		if is_instance_valid(old_c):
			old_c.reset_for_new_board()
			old_c.queue_free()
	while cursors.size() < target_cursors:
		var idx: int = cursors.size()
		var c := AutoCursor.new()
		var angle: float = float(idx) * 1.15
		var start_pos := Vector3(cos(angle) * 6.0, 0.0, sin(angle) * 4.5)
		add_child(c)
		c.setup_cursor(board, start_pos, idx)
		cursors.append(c)

	var target_sorters: int = GameState.get_upgrade_level("color_sorter")
	while sorters.size() > target_sorters:
		var old_s: ColorSorter = sorters.pop_back()
		if is_instance_valid(old_s):
			old_s.reset_for_new_board()
			old_s.queue_free()
	while sorters.size() < target_sorters:
		var idx: int = sorters.size()
		var s := ColorSorter.new()
		var col_off: float = float(idx / 6) * -1.4
		var row_z: float = -4.5 + float(idx % 6) * 1.8
		var start_pos: Vector3 = board.clamp_point_to_table(Vector3(11.5 + col_off, 0.0, row_z), 1.6)
		add_child(s)
		s.setup_sorter(board, start_pos)
		sorters.append(s)

	var target_flippers: int = GameState.get_upgrade_level("piece_flipper")
	while flippers.size() > target_flippers:
		var old_f: PieceFlipper = flippers.pop_back()
		if is_instance_valid(old_f):
			old_f.reset_for_new_board()
			old_f.queue_free()
	while flippers.size() < target_flippers:
		var idx: int = flippers.size()
		var f := PieceFlipper.new()
		var col_off: float = float(idx / 6) * 1.4
		var row_z: float = -4.5 + float(idx % 6) * 1.8
		var start_pos: Vector3 = board.clamp_point_to_table(Vector3(-10.5 + col_off, 0.0, row_z), 1.6)
		add_child(f)
		f.setup_flipper(board, start_pos)
		flippers.append(f)


func reset_all_agents_for_new_board() -> void:
	for c in cursors:
		if is_instance_valid(c):
			c.reset_for_new_board()
	for s in sorters:
		if is_instance_valid(s):
			s.reset_for_new_board()
	for f in flippers:
		if is_instance_valid(f):
			f.reset_for_new_board()
