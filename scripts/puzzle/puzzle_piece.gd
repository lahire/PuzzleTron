## Pieza individual del puzzle sobre la mesa.
## Guarda su posición lógica en la grilla, paleta de color, estado de flip/drag/hover,
## reserva de agentes y vínculo con su PuzzleCluster y SortingPlate actual.
class_name PuzzlePiece
extends Node3D


const Y_LIFTED: float = 0.44

var col: int = 0
var row: int = 0
var grid_size: Vector2i = Vector2i(10, 5)
var edges: Vector4 = Vector4.ZERO
var is_border: bool = false
var is_corner: bool = false
var shape_code: int = 0
var dominant_color: Color = Color.WHITE
var color_variance: float = 0.0
var hue_bucket: int = 5

var is_face_down: bool = false
var base_y: float = 0.03
var is_dragged: bool = false
var is_hovered: bool = false
var reserved_by: Node = null
var current_plate: SortingPlate = null
var is_sorted_in_pile: bool = false
var is_keystone: bool = false
var bag_id: int = 0
var golden_glow: float = 0.0
var cluster: PuzzleCluster = null
var neighbors: Array[PuzzlePiece] = []

var _mesh_instance: MeshInstance3D
var _front_mat: ShaderMaterial
var _back_mat: ShaderMaterial
var _area: Area3D
var _col_shape: CollisionShape3D

var _hover_val: float = 0.0
var _flash_val: float = 0.0
var _target_y: float = 0.03
var _target_rot_y: float = 0.0
var _is_lifted_flag: bool = false
var _flip_progress: float = -1.0
var _flip_midpoint_done: bool = false
var _flip_target_face_down: bool = false


## Inicializa la pieza con su topología, malla, materiales compartidos de frente/dorso y colisionador en capa 2.
## Arranca con _process desactivado para no gastar CPU mientras está quieta.
func setup(
	spec: Dictionary,
	grid: Vector2i,
	cell_world_size: Vector2,
	piece_mesh: ArrayMesh,
	shared_front_mat: ShaderMaterial,
	shared_back_mat: ShaderMaterial,
	stack_y: float,
	start_face_down: bool
) -> void:
	col = int(spec["col"])
	row = int(spec["row"])
	grid_size = grid
	edges = spec["edges"]
	is_border = bool(spec["is_border"])
	is_corner = bool(spec["is_corner"])
	shape_code = int(spec["shape_code"])
	dominant_color = spec["dominant_color"]
	color_variance = float(spec["color_variance"])
	hue_bucket = int(spec["hue_bucket"])

	_front_mat = shared_front_mat
	_back_mat = shared_back_mat
	is_face_down = start_face_down
	base_y = stack_y
	_target_y = stack_y

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.mesh = piece_mesh
	_mesh_instance.set_surface_override_material(0, _back_mat if is_face_down else _front_mat)
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_instance)

	# La hacemos clickleable (capa 2 para piezas, separada de trays y caja)
	_area = Area3D.new()
	_area.collision_layer = 2
	_area.collision_mask = 0
	_area.set_meta("piece", self)

	_col_shape = CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(cell_world_size.x * 0.96, 0.09, cell_world_size.y * 0.96)
	_col_shape.shape = box
	_area.add_child(_col_shape)
	add_child(_area)

	_push_state_uniform()
	set_process(false)


func wake_animation() -> void:
	set_process(true)


func set_hovered(hovered: bool) -> void:
	if is_hovered == hovered:
		return
	is_hovered = hovered
	wake_animation()


func set_lifted(lifted: bool) -> void:
	_is_lifted_flag = lifted
	_target_y = maxf(Y_LIFTED, base_y + 0.20) if lifted else base_y
	wake_animation()


## Aplica la rotación del cluster de forma inmediata sobre el eje Y.
func set_rotation_rad_immediate(cluster_rot_rad: float) -> void:
	# OJO: en el plano XZ diestro de Godot, Vector2.rotated(+theta) corresponde a rotation.y = -theta
	_target_rot_y = wrapf(-cluster_rot_rad, -PI, PI)
	rotation.y = _target_rot_y


func set_target_rotation_rad(cluster_rot_rad: float, _instant: bool = true) -> void:
	set_rotation_rad_immediate(cluster_rot_rad)


func trigger_snap_flash() -> void:
	_flash_val = 1.0
	wake_animation()


## Ajusta la intensidad del brillo dorado (pieza clave / bolsa) y actualiza el uniforme del shader.
func set_golden_glow(val: float) -> void:
	golden_glow = clampf(val, 0.0, 1.0)
	_push_state_uniform()


## Alterna entre cara arriba y cara abajo con animación de giro.
## Devuelve `true` si realmente inició el giro (OJO: `is_face_down` recién cambia a mitad de la animación en `_process`).
## Si la pieza ya está pegada a un cluster de 2+, bloquea darla vuelta boca abajo.
func toggle_flip() -> bool:
	if _flip_progress >= 0.0:
		return false
	if (not is_face_down) and is_in_connected_cluster():
		# No dar vuelta por accidente una pieza que ya forma parte de un cluster conectado
		return false
	_flip_target_face_down = not is_face_down
	_flip_progress = 0.0
	_flip_midpoint_done = false
	wake_animation()
	return true


## Da vuelta la pieza boca arriba con animación (usado por bots/herramientas de automatización).
func flip_face_up() -> void:
	if not is_face_down or _flip_progress >= 0.0:
		return
	_flip_target_face_down = false
	_flip_progress = 0.0
	_flip_midpoint_done = false
	wake_animation()


func is_flipping() -> bool:
	return _flip_progress >= 0.0


func flip_instant_face_up() -> void:
	is_face_down = false
	_flip_progress = -1.0
	if _mesh_instance != null:
		_mesh_instance.scale.x = 1.0
	_push_state_uniform()


## Actualiza animaciones de flip, hover, destello de snap y altura suave; se apaga al quedar en reposo.
func _process(delta: float) -> void:
	var still_active: bool = false

	# 1. Animación de flip
	var flip_hop_y: float = 0.0
	if _flip_progress >= 0.0:
		_flip_progress += delta * 4.8
		if _flip_progress >= 0.5 and not _flip_midpoint_done:
			_flip_midpoint_done = true
			is_face_down = _flip_target_face_down
		if _flip_progress >= 1.0:
			_flip_progress = -1.0
			_mesh_instance.scale.x = 1.0
			flip_hop_y = 0.0
		else:
			var s: float = absf(cos(_flip_progress * PI))
			_mesh_instance.scale.x = maxf(s, 0.04)
			flip_hop_y = sin(_flip_progress * PI) * 0.36
			still_active = true

	# 2. Hover y snap
	var desired_hover: float = 1.0 if (is_hovered or is_dragged) else 0.0
	if absf(_hover_val - desired_hover) > 0.005:
		_hover_val = move_toward(_hover_val, desired_hover, delta * 10.0)
		still_active = true
	else:
		_hover_val = desired_hover

	if _flash_val > 0.0:
		_flash_val = maxf(0.0, _flash_val - delta * 2.4)
		still_active = true

	var goal_y: float = base_y
	if is_dragged or _is_lifted_flag:
		goal_y = maxf(Y_LIFTED, base_y + 0.20)
	elif is_hovered:
		goal_y = base_y + 0.07
	goal_y += flip_hop_y

	if absf(position.y - goal_y) > 0.002:
		position.y = lerpf(position.y, goal_y, clampf(delta * 18.0, 0.0, 1.0))
		still_active = true
	else:
		position.y = goal_y

	_push_state_uniform()
	if not still_active:
		set_process(false)


## Sincroniza el material (frente/dorso) y envía el estado por instancia al shader sin romper el batching.
func _push_state_uniform() -> void:
	if _mesh_instance != null:
		var desired_mat: ShaderMaterial = _back_mat if is_face_down else _front_mat
		if desired_mat != null and _mesh_instance.get_surface_override_material(0) != desired_mat:
			_mesh_instance.set_surface_override_material(0, desired_mat)
		_mesh_instance.set_instance_shader_parameter(
			"piece_state",
			Vector4(
				_hover_val,
				_flash_val,
				1.0 if current_plate != null else 0.0,
				golden_glow
			)
		)


func is_in_connected_cluster() -> bool:
	return cluster != null and cluster.size() > 1


func is_available_for_agent() -> bool:
	return (not is_dragged) and (reserved_by == null)


func get_plate_bonus_active() -> bool:
	return current_plate != null
