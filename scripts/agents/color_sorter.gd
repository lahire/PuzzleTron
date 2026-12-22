## Agente clasificador visible: junta piezas sueltas boca arriba y las lleva primero
## a un `SortingPlate` compatible (si hay espacio) o, si no, a la pila de color sobre la mesa.
##
## Máquina de estados (FSM) en modo físico:
## `IDLE` (busca pieza sin clasificar o vuelve a `_home_pos`) -> `SEEKING` (viaja y reserva `target_piece`)
## -> `CARRYING` (la levanta, re-chequea destino por si el plato se llenó en el camino y la deposita)
## -> `COOLDOWN` (espera breve antes de volver a `IDLE`).
class_name ColorSorter
extends TableAgent

enum State { IDLE, SEEKING, CARRYING, COOLDOWN }

const BASE_COLOR: Color = Color(0.76, 0.44, 0.84)

var _state: State = State.IDLE
var _timer: float = 0.0
var _idle_scan_cooldown: float = 0.0
var _dest_plate: SortingPlate = null
var _dest_pos: Vector3 = Vector3.ZERO
var _home_pos: Vector3 = Vector3.ZERO


func setup_sorter(puzzle_board: PuzzleBoard, start_pos: Vector3) -> void:
	_home_pos = start_pos
	init_agent(puzzle_board, start_pos, BASE_COLOR, false)
	_timer = randf_range(0.15, 0.5)
	_state = State.COOLDOWN


func interrupt_piece(piece: PuzzlePiece) -> void:
	super.interrupt_piece(piece)
	_dest_plate = null
	_state = State.COOLDOWN
	_timer = 0.35
	set_ring_color(BASE_COLOR)


func reset_for_new_board() -> void:
	release_all_reservations()
	_dest_plate = null
	_state = State.COOLDOWN
	_timer = randf_range(0.2, 0.6)
	set_ring_color(BASE_COLOR)


func _process(delta: float) -> void:
	var dt: float = delta * GameState.time_scale
	if dt <= 0.0 or board == null:
		return

	_animate_idle_visuals(dt)

	if GameState.automation_paused:
		if held_piece != null or target_piece != null:
			_reset_to_cooldown(0.25)
		return

	var speed_mult: float = GameState.get_sorter_speed_multiplier()

	if GameState.is_teleport_mode_active():
		_process_teleport_mode(dt, speed_mult)
		return

	var move_speed: float = 9.5 * speed_mult

	match _state:
		State.IDLE:
			_step_idle(dt)
		State.SEEKING:
			_step_seeking(dt, move_speed)
		State.CARRYING:
			_step_carrying(dt, move_speed, speed_mult)
		State.COOLDOWN:
			_step_cooldown(dt)


## Modo Blink-Teleport del clasificador: reemplaza el viaje continuo (`SEEKING`/`CARRYING`)
## por teletransportes temporizados cuando hay muchos helpers en mesa.
## Así evitamos mover decenas de piezas por frame y mantenemos buen FPS, respetando `overclocked_blink`
## y la prioridad de `SortingPlate` sobre las pilas sueltas.
func _process_teleport_mode(dt: float, speed_mult: float) -> void:
	if held_piece != null or target_piece != null:
		release_all_reservations()
		_dest_plate = null
	_timer -= dt
	if _timer > 0.0:
		return
	var cand: PuzzlePiece = board.get_unsorted_piece_for_sorter(position)
	if cand == null:
		set_ring_color(BASE_COLOR)
		_timer = randf_range(0.18, 0.32)
		return
	var plate: SortingPlate = board.find_best_plate_for_hue(cand.hue_bucket)
	var use_plate: bool = plate != null and plate.has_space()
	var dest: Vector3 = plate.get_next_slot_world_pos() if use_plate else board.get_color_pile_pos(cand.hue_bucket)
	position.x = dest.x
	position.z = dest.z
	set_ring_color(cand.dominant_color)
	_place_piece_at_xz(cand, dest)
	if use_plate:
		plate.add_piece(cand)
	else:
		cand.is_sorted_in_pile = true
	cand.position.y = cand.base_y
	cand.trigger_snap_flash()
	cand.wake_animation()
	var blink_scale: float = 0.5 if GameState.has_research("overclocked_blink") else 1.0
	_timer = clampf((0.28 * blink_scale) / maxf(speed_mult, 0.5), 0.04, 0.45)


func _step_idle(dt: float) -> void:
	_idle_scan_cooldown -= dt
	if _idle_scan_cooldown > 0.0:
		return
	var candidate: PuzzlePiece = board.get_unsorted_piece_for_sorter(position)
	if candidate != null:
		target_piece = candidate
		target_piece.reserved_by = self
		set_ring_color(candidate.dominant_color)
		_state = State.SEEKING
	else:
		_idle_scan_cooldown = randf_range(0.22, 0.42)
		set_ring_color(BASE_COLOR)
		_move_toward_xz(_home_pos, 3.2, dt)


func _step_seeking(dt: float, move_speed: float) -> void:
	if not is_instance_valid(target_piece) or target_piece.is_face_down or target_piece.is_in_connected_cluster() or target_piece.reserved_by != self:
		_reset_to_cooldown(0.18)
		return
	if not _move_toward_xz(target_piece.position, move_speed, dt):
		return
	held_piece = target_piece
	held_piece.set_lifted(true)
	_dest_plate = board.find_best_plate_for_hue(held_piece.hue_bucket)
	if _dest_plate != null and _dest_plate.has_space():
		_dest_pos = _dest_plate.get_next_slot_world_pos()
	else:
		_dest_plate = null
		_dest_pos = board.get_color_pile_pos(held_piece.hue_bucket)
	_state = State.CARRYING


func _step_carrying(dt: float, move_speed: float, speed_mult: float) -> void:
	if not is_instance_valid(held_piece) or held_piece.is_in_connected_cluster() or held_piece.reserved_by != self:
		_reset_to_cooldown(0.18)
		return
	_refresh_carry_destination()
	var arrived: bool = _move_toward_xz(_dest_pos, move_speed, dt)
	_place_piece_at_xz(held_piece, position)
	if not arrived:
		return
	_finish_carrying_drop()
	_reset_to_cooldown(0.18 / maxf(speed_mult, 0.5))


func _step_cooldown(dt: float) -> void:
	_timer -= dt
	if _timer <= 0.0:
		set_ring_color(BASE_COLOR)
		_state = State.IDLE


## Si el plato elegido se llenó mientras viajábamos hacia él, busca otro plato libre del mismo tono
## o cae a la pila de color en la mesa antes de soltar la pieza.
func _refresh_carry_destination() -> void:
	if _dest_plate == null or not is_instance_valid(_dest_plate):
		return
	if _dest_plate.has_space():
		_dest_pos = _dest_plate.get_next_slot_world_pos()
		return
	_dest_plate = board.find_best_plate_for_hue(held_piece.hue_bucket)
	if _dest_plate != null and _dest_plate.has_space():
		_dest_pos = _dest_plate.get_next_slot_world_pos()
	else:
		_dest_pos = board.get_color_pile_pos(held_piece.hue_bucket)


func _finish_carrying_drop() -> void:
	if _dest_plate != null and is_instance_valid(_dest_plate) and _dest_plate.has_space():
		var slot_pos: Vector3 = _dest_plate.get_next_slot_world_pos()
		_place_piece_at_xz(held_piece, slot_pos)
		_dest_plate.add_piece(held_piece)
	else:
		held_piece.is_sorted_in_pile = true

	held_piece.set_lifted(false)
	held_piece.reserved_by = null
	held_piece = null
	target_piece = null
	_dest_plate = null


func _place_piece_at_xz(piece: PuzzlePiece, dest: Vector3) -> void:
	# Si es singleton, usa place_singleton_at para re-sincronizar origin_world_pos y evitar el bug del vacío
	if piece.cluster != null and piece.cluster.is_singleton():
		piece.cluster.place_singleton_at(piece, dest, 0.0)
	else:
		piece.position.x = dest.x
		piece.position.z = dest.z


func _reset_to_cooldown(delay: float) -> void:
	release_all_reservations()
	_dest_plate = null
	_timer = delay
	_state = State.COOLDOWN
