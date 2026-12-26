## Cursor automático con comportamiento "humano" para armar el puzzle:
## alterna entre 3 estrategias (`BORDER`, `ISLAND`, `SHAPE`), auto-rota piezas mientras viaja,
## simula errores creíbles con piezas parecidas y cambia a modo Blink-Teleport cuando hay muchos helpers.
##
## Máquina de estados (FSM) en modo físico:
## `IDLE` (elige jugada o patrulla) -> `SEEKING` (va a buscar la pieza) -> `CARRYING` (la levanta,
## alinea ángulo y viaja al encastre) -> `ATTEMPTING` (pausa de intento; si falla, vibra en rojo y pasa
## a `FUMBLE_RETURN` para descartar el señuelo) -> `COOLDOWN` (pausa corta antes de volver a `IDLE`).
class_name AutoCursor
extends TableAgent

enum Strategy { BORDER, ISLAND, SHAPE }
enum State { IDLE, SEEKING, CARRYING, ATTEMPTING, FUMBLE_RETURN, COOLDOWN }

const COLOR_BORDER: Color = Color(0.94, 0.84, 0.44)
const COLOR_ISLAND: Color = Color(0.32, 0.86, 0.78)
const COLOR_SHAPE: Color  = Color(0.45, 0.72, 0.96)
const FUMBLE_COLOR: Color = Color(0.92, 0.34, 0.28)

var strategy: Strategy = Strategy.BORDER
var focus_hue_bucket: int = 0
var island_zone_index: int = 0
var my_island_cluster: PuzzleCluster = null

var _state: State = State.IDLE
var _timer: float = 0.0
var _idle_scan_cooldown: float = 0.0
var _home_patrol_pos: Vector3 = Vector3.ZERO
var _orbit_angle: float = 0.0

var _moving_cluster: PuzzleCluster = null
var _target_cluster: PuzzleCluster = null
var _anchor_piece_in_moving: PuzzlePiece = null
var _goal_world_pos: Vector3 = Vector3.ZERO
var _fumble_drop_pos: Vector3 = Vector3.ZERO
var _was_from_plate: bool = false
var _will_succeed: bool = true
var _is_seeding_move: bool = false


func setup_cursor(puzzle_board: PuzzleBoard, start_pos: Vector3, role_index: int) -> void:
	_home_patrol_pos = start_pos
	var mod_role: int = role_index % 3
	if mod_role == 0:
		strategy = Strategy.BORDER
	elif mod_role == 1:
		strategy = Strategy.ISLAND
	else:
		strategy = Strategy.SHAPE

	focus_hue_bucket = (role_index * 2) % JigsawGenerator.HUE_BUCKET_NAMES.size()
	island_zone_index = role_index % PuzzleBoard.ISLAND_ZONES.size()
	_orbit_angle = float(role_index) * (TAU / 12.0)

	init_agent(puzzle_board, start_pos, _get_role_color(), true, VisualStyle.HAND)
	_timer = randf_range(0.15, 0.55)
	_state = State.COOLDOWN


func _get_role_color() -> Color:
	match strategy:
		Strategy.BORDER:
			return COLOR_BORDER
		Strategy.ISLAND:
			if focus_hue_bucket >= 0 and focus_hue_bucket < JigsawGenerator.HUE_BUCKET_COLORS.size():
				return JigsawGenerator.HUE_BUCKET_COLORS[focus_hue_bucket].lerp(COLOR_ISLAND, 0.35)
			return COLOR_ISLAND
		_:
			return COLOR_SHAPE


func interrupt_piece(piece: PuzzlePiece) -> void:
	if _moving_cluster != null and piece in _moving_cluster.pieces:
		_moving_cluster.unreserve_all(self)
		_moving_cluster = null
	if my_island_cluster != null and piece in my_island_cluster.pieces and (my_island_cluster.size() == 1 or piece.current_plate != null):
		my_island_cluster = null
	super.interrupt_piece(piece)
	_target_cluster = null
	_anchor_piece_in_moving = null
	_was_from_plate = false
	_is_seeding_move = false
	_state = State.COOLDOWN
	_timer = 0.35
	set_ring_color(_get_role_color())


func reset_for_new_board() -> void:
	if _moving_cluster != null:
		_moving_cluster.unreserve_all(self)
	_moving_cluster = null
	_target_cluster = null
	_anchor_piece_in_moving = null
	my_island_cluster = null
	_was_from_plate = false
	_is_seeding_move = false
	release_all_reservations()
	_state = State.COOLDOWN
	_timer = randf_range(0.2, 0.7)
	set_ring_color(_get_role_color())


func _process(delta: float) -> void:
	var dt: float = delta * GameState.time_scale
	if dt <= 0.0 or board == null:
		return

	_animate_idle_visuals(dt)

	# Respect "Stop Automation" (manual solve mode) or "Stop on 1 piece left"
	if _handle_automation_pause():
		return

	var speed_mult: float = _get_effective_speed_mult()

	# Modo Blink-Teleport ("Ascended Mind"): las manos ascienden al perímetro de la mesa con aura psíquica
	# y lanzan haces hacia las piezas encastradas para mantener la pintura 100% despejada.
	if GameState.is_teleport_mode_active():
		set_ascended_visual(true)
		_step_ascended_orbit(dt)
		_process_teleport_mode(dt, speed_mult)
		return
	set_ascended_visual(false)

	var move_speed: float = 6.2 * speed_mult

	match _state:
		State.IDLE:
			_step_idle(dt)
		State.SEEKING:
			_step_seeking(dt, move_speed)
		State.CARRYING:
			_step_carrying(dt, move_speed, speed_mult)
		State.ATTEMPTING:
			_step_attempting(dt, speed_mult)
		State.FUMBLE_RETURN:
			_step_fumble_return(dt, move_speed, speed_mult)
		State.COOLDOWN:
			_step_cooldown(dt)


func _handle_automation_pause() -> bool:
	if not (GameState.automation_paused or (GameState.stop_at_one_left and board.clusters.size() <= 2)):
		return false
	if _moving_cluster != null:
		_reset_to_cooldown(0.25)
	return true


func _get_effective_speed_mult() -> float:
	var speed_mult: float = GameState.get_agent_speed_multiplier()
	if _was_from_plate and (_state == State.CARRYING or _state == State.ATTEMPTING):
		speed_mult *= 1.35
	return speed_mult


func _step_idle(dt: float) -> void:
	_idle_scan_cooldown -= dt
	if _idle_scan_cooldown > 0.0:
		return
	if _plan_next_human_move():
		_state = State.SEEKING
	else:
		_idle_scan_cooldown = randf_range(0.22, 0.45)
		_move_toward_xz(_home_patrol_pos, 2.4, dt)


func _step_seeking(dt: float, move_speed: float) -> void:
	if not _is_moving_valid():
		_reset_to_cooldown(0.25)
		return
	if _move_toward_xz(_anchor_piece_in_moving.position, move_speed, dt):
		if _anchor_piece_in_moving.current_plate != null:
			_anchor_piece_in_moving.current_plate.remove_piece(_anchor_piece_in_moving)
		_moving_cluster.set_lifted(true)
		set_ring_color(JigsawGenerator.HUE_BUCKET_COLORS[_anchor_piece_in_moving.hue_bucket] if strategy == Strategy.ISLAND else _get_role_color())
		_state = State.CARRYING


func _step_carrying(dt: float, move_speed: float, speed_mult: float) -> void:
	if not _is_moving_valid():
		_reset_to_cooldown(0.25)
		return
	var live_goal: Vector3 = _goal_world_pos
	var desired_rot: float = 0.0
	if not _is_seeding_move and _target_cluster != null and not _target_cluster.pieces.is_empty():
		desired_rot = _target_cluster.rotation_rad
		if _will_succeed:
			live_goal = _target_cluster.get_expected_world_pos_for(_anchor_piece_in_moving.col, _anchor_piece_in_moving.row)

	# Auto-rotación suave mientras lleva la pieza para que llegue alineada al encastre
	var rot_err: float = wrapf(desired_rot - _moving_cluster.rotation_rad, -PI, PI)
	if absf(rot_err) > 0.01:
		var rot_step: float = signf(rot_err) * minf(absf(rot_err), dt * 6.5 * speed_mult)
		_moving_cluster.rotate_by(rot_step, _anchor_piece_in_moving.position, true)

	var prev_x: float = position.x
	var prev_z: float = position.z
	var arrived: bool = _move_toward_xz(live_goal, move_speed, dt)
	_moving_cluster.translate_xz(Vector3(position.x - prev_x, 0.0, position.z - prev_z))
	_moving_cluster.translate_xz(Vector3(position.x - _anchor_piece_in_moving.position.x, 0.0, position.z - _anchor_piece_in_moving.position.z))

	if not arrived:
		return
	if _is_seeding_move:
		_moving_cluster.set_rotation_around_pivot(0.0, _anchor_piece_in_moving.position, false)
		_moving_cluster.unreserve_all(self)
		_moving_cluster = null
		_anchor_piece_in_moving = null
		_reset_to_cooldown(0.25 / maxf(speed_mult, 0.5))
	else:
		_timer = 0.20 / maxf(speed_mult, 0.5)
		_state = State.ATTEMPTING


func _step_attempting(dt: float, speed_mult: float) -> void:
	if not _is_moving_valid():
		_reset_to_cooldown(0.25)
		return
	_timer -= dt
	if not _will_succeed:
		var wig: float = sin(_timer * 50.0) * 0.07
		_anchor_piece_in_moving.position.x = position.x + wig
		set_ring_color(FUMBLE_COLOR)

	if _timer > 0.0:
		return
	if _will_succeed and _target_cluster != null and not _target_cluster.pieces.is_empty():
		_commit_merge(false)
		_reset_to_cooldown(0.45 / maxf(speed_mult, 0.5))
	else:
		_fumble_drop_pos = board.get_dispersed_scatter_pos()
		_state = State.FUMBLE_RETURN


func _step_fumble_return(dt: float, move_speed: float, speed_mult: float) -> void:
	if not _is_moving_valid():
		_reset_to_cooldown(0.3)
		return
	var arrived: bool = _move_toward_xz(_fumble_drop_pos, move_speed * 1.15, dt)
	_moving_cluster.translate_xz(Vector3(position.x - _anchor_piece_in_moving.position.x, 0.0, position.z - _anchor_piece_in_moving.position.z))
	if arrived:
		_moving_cluster.unreserve_all(self)
		_moving_cluster = null
		_target_cluster = null
		_anchor_piece_in_moving = null
		_reset_to_cooldown(0.55 / maxf(speed_mult, 0.5))


func _step_cooldown(dt: float) -> void:
	_timer -= dt
	if _timer <= 0.0:
		set_ring_color(_get_role_color())
		_state = State.IDLE


func _commit_merge(move_cursor_to_dest: bool) -> void:
	var target_cl: PuzzleCluster = _target_cluster
	var incoming_cl: PuzzleCluster = _moving_cluster
	_ensure_target_clear_of_box(target_cl, _anchor_piece_in_moving)
	var fx_pos: Vector3 = target_cl.get_expected_world_pos_for(_anchor_piece_in_moving.col, _anchor_piece_in_moving.row)
	if move_cursor_to_dest:
		position.x = fx_pos.x
		position.z = fx_pos.z
		set_ring_color(_get_role_color())
	if _is_ascended_visual:
		trigger_psychic_beam(fx_pos)
	else:
		trigger_hand_dip()
	incoming_cl.unreserve_all(self)
	_moving_cluster = null
	_target_cluster = null
	_anchor_piece_in_moving = null
	var merged: PuzzleCluster = board.merge_clusters(target_cl, incoming_cl, fx_pos, false)
	if strategy == Strategy.ISLAND:
		my_island_cluster = merged


func _clear_in_flight_physical_move() -> void:
	if _moving_cluster == null:
		return
	if _is_seeding_move and my_island_cluster != null and my_island_cluster == _moving_cluster and my_island_cluster.is_singleton():
		my_island_cluster = null
	_moving_cluster.unreserve_all(self)
	_moving_cluster = null
	_target_cluster = null
	_anchor_piece_in_moving = null
	_was_from_plate = false
	_is_seeding_move = false


func _step_ascended_orbit(dt: float) -> void:
	_orbit_angle = wrapf(_orbit_angle + dt * 0.42, 0.0, TAU)
	var half_t: Vector2 = GameState.get_table_dimensions() * 0.5
	var rx: float = maxf(half_t.x - 1.4, 8.0)
	var rz: float = maxf(half_t.y - 1.2, 6.0)
	var goal := Vector3(cos(_orbit_angle) * rx, position.y, sin(_orbit_angle) * rz)
	position.x = lerpf(position.x, goal.x, clampf(dt * 3.5, 0.0, 1.0))
	position.z = lerpf(position.z, goal.z, clampf(dt * 3.5, 0.0, 1.0))


## Modo Blink-Teleport ("Ascended Mind"): las manos orbitan el perímetro y mueven piezas con haces psíquicos.
## Por qué existe: con decenas de cursores y clasificadores moviendo clusters y rotando piezas
## en cada frame, el costo de transforms y el ruido visual se disparan; acá se libera cualquier
## reserva física previa y cada ciclo ejecuta el movimiento (o el fallo breve) de un tirón,
## manteniendo el FPS estable sin perder el ritmo ni el upgrade `overclocked_blink`.
func _process_teleport_mode(dt: float, speed_mult: float) -> void:
	# Limpia reservas físicas si justo acabamos de entrar en modo teleport
	_clear_in_flight_physical_move()

	_timer -= dt
	if _timer > 0.0:
		return

	if not _plan_next_human_move():
		_timer = randf_range(0.28, 0.55)
		return

	var base_cycle: float = 1.05 / maxf(speed_mult, 0.5)
	if GameState.has_research("overclocked_blink"):
		base_cycle *= 0.5
	if _was_from_plate:
		base_cycle /= 1.35

	if _is_seeding_move:
		if _anchor_piece_in_moving.current_plate != null:
			_anchor_piece_in_moving.current_plate.remove_piece(_anchor_piece_in_moving)
		trigger_psychic_beam(_goal_world_pos)
		board.move_cluster_to_world_pos(_moving_cluster, _anchor_piece_in_moving, _goal_world_pos)
		_moving_cluster.set_rotation_around_pivot(0.0, _anchor_piece_in_moving.position, true)
		_moving_cluster.unreserve_all(self)
		_moving_cluster = null
		_anchor_piece_in_moving = null
		_timer = base_cycle * 0.4
		return

	if _will_succeed and _target_cluster != null and not _target_cluster.pieces.is_empty():
		_commit_merge(false)
	else:
		# Fallo instantáneo en teleport: destella rojo en el encastre y suelta el señuelo
		position.x = _goal_world_pos.x
		position.z = _goal_world_pos.z
		set_ring_color(FUMBLE_COLOR)
		_moving_cluster.unreserve_all(self)
		_moving_cluster = null
		_target_cluster = null
		_anchor_piece_in_moving = null

	_timer = clampf(base_cycle, 0.10, 1.4)


func _is_moving_valid() -> bool:
	if _moving_cluster == null or _moving_cluster.pieces.is_empty():
		return false
	if _anchor_piece_in_moving == null or not is_instance_valid(_anchor_piece_in_moving):
		return false
	if _anchor_piece_in_moving.reserved_by != self:
		return false
	return true


## Planifica la próxima jugada del cursor respetando prioridad global de platos:
## 1. Primero intenta vaciar piezas ya ordenadas en Sorting Plates o en la bandeja de la caja
##    antes de buscar piezas sueltas (así el jugador ve recompensa real por clasificar, con +velocidad y precisión).
## 2. Si no hay match desde platos, aplica la estrategia del rol (`BORDER`, `ISLAND`, `SHAPE`).
## 3. Si su estrategia se quedó sin jugadas, recurre a `_plan_fallback_move()` sobre el bloque más grande.
func _plan_next_human_move() -> bool:
	if board.clusters.size() <= 1:
		return false
	if GameState.stop_at_one_left and board.clusters.size() <= 2:
		return false

	if my_island_cluster != null and my_island_cluster.pieces.is_empty():
		my_island_cluster = null

	# Prioridad Global 1: drenar platos de clasificación / fondo de caja ANTES de agarrar piezas sueltas
	var match_info: Dictionary = board.find_any_plated_frontier_match(self)

	if match_info.is_empty():
		match strategy:
			Strategy.BORDER:
				match_info = _plan_border_move(GameState.has_research("border_intuition"))
			Strategy.ISLAND:
				match_info = _plan_island_move(GameState.has_research("color_clustering"))
			Strategy.SHAPE:
				match_info = _plan_shape_move()

	if match_info.is_empty():
		match_info = _plan_fallback_move()

	return _commit_planned_move(match_info)


func _plan_border_move(smart_border: bool) -> Dictionary:
	var border_cl: PuzzleCluster = _find_border_cluster()
	if border_cl == null:
		var seed_p: PuzzlePiece = board.find_seed_piece(smart_border)
		if seed_p != null:
			_begin_seed_move(seed_p, _get_seed_dest(seed_p, PuzzleBoard.STARTER_ANCHOR))
			return {"seeded": true}
		return {}

	var match_info: Dictionary = {}
	if smart_border:
		match_info = board.find_frontier_match_for_cluster(border_cl, true, -1, self)
	if match_info.is_empty():
		match_info = board.find_frontier_match_for_cluster(border_cl, false, -1, self)
	if match_info.is_empty() and _is_hybrid_macro_bag():
		for cl in board.clusters:
			if cl == border_cl or not cl.is_border_cluster or board.is_cluster_bag_completed(cl):
				continue
			if _cluster_has_plated_or_boxed_piece(cl):
				continue
			if smart_border:
				match_info = board.find_frontier_match_for_cluster(cl, true, -1, self)
			if match_info.is_empty():
				match_info = board.find_frontier_match_for_cluster(cl, false, -1, self)
			if not match_info.is_empty():
				break
	return match_info


func _plan_island_move(smart_island: bool) -> Dictionary:
	if my_island_cluster != null and _is_hybrid_macro_bag() and board.is_cluster_bag_completed(my_island_cluster):
		my_island_cluster = null

	if my_island_cluster != null and my_island_cluster.is_singleton() and _is_piece_on_plate_or_box(my_island_cluster.pieces[0]):
		var stranded: PuzzlePiece = my_island_cluster.pieces[0]
		if stranded.is_available_for_agent():
			_begin_seed_move(stranded, _get_seed_dest(stranded, board.get_island_zone_pos(island_zone_index)))
			return {"seeded": true}
		my_island_cluster = null

	if my_island_cluster == null:
		var seed_res: Dictionary = _seed_new_island(smart_island)
		if not seed_res.is_empty():
			return seed_res

	if my_island_cluster == null:
		return {}

	var match_info: Dictionary = {}
	if smart_island:
		match_info = board.find_frontier_match_for_cluster(my_island_cluster, false, focus_hue_bucket, self)
	if match_info.is_empty():
		match_info = board.find_frontier_match_for_cluster(my_island_cluster, false, -1, self)
	if match_info.is_empty():
		my_island_cluster = null
	return match_info


func _seed_new_island(smart_island: bool) -> Dictionary:
	var desired_hue: int = focus_hue_bucket if smart_island else -1
	var seed_p: PuzzlePiece = board.find_seed_piece(false, desired_hue)
	if seed_p == null:
		focus_hue_bucket = (focus_hue_bucket + 1) % JigsawGenerator.HUE_BUCKET_NAMES.size()
		seed_p = board.find_seed_piece(false, -1)
	if seed_p == null:
		return {}

	var base_zone: Vector3 = _get_seed_dest(seed_p, board.get_island_zone_pos(island_zone_index))
	var zone_pos: Vector3 = _nudge_clear_of_plates(base_zone, seed_p)
	my_island_cluster = seed_p.cluster
	if _is_piece_on_plate_or_box(seed_p) or seed_p.position.distance_to(zone_pos) > 2.5:
		_begin_seed_move(seed_p, zone_pos)
		return {"seeded": true}
	return {}


func _plan_shape_move() -> Dictionary:
	if _is_hybrid_macro_bag():
		var bag_match: Dictionary = _find_macro_bag_cluster_match()
		if not bag_match.is_empty():
			return bag_match
	else:
		var main_cl: PuzzleCluster = board.get_largest_cluster()
		if main_cl != null:
			return board.find_frontier_match_for_cluster(main_cl, false, -1, self)
	var seed_p: PuzzlePiece = board.find_seed_piece(false, -1)
	if seed_p == null:
		return {}
	if _should_seed_piece_to_zone(seed_p):
		_begin_seed_move(seed_p, _get_seed_dest(seed_p, PuzzleBoard.STARTER_ANCHOR))
		return {"seeded": true}
	return board.find_frontier_match_for_cluster(seed_p.cluster, false, -1, self)


func _plan_fallback_move() -> Dictionary:
	if _is_hybrid_macro_bag():
		var bag_match: Dictionary = _find_macro_bag_cluster_match()
		if not bag_match.is_empty():
			return bag_match
	else:
		var fallback_cl: PuzzleCluster = board.get_largest_cluster()
		if fallback_cl != null:
			var match_info: Dictionary = board.find_frontier_match_for_cluster(fallback_cl, false, -1, self)
			if not match_info.is_empty():
				return match_info
	var any_seed: PuzzlePiece = board.find_seed_piece(false, -1)
	if any_seed == null:
		return {}
	if _should_seed_piece_to_zone(any_seed):
		_begin_seed_move(any_seed, _get_seed_dest(any_seed, PuzzleBoard.STARTER_ANCHOR))
		return {"seeded": true}
	return board.find_frontier_match_for_cluster(any_seed.cluster, false, -1, self)


func _is_hybrid_macro_bag() -> bool:
	return board != null and board.is_macro_bag_mode() and GameState.is_hybrid_human_gate_active()


func _get_seed_dest(seed_p: PuzzlePiece, default_dest: Vector3) -> Vector3:
	if _is_hybrid_macro_bag() and seed_p != null:
		return board.get_bag_zone_pos(seed_p.bag_id)
	return default_dest


func _should_seed_piece_to_zone(seed_p: PuzzlePiece) -> bool:
	if _is_piece_on_plate_or_box(seed_p):
		return true
	if _is_hybrid_macro_bag() and seed_p != null:
		var zone_pos: Vector3 = _nudge_clear_of_plates(board.get_bag_zone_pos(seed_p.bag_id), seed_p)
		return seed_p.position.distance_to(zone_pos) > 2.5
	return false


func _find_macro_bag_cluster_match() -> Dictionary:
	var multi: Array[PuzzleCluster] = []
	for cl in board.clusters:
		if cl.size() > 1 and not board.is_cluster_bag_completed(cl) and not _cluster_has_plated_or_boxed_piece(cl):
			multi.append(cl)
	multi.sort_custom(func(a: PuzzleCluster, b: PuzzleCluster) -> bool: return a.size() > b.size())
	for cl in multi:
		var match_info: Dictionary = board.find_frontier_match_for_cluster(cl, false, -1, self)
		if not match_info.is_empty():
			return match_info
	return {}


func _commit_planned_move(match_info: Dictionary) -> bool:
	if match_info.is_empty():
		return false
	if match_info.get("seeded", false):
		return true

	var real_piece: PuzzlePiece = match_info["piece"]
	var target_cl: PuzzleCluster = match_info["anchor_cluster"]
	_was_from_plate = bool(match_info["from_plate"])
	_is_seeding_move = false

	var acc: float = GameState.get_cursor_base_accuracy()
	if _was_from_plate:
		acc = minf(acc + GameState.get_cursor_plate_accuracy_bonus(), 0.99)
	_will_succeed = randf() <= acc

	if _will_succeed:
		_anchor_piece_in_moving = real_piece
		_moving_cluster = real_piece.cluster
		_target_cluster = target_cl
		_goal_world_pos = match_info["target_world_pos"]
	else:
		var decoy: PuzzlePiece = board.find_lookalike_piece(real_piece, strategy == Strategy.SHAPE)
		_anchor_piece_in_moving = decoy
		_moving_cluster = decoy.cluster
		_target_cluster = target_cl
		_goal_world_pos = match_info["target_world_pos"] + Vector3(randf_range(-0.22, 0.22), 0.0, randf_range(-0.22, 0.22))

	_moving_cluster.reserve_all(self)
	return true


func _begin_seed_move(seed_piece: PuzzlePiece, dest_world: Vector3) -> bool:
	_is_seeding_move = true
	_will_succeed = true
	_was_from_plate = seed_piece.get_plate_bonus_active()
	_anchor_piece_in_moving = seed_piece
	_moving_cluster = seed_piece.cluster
	_target_cluster = null
	_goal_world_pos = _nudge_clear_of_plates(dest_world, seed_piece)
	_moving_cluster.reserve_all(self)
	return true


## Corre el cluster destino si el encastre caería debajo de la tapa o base de la caja.
## Regla sagrada: nunca mueve `main_blob` una vez que el jugador lo acomodó/ancló manualmente.
func _ensure_target_clear_of_box(target_cl: PuzzleCluster, anchor_piece: PuzzlePiece) -> void:
	if board == null or target_cl == null or anchor_piece == null:
		return
	if target_cl == board.main_blob and board.main_blob_player_anchored:
		return
	if target_cl.is_any_reserved_or_dragged(self):
		return
	var dest_pos: Vector3 = target_cl.get_expected_world_pos_for(anchor_piece.col, anchor_piece.row)

	# Evita tanto la tapa (`PuzzleBox`) como la bandeja abierta (`PuzzleBoxBottom`)
	var blockers: Array[Dictionary] = []
	if board.puzzle_box != null:
		blockers.append({"pos": board.puzzle_box.position, "size": board.puzzle_box.box_size, "node": board.puzzle_box})
	if board.puzzle_box_bottom != null:
		blockers.append({"pos": board.puzzle_box_bottom.position, "size": board.puzzle_box_bottom.plate_size, "node": board.puzzle_box_bottom})

	var hit_blocker: Dictionary = {}
	for blk in blockers:
		var node = blk["node"]
		if node.contains_point_with_margin(dest_pos, 0.30):
			hit_blocker = blk
			break
	if hit_blocker.is_empty():
		return

	var b_pos: Vector3 = hit_blocker["pos"]
	var b_size: Vector2 = hit_blocker["size"]
	var b_node = hit_blocker["node"]
	var max_bound: Vector2 = GameState.get_table_dimensions() * 0.5 - Vector2(2.0, 2.0)
	var half_x: float = b_size.x * 0.5 + 0.45
	var half_z: float = b_size.y * 0.5 + 0.45
	var deltas: Array[Vector3] = [
		Vector3((b_pos.x - half_x) - dest_pos.x, 0.0, 0.0),
		Vector3((b_pos.x + half_x) - dest_pos.x, 0.0, 0.0),
		Vector3(0.0, 0.0, (b_pos.z - half_z) - dest_pos.z),
		Vector3(0.0, 0.0, (b_pos.z + half_z) - dest_pos.z),
	]

	var best_delta: Vector3 = Vector3.ZERO
	var best_score: float = INF
	for d in deltas:
		var moved_dest: Vector3 = dest_pos + d
		if absf(moved_dest.x) > max_bound.x or absf(moved_dest.z) > max_bound.y:
			continue
		var buried_after: int = 0
		for p in target_cl.pieces:
			if b_node.contains_point_with_margin(p.position + d, 0.25):
				buried_after += 1
		var score: float = d.length() + float(buried_after) * 100.0
		if score < best_score:
			best_score = score
			best_delta = d

	if best_score < INF and best_delta.length_squared() > 0.0001:
		target_cl.translate_xz(best_delta)


func _is_piece_on_plate_or_box(p: PuzzlePiece) -> bool:
	if p == null or not is_instance_valid(p):
		return false
	if p.current_plate != null:
		return true
	if board != null and board.puzzle_box != null and board.puzzle_box.contains_point_with_margin(p.position, 0.8):
		return true
	if board != null and board.puzzle_box_bottom != null and board.puzzle_box_bottom.contains_point_with_margin(p.position, 0.8):
		return true
	return false


func _is_point_inside_plate(pt: Vector3, pl: SortingPlate, margin: float = 0.8) -> bool:
	if pl == null or not is_instance_valid(pl):
		return false
	if pl is PuzzleBoxBottom:
		return (pl as PuzzleBoxBottom).contains_point_with_margin(pt, margin)
	if pl.contains_world_point(pt):
		return true
	var half_x: float = (pl.plate_size.x * pl.scale.x) * 0.5 + margin
	var half_z: float = (pl.plate_size.y * pl.scale.z) * 0.5 + margin
	return absf(pt.x - pl.position.x) <= half_x and absf(pt.z - pl.position.z) <= half_z


func _is_point_clear_of_all_plates(pt: Vector3, margin: float = 0.8) -> bool:
	if board == null:
		return true
	if board.puzzle_box != null and board.puzzle_box.contains_point_with_margin(pt, margin):
		return false
	for pl in board.get_all_plates():
		if _is_point_inside_plate(pt, pl, margin):
			return false
	return true


func _nudge_clear_of_plates(dest: Vector3, seed_piece: PuzzlePiece = null) -> Vector3:
	var max_bound: Vector2 = GameState.get_table_dimensions() * 0.5 - Vector2(2.0, 2.0)
	var clamped := Vector3(
		clampf(dest.x, -max_bound.x, max_bound.x),
		dest.y,
		clampf(dest.z, -max_bound.y, max_bound.y)
	)
	if board == null or _is_point_clear_of_all_plates(clamped, 0.8):
		return clamped

	var grow_dir := Vector2.ZERO
	if seed_piece != null:
		grow_dir = Vector2(
			float(board.cols - 1) * 0.5 - float(seed_piece.col),
			float(board.rows - 1) * 0.5 - float(seed_piece.row)
		)

	var edge_res: Dictionary = _best_plate_edge_candidate(clamped, max_bound, grow_dir)
	if edge_res["found"]:
		return edge_res["pos"]

	return _find_clear_ring_pos(clamped, max_bound)


func _best_plate_edge_candidate(clamped: Vector3, max_bound: Vector2, grow_dir: Vector2) -> Dictionary:
	var best_pt: Vector3 = clamped
	var best_score: float = INF
	var pad: float = 0.95

	for pl in board.get_all_plates():
		if pl == null or not is_instance_valid(pl):
			continue
		var sz: Vector2 = pl.plate_size
		var half_x: float = (sz.x * pl.scale.x) * 0.5 + pad
		var half_z: float = (sz.y * pl.scale.z) * 0.5 + pad
		var candidates: Array[Vector3] = [
			Vector3(pl.position.x - half_x, clamped.y, clamped.z),
			Vector3(pl.position.x + half_x, clamped.y, clamped.z),
			Vector3(clamped.x, clamped.y, pl.position.z - half_z),
			Vector3(clamped.x, clamped.y, pl.position.z + half_z),
			Vector3(pl.position.x - half_x, clamped.y, pl.position.z - half_z),
			Vector3(pl.position.x + half_x, clamped.y, pl.position.z - half_z),
			Vector3(pl.position.x - half_x, clamped.y, pl.position.z + half_z),
			Vector3(pl.position.x + half_x, clamped.y, pl.position.z + half_z),
		]
		for cand in candidates:
			if absf(cand.x) > max_bound.x or absf(cand.z) > max_bound.y:
				continue
			if not _is_point_clear_of_all_plates(cand, 0.8):
				continue
			var score: float = _score_plate_candidate(cand, clamped, grow_dir)
			if score < best_score:
				best_score = score
				best_pt = cand

	return {"found": best_score < INF, "pos": best_pt}


func _score_plate_candidate(cand: Vector3, clamped: Vector3, grow_dir: Vector2) -> float:
	var score: float = Vector2(cand.x - clamped.x, cand.z - clamped.z).length_squared()
	if grow_dir.length_squared() > 0.01 and board.puzzle_box != null:
		var out_vec := Vector2(cand.x - board.puzzle_box.position.x, cand.z - board.puzzle_box.position.z)
		if out_vec.dot(grow_dir) < 0.0:
			score += 100.0
	return score


func _find_clear_ring_pos(clamped: Vector3, max_bound: Vector2) -> Vector3:
	var best_pt: Vector3 = clamped
	var best_score: float = INF
	for ring in range(1, 10):
		var radius: float = float(ring) * 1.5
		for step in range(16):
			var ang: float = (float(step) / 16.0) * TAU
			var cand := Vector3(
				clampf(clamped.x + cos(ang) * radius, -max_bound.x, max_bound.x),
				clamped.y,
				clampf(clamped.z + sin(ang) * radius, -max_bound.y, max_bound.y)
			)
			if _is_point_clear_of_all_plates(cand, 0.8):
				var d2: float = Vector2(cand.x - clamped.x, cand.z - clamped.z).length_squared()
				if d2 < best_score:
					best_score = d2
					best_pt = cand
		if best_score < INF:
			return best_pt
	return clamped


func _is_singleton_blocked(cl: PuzzleCluster, p: PuzzlePiece) -> bool:
	if p.is_face_down or cl.is_any_reserved_or_dragged(self):
		return true
	if board == null or _is_piece_on_plate_or_box(p):
		return true
	for nb in board.get_neighbors(p):
		if not nb.is_face_down and nb.cluster != null and not nb.cluster.is_any_reserved_or_dragged(self):
			return false
	return true


func _cluster_has_plated_or_boxed_piece(cl: PuzzleCluster) -> bool:
	if cl == null or cl.pieces.is_empty():
		return true
	for p in cl.pieces:
		if p.current_plate != null:
			return true
		if cl.is_singleton() and _is_singleton_blocked(cl, p):
			return true
	return false


func _find_border_cluster() -> PuzzleCluster:
	var skip_completed: bool = _is_hybrid_macro_bag()
	if board.main_blob != null and not board.main_blob.pieces.is_empty() and board.main_blob.is_border_cluster:
		if not (skip_completed and board.is_cluster_bag_completed(board.main_blob)) and not _cluster_has_plated_or_boxed_piece(board.main_blob):
			return board.main_blob
	var best: PuzzleCluster = null
	for cl in board.clusters:
		if not cl.is_border_cluster:
			continue
		if skip_completed and board.is_cluster_bag_completed(cl):
			continue
		if _cluster_has_plated_or_boxed_piece(cl):
			continue
		if best == null or cl.size() > best.size():
			best = cl
	return best


func _reset_to_cooldown(delay: float) -> void:
	if _moving_cluster != null:
		_moving_cluster.unreserve_all(self)
	_moving_cluster = null
	_target_cluster = null
	_anchor_piece_in_moving = null
	release_all_reservations()
	_was_from_plate = false
	_is_seeding_move = false
	_timer = delay
	_state = State.COOLDOWN
