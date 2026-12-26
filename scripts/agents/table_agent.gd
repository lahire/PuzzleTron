class_name TableAgent
extends Node3D

## Clase base para los agentes autónomos 3D visibles sobre la mesa (`AutoCursor`, `ColorSorter` y `PieceFlipper`).
## Construye siluetas 3D diferenciadas por rol (mano enguantada para `AutoCursor`, ojo flotante para `ColorSorter`,
## paleta giratoria para `PieceFlipper`) y soporta modo "Ascended Mind" con aura y arco psíquico en Blink.

enum VisualStyle { HAND, EYE, FLIPPER }

var board: PuzzleBoard
var held_piece: PuzzlePiece = null
var target_piece: PuzzlePiece = null

var _body_root: Node3D
var _body_mesh: MeshInstance3D
var _ring_mesh: MeshInstance3D
var _ascended_aura: MeshInstance3D
var _beam_mesh: MeshInstance3D
var _accent_mat: StandardMaterial3D
var _glove_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _aura_mat: StandardMaterial3D
var _beam_mat: StandardMaterial3D
var _base_role_color: Color = Color.WHITE
var _visual_style: int = VisualStyle.HAND
var _bob_time: float = 0.0
var _dip_timer: float = 0.0
var _beam_timer: float = 0.0
var _beam_cooldown: float = 0.0
var _is_ascended_visual: bool = false

const BEAM_DURATION_SEC: float = 0.13
const BEAM_MAX_ALPHA: float = 0.28
const BEAM_COOLDOWN_SEC: float = 0.65


## Construye la silueta 3D del agente según su rol, su aro en mesa y el aura/arco psíquico para modo Blink.
func init_agent(puzzle_board: PuzzleBoard, start_pos: Vector3, base_color: Color, is_pointer: bool, style_override: int = -1) -> void:
	board = puzzle_board
	_base_role_color = base_color
	_visual_style = style_override if style_override >= 0 else (VisualStyle.HAND if is_pointer else VisualStyle.EYE)
	position = Vector3(start_pos.x, 0.55, start_pos.z)
	_bob_time = randf() * TAU

	var effective_col: Color = _resolve_cosmetic_color(base_color)
	_accent_mat = StandardMaterial3D.new()
	_accent_mat.albedo_color = effective_col
	_accent_mat.emission_enabled = true
	_accent_mat.emission = effective_col * 0.45
	_accent_mat.roughness = 0.30
	_accent_mat.metallic = 0.22

	_body_root = Node3D.new()
	_body_root.position = Vector3(0.0, 0.24, 0.0)
	add_child(_body_root)

	match _visual_style:
		VisualStyle.HAND:
			_build_gloved_hand_visual()
		VisualStyle.FLIPPER:
			_build_flipper_paddle_visual()
		_:
			_build_floating_eye_visual()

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
	_ring_mat.albedo_color = Color(effective_col.r, effective_col.g, effective_col.b, 0.72)
	_ring_mat.emission_enabled = true
	_ring_mat.emission = effective_col * 0.7
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mesh.material_override = _ring_mat
	add_child(_ring_mesh)

	# Aura vertical psíquica (solo visible en modo Blink "Ascended Mind")
	_ascended_aura = MeshInstance3D.new()
	var aura_torus := TorusMesh.new()
	aura_torus.inner_radius = 0.30
	aura_torus.outer_radius = 0.35
	aura_torus.rings = 20
	aura_torus.ring_segments = 8
	_ascended_aura.mesh = aura_torus
	_ascended_aura.rotation_degrees.x = 70.0
	_ascended_aura.visible = false
	_aura_mat = StandardMaterial3D.new()
	_aura_mat.albedo_color = Color(effective_col.r, effective_col.g, effective_col.b, 0.65)
	_aura_mat.emission_enabled = true
	_aura_mat.emission = effective_col * 1.1
	_aura_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_aura_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ascended_aura.material_override = _aura_mat
	_body_root.add_child(_ascended_aura)

	# Haz psíquico sutil y breve desde la mano ascendida hasta la pieza encastrada (muy fino y con cooldown para no ensuciar la vista)
	_beam_mesh = MeshInstance3D.new()
	var beam_cyl := CylinderMesh.new()
	beam_cyl.top_radius = 0.008
	beam_cyl.bottom_radius = 0.005
	beam_cyl.height = 1.0
	beam_cyl.radial_segments = 6
	_beam_mesh.mesh = beam_cyl
	_beam_mesh.visible = false
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.albedo_color = Color(effective_col.r, effective_col.g, effective_col.b, BEAM_MAX_ALPHA)
	_beam_mat.emission_enabled = true
	_beam_mat.emission = effective_col * 0.85
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mesh.material_override = _beam_mat
	add_child(_beam_mesh)


## Construye una mano 3D estilizada tipo cursor de guante (palma, índice extendido, dedos, pulgar y puño dorado).
func _build_gloved_hand_visual() -> void:
	_glove_mat = StandardMaterial3D.new()
	_glove_mat.albedo_color = Color(0.94, 0.92, 0.88)
	_glove_mat.roughness = 0.35
	_glove_mat.emission_enabled = true
	_glove_mat.emission = _resolve_cosmetic_color(_base_role_color) * 0.22

	var hand_pivot := Node3D.new()
	hand_pivot.rotation_degrees = Vector3(32.0, 0.0, 0.0) # Inclinada hacia la mesa como cursor agarrando
	_body_root.add_child(hand_pivot)

	# Palma
	_body_mesh = MeshInstance3D.new()
	var palm := BoxMesh.new()
	palm.size = Vector3(0.24, 0.08, 0.24)
	_body_mesh.mesh = palm
	_body_mesh.material_override = _glove_mat
	hand_pivot.add_child(_body_mesh)

	# Dedo índice señalando hacia adelante (-Z)
	var idx_finger := MeshInstance3D.new()
	var idx_box := BoxMesh.new()
	idx_box.size = Vector3(0.065, 0.065, 0.22)
	idx_finger.mesh = idx_box
	idx_finger.position = Vector3(-0.075, -0.01, -0.20)
	idx_finger.material_override = _glove_mat
	hand_pivot.add_child(idx_finger)

	# 3 dedos semicerrados al lado del índice
	for fi in range(3):
		var f_mesh := MeshInstance3D.new()
		var f_box := BoxMesh.new()
		f_box.size = Vector3(0.052, 0.075, 0.11)
		f_mesh.mesh = f_box
		f_mesh.position = Vector3(-0.005 + float(fi) * 0.056, -0.025, -0.13)
		f_mesh.material_override = _glove_mat
		hand_pivot.add_child(f_mesh)

	# Pulgar lateral
	var thumb := MeshInstance3D.new()
	var thumb_box := BoxMesh.new()
	thumb_box.size = Vector3(0.11, 0.06, 0.065)
	thumb.mesh = thumb_box
	thumb.position = Vector3(-0.15, -0.015, -0.02)
	thumb.rotation_degrees.y = -25.0
	thumb.material_override = _glove_mat
	hand_pivot.add_child(thumb)

	# Puño de color del rol (identifica estrategia BORDER / ISLAND / SHAPE)
	var cuff := MeshInstance3D.new()
	var cuff_box := BoxMesh.new()
	cuff_box.size = Vector3(0.26, 0.10, 0.10)
	cuff.mesh = cuff_box
	cuff.position = Vector3(0.0, 0.01, 0.15)
	cuff.material_override = _accent_mat
	hand_pivot.add_child(cuff)


## Construye un ojo flotante 3D estilizado para `ColorSorter` (esclerótica, iris del color del rol y pupila).
func _build_floating_eye_visual() -> void:
	var sclera_mat := StandardMaterial3D.new()
	sclera_mat.albedo_color = Color(0.95, 0.94, 0.98)
	sclera_mat.roughness = 0.22

	_body_mesh = MeshInstance3D.new()
	var eye_ball := SphereMesh.new()
	eye_ball.radius = 0.17
	eye_ball.height = 0.34
	eye_ball.radial_segments = 12
	eye_ball.rings = 6
	_body_mesh.mesh = eye_ball
	_body_mesh.material_override = sclera_mat
	_body_root.add_child(_body_mesh)

	var iris := MeshInstance3D.new()
	var iris_s := SphereMesh.new()
	iris_s.radius = 0.10
	iris_s.height = 0.16
	iris.mesh = iris_s
	iris.position = Vector3(0.0, -0.05, -0.10)
	iris.material_override = _accent_mat
	_body_mesh.add_child(iris)

	var pupil := MeshInstance3D.new()
	var pupil_mat := StandardMaterial3D.new()
	pupil_mat.albedo_color = Color(0.04, 0.04, 0.06)
	var pupil_s := SphereMesh.new()
	pupil_s.radius = 0.055
	pupil_s.height = 0.09
	pupil.mesh = pupil_s
	pupil.position = Vector3(0.0, -0.07, -0.15)
	pupil.material_override = pupil_mat
	_body_mesh.add_child(pupil)


## Construye una paleta dorada giratoria 3D para `PieceFlipper`.
func _build_flipper_paddle_visual() -> void:
	_body_mesh = MeshInstance3D.new()
	var paddle := BoxMesh.new()
	paddle.size = Vector3(0.30, 0.06, 0.22)
	_body_mesh.mesh = paddle
	_body_mesh.material_override = _accent_mat
	_body_root.add_child(_body_mesh)

	var gem := MeshInstance3D.new()
	var gem_s := SphereMesh.new()
	gem_s.radius = 0.09
	gem_s.height = 0.18
	gem_s.radial_segments = 6
	gem_s.rings = 2
	gem.mesh = gem_s
	gem.position = Vector3(0.0, 0.08, 0.0)
	gem.material_override = _accent_mat
	_body_mesh.add_child(gem)


## Activa o desactiva la apariencia "Ascended Mind" (mano levitando alto con aura psíquica en modo Blink).
func set_ascended_visual(ascended: bool) -> void:
	if _is_ascended_visual == ascended:
		return
	_is_ascended_visual = ascended
	position.y = 1.25 if ascended else 0.55
	if _ascended_aura != null:
		_ascended_aura.visible = ascended
	if _ring_mesh != null:
		_ring_mesh.visible = not ascended


## Dispara un breve hundimiento táctil al agarrar o encastrar una pieza en modo físico.
func trigger_hand_dip() -> void:
	_dip_timer = 0.18


## Lanza un haz psíquico sutil (con cooldown por mano) hasta la posición `target_world_pos` de la pieza encastrada.
func trigger_psychic_beam(target_world_pos: Vector3) -> void:
	if _beam_mesh == null or _beam_cooldown > 0.0:
		return
	var start_w: Vector3 = global_position + Vector3(0.0, 0.20, 0.0)
	var end_w: Vector3 = Vector3(target_world_pos.x, 0.06, target_world_pos.z)
	var diff: Vector3 = end_w - start_w
	var dist: float = diff.length()
	if dist < 0.05:
		return
	var mid_local: Vector3 = to_local((start_w + end_w) * 0.5)
	_beam_mesh.position = mid_local
	# Alineamos el eje +Y del cilindro con `diff` escalado por `dist` en un solo Basis (asignar `basis` después de `scale` pisaría la escala).
	var up_dir: Vector3 = diff.normalized()
	var ref_axis: Vector3 = Vector3.RIGHT if absf(up_dir.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var x_axis: Vector3 = ref_axis.cross(up_dir).normalized()
	var z_axis: Vector3 = x_axis.cross(up_dir).normalized()
	_beam_mesh.basis = Basis(x_axis, up_dir * dist, z_axis)
	_beam_mesh.visible = true
	_beam_timer = BEAM_DURATION_SEC
	_beam_cooldown = BEAM_COOLDOWN_SEC + randf_range(0.0, 0.35)
	if _beam_mat != null:
		_beam_mat.albedo_color.a = BEAM_MAX_ALPHA


## Hace flotar y girar suavemente el cuerpo del agente manteniendo el aro anclado cerca de la mesa y actualizando el haz psíquico.
func _animate_idle_visuals(scaled_dt: float) -> void:
	_bob_time += scaled_dt * 3.4
	if _dip_timer > 0.0:
		_dip_timer = maxf(_dip_timer - scaled_dt, 0.0)
	var dip_offset: float = -sin((_dip_timer / 0.18) * PI) * 0.22 if _dip_timer > 0.0 else 0.0

	if _body_root != null:
		_body_root.position.y = 0.24 + sin(_bob_time) * 0.06 + dip_offset
		if _visual_style == VisualStyle.HAND:
			if _is_ascended_visual:
				_body_root.rotation.y += scaled_dt * 1.1
			else:
				_body_root.rotation.y = sin(_bob_time * 0.6) * 0.22
		else:
			_body_root.rotation.y += scaled_dt * 1.6
	if _ascended_aura != null and _ascended_aura.visible:
		_ascended_aura.rotation.z += scaled_dt * 2.4
	if _ring_mesh != null:
		# Compensamos -position.y para que el halo quede siempre a 0.04 sobre la mesa aunque el nodo padre esté elevado.
		_ring_mesh.position.y = -position.y + 0.04

	if _beam_cooldown > 0.0:
		_beam_cooldown = maxf(_beam_cooldown - scaled_dt, 0.0)
	if _beam_timer > 0.0:
		_beam_timer = maxf(_beam_timer - scaled_dt, 0.0)
		if _beam_mat != null:
			_beam_mat.albedo_color.a = clampf((_beam_timer / BEAM_DURATION_SEC) * BEAM_MAX_ALPHA, 0.0, BEAM_MAX_ALPHA)
		if _beam_timer <= 0.0 and _beam_mesh != null:
			_beam_mesh.visible = false


func set_ring_color(col: Color) -> void:
	if _ring_mat != null:
		var eff: Color = _resolve_cosmetic_color(col)
		_ring_mat.albedo_color = Color(eff.r, eff.g, eff.b, 0.78)
		_ring_mat.emission = eff * 0.8


func refresh_cosmetic_colors() -> void:
	var eff: Color = _resolve_cosmetic_color(_base_role_color)
	if _accent_mat != null:
		_accent_mat.albedo_color = eff
		_accent_mat.emission = eff * 0.45
	if _glove_mat != null:
		_glove_mat.emission = eff * 0.22
	if _aura_mat != null:
		_aura_mat.albedo_color = Color(eff.r, eff.g, eff.b, 0.65)
		_aura_mat.emission = eff * 1.1
	if _beam_mat != null:
		_beam_mat.albedo_color = Color(eff.r, eff.g, eff.b, _beam_mat.albedo_color.a)
		_beam_mat.emission = eff * 1.4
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
