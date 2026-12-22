class_name PieceFlipper
extends TableAgent

## Rapid competitive-style Piece Flipper agent with high-speed Blink-Teleport mode.

enum State { IDLE, SEEKING, FLIPPING, COOLDOWN }

const BASE_COLOR: Color = Color(0.95, 0.72, 0.26)

var _state: State = State.IDLE
var _timer: float = 0.0
var _idle_scan_cooldown: float = 0.0
var _home_pos: Vector3 = Vector3.ZERO


func setup_flipper(puzzle_board: PuzzleBoard, start_pos: Vector3) -> void:
	_home_pos = start_pos
	init_agent(puzzle_board, start_pos, BASE_COLOR, false)
	_timer = randf_range(0.1, 0.4)
	_state = State.COOLDOWN


func interrupt_piece(piece: PuzzlePiece) -> void:
	super.interrupt_piece(piece)
	_state = State.COOLDOWN
	_timer = 0.25


func reset_for_new_board() -> void:
	release_all_reservations()
	_state = State.COOLDOWN
	_timer = randf_range(0.15, 0.5)
	set_ring_color(BASE_COLOR)


func _process(delta: float) -> void:
	var dt: float = delta * GameState.time_scale
	if dt <= 0.0 or board == null:
		return

	_animate_idle_visuals(dt)

	if GameState.automation_paused:
		if target_piece != null:
			_reset_to_cooldown(0.2)
		return

	var speed_mult: float = GameState.get_agent_speed_multiplier()

	if GameState.is_teleport_mode_active():
		_process_teleport_mode(dt, speed_mult)
		return

	_step_physical_fsm(dt, speed_mult)


func _process_teleport_mode(dt: float, speed_mult: float) -> void:
	if target_piece != null:
		release_all_reservations()
	_timer -= dt
	if _timer > 0.0:
		return
	var cand: PuzzlePiece = board.get_face_down_piece_for_flipper(position)
	if cand != null:
		position.x = cand.position.x
		position.z = cand.position.z
		_flip_batch_from(cand)
		var blink_scale: float = 0.5 if GameState.has_research("overclocked_blink") else 1.0
		_timer = clampf((0.45 * blink_scale) / maxf(speed_mult, 0.5), 0.05, 0.6)
	else:
		_timer = randf_range(0.35, 0.65)


func _step_physical_fsm(dt: float, speed_mult: float) -> void:
	var move_speed: float = 7.8 * speed_mult

	match _state:
		State.IDLE:
			_step_idle(dt)
		State.SEEKING:
			_step_seeking(dt, move_speed, speed_mult)
		State.FLIPPING:
			_step_flipping(dt, speed_mult)
		State.COOLDOWN:
			_step_cooldown(dt)


func _step_idle(dt: float) -> void:
	_idle_scan_cooldown -= dt
	if _idle_scan_cooldown > 0.0:
		return
	var candidate: PuzzlePiece = board.get_face_down_piece_for_flipper(position)
	if candidate != null:
		target_piece = candidate
		target_piece.reserved_by = self
		_state = State.SEEKING
	else:
		_idle_scan_cooldown = randf_range(0.3, 0.6)
		_move_toward_xz(_home_pos, 3.0, dt)


func _step_seeking(dt: float, move_speed: float, speed_mult: float) -> void:
	if not is_instance_valid(target_piece) or not target_piece.is_face_down or target_piece.reserved_by != self:
		_reset_to_cooldown(0.15)
		return
	if _move_toward_xz(target_piece.position, move_speed, dt):
		_timer = 0.14 / maxf(speed_mult, 0.5)
		_state = State.FLIPPING


func _step_flipping(dt: float, speed_mult: float) -> void:
	if not is_instance_valid(target_piece) or target_piece.reserved_by != self:
		_reset_to_cooldown(0.15)
		return
	_timer -= dt
	if _timer <= 0.0:
		var primary: PuzzlePiece = target_piece
		primary.reserved_by = null
		target_piece = null
		_flip_batch_from(primary)
		_reset_to_cooldown(0.18 / maxf(speed_mult, 0.5))


func _step_cooldown(dt: float) -> void:
	_timer -= dt
	if _timer <= 0.0:
		_state = State.IDLE


func _flip_batch_from(primary: PuzzlePiece) -> void:
	if primary == null or not is_instance_valid(primary):
		return
	primary.flip_face_up()
	var extra: int = GameState.get_flipper_batch_size() - 1
	if extra <= 0 or board == null:
		return
	# Flip nearest available face-down pieces around primary when Batch Flipping is researched!
	var flipped: int = 0
	for _k in range(extra):
		var near_p: PuzzlePiece = board.get_face_down_piece_for_flipper(primary.position)
		if near_p == null or near_p == primary:
			break
		if near_p.position.distance_to(primary.position) > 4.2:
			break
		near_p.flip_face_up()
		flipped += 1
		if flipped >= extra:
			break


func _reset_to_cooldown(delay: float) -> void:
	release_all_reservations()
	_timer = delay
	_state = State.COOLDOWN
