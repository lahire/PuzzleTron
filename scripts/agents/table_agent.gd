class_name TableAgent
extends Node3D

## Clase base para los agentes autónomos 3D visibles sobre la mesa (`AutoCursor`, `ColorSorter` y `PieceFlipper`).
## Construye su geometría procedural, gestiona colores cosméticos, movimiento en el plano XZ y reservas de piezas.

var board: PuzzleBoard
var held_piece: PuzzlePiece = null
var target_piece: PuzzlePiece = null

var _body_mesh: MeshInstance3D
var _ring_mesh: MeshInstance3D
var _accent_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _base_role_color: Color = Color.WHITE
var _bob_time: float = 0.0


## Construye la malla procedural del agente (cono puntero si `is_pointer` es `true`, octaedro si es `false`) y su aro luminoso en la mesa.
func init_agent(puzzle_board: PuzzleBoard, start_pos: Vector3, base_color: Color, is_pointer: bool) -> void:
	board = puzzle_board
	_base_role_color = base_color
	position = Vector3(start_pos.x, 0.55, start_pos.z)
	_bob_time = randf() * TAU

	var effective_col: Color = _resolve_cosmetic_color(base_color)
	_accent_mat = StandardMaterial3D.new()
	_accent_mat.albedo_color = effective_col
	_accent_mat.emission_enabled = true
	_accent_mat.emission = effective_col * 0.55
	_accent_mat.roughness = 0.25
	_accent_mat.metallic = 0.25

	_body_mesh = MeshInstance3D.new()
	if is_pointer:
		# Cono invertido estilo cursor flotante sobre la mesa.
		var cone := CylinderMesh.new()
		cone.top_radius = 0.17
		cone.bottom_radius = 0.015
		cone.height = 0.42
		cone.radial_segments = 6
		_body_mesh.mesh = cone
		_body_mesh.position = Vector3(0.0, 0.22, 0.0)
	else:
		# Esfera de 6 segmentos y 2 anillos que forma un octaedro/diamante para el resto de los agentes.
		var sphere := SphereMesh.new()
		sphere.radius = 0.18
		sphere.height = 0.36
		sphere.radial_segments = 6
		sphere.rings = 2
		_body_mesh.mesh = sphere
		_body_mesh.position = Vector3(0.0, 0.24, 0.0)

	_body_mesh.material_override = _accent_mat
	add_child(_body_mesh)

	# Aro luminoso a ras de la mesa debajo del agente para marcar su posición real en XZ.
	_ring_mesh = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.18
	torus.outer_radius = 0.24
	torus.rings = 20
	torus.ring_segments = 8
	_ring_mesh.mesh = torus
	_ring_mesh.position = Vector3(0.0, -0.45, 0.0)

	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = base_color
	_ring_mat.emission_enabled = true
	_ring_mat.emission = base_color * 0.7
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.albedo_color.a = 0.72
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)


## Hace flotar y girar suavemente el cuerpo del agente manteniendo el aro anclado cerca de la mesa.
func _animate_idle_visuals(scaled_dt: float) -> void:
	_bob_time += scaled_dt * 3.4
	if _body_mesh != null:
		_body_mesh.position.y = 0.22 + sin(_bob_time) * 0.055
		_body_mesh.rotation.y += scaled_dt * 1.4
	if _ring_mesh != null:
		# Compensamos -position.y para que el halo quede siempre a 0.04 sobre la mesa aunque el nodo padre esté elevado.
		_ring_mesh.position.y = -position.y + 0.04


func set_ring_color(col: Color) -> void:
	if _ring_mat != null:
		var eff: Color = _resolve_cosmetic_color(col)
		_ring_mat.albedo_color = Color(eff.r, eff.g, eff.b, 0.78)
		_ring_mat.emission = eff * 0.8


func refresh_cosmetic_colors() -> void:
	var eff: Color = _resolve_cosmetic_color(_base_role_color)
	if _accent_mat != null:
		_accent_mat.albedo_color = eff
		_accent_mat.emission = eff * 0.55
	set_ring_color(_base_role_color)


## Mezcla el color base del rol con la paleta cosmética activa (78% hacia el tinte) para conservar algo de identidad visual.
func _resolve_cosmetic_color(fallback_col: Color) -> Color:
	var pal: Dictionary = GameState.HELPER_PALETTES.get(GameState.active_helper_palette, {})
	if bool(pal.get("override", false)):
		var tint: Color = pal.get("tint", fallback_col)
		return fallback_col.lerp(tint, 0.78)
	return fallback_col


## Mueve el agente en el plano XZ hacia `goal_xz` a velocidad `speed`; devuelve `true` al llegar dentro del umbral.
func _move_toward_xz(goal_xz: Vector3, speed: float, dt: float) -> bool:
	# Ojo: Vector2 usa (.x, .y), así que acá goal_xz.z pasa a .y y al asignar vuelve a position.z.
	var cur := Vector2(position.x, position.z)
	var dst := Vector2(goal_xz.x, goal_xz.z)
	var dist: float = cur.distance_to(dst)
	if dist <= speed * dt or dist < 0.04:
		position.x = goal_xz.x
		position.z = goal_xz.z
		return true
	var next_2d: Vector2 = cur.move_toward(dst, speed * dt)
	position.x = next_2d.x
	position.z = next_2d.y
	return false


## Interrumpe el trabajo sobre `piece` (p. ej. si la agarra el jugador) y limpia su reserva y estado levantado.
func interrupt_piece(piece: PuzzlePiece) -> void:
	if target_piece == piece:
		target_piece = null
	if held_piece == piece:
		held_piece = null
	if is_instance_valid(piece) and piece.reserved_by == self:
		piece.reserved_by = null
		piece.set_lifted(false)


## Suelta `held_piece` y `target_piece` validando `is_instance_valid` y que pertenezcan a este agente para no pisar reservas ajenas.
func release_all_reservations() -> void:
	if is_instance_valid(held_piece) and held_piece.reserved_by == self:
		held_piece.reserved_by = null
		held_piece.set_lifted(false)
	if is_instance_valid(target_piece) and target_piece.reserved_by == self:
		target_piece.reserved_by = null
		target_piece.set_lifted(false)
	held_piece = null
	target_piece = null
