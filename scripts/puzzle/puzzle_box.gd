## Tapa de la caja del puzzle.
## Funciona como referencia visual movible sobre la mesa: muestra el arte del cuadro,
## el título y la cantidad de piezas (salvo que esté activo el voto "blind_canvas").
class_name PuzzleBox
extends Node3D

const BASE_WIDTH: float = 7.2
const BOX_HEIGHT: float = 0.36

var box_size: Vector2 = Vector2(7.2, 5.4)
var is_dragged: bool = false

var _box_body: MeshInstance3D
var _trim_frame: MeshInstance3D
var _cover_mesh: MeshInstance3D
var _cover_mat: StandardMaterial3D
var _blind_shroud: MeshInstance3D
var _blind_vow_active: bool = false
var _count_label: Label3D
var _title_label: Label3D
var _area: Area3D
var _col_shape: CollisionShape3D


func _ready() -> void:
	_build_box_meshes()


func _build_box_meshes() -> void:
	#tapa
	_box_body = MeshInstance3D.new()
	_box_body.mesh = BoxMesh.new()
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.085, 0.075, 0.072)
	body_mat.roughness = 0.78
	body_mat.metallic = 0.08
	_box_body.material_override = body_mat
	add_child(_box_body)

	#borde
	_trim_frame = MeshInstance3D.new()
	_trim_frame.mesh = PlaneMesh.new()
	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.66, 0.54, 0.30)
	trim_mat.roughness = 0.42
	trim_mat.metallic = 0.45
	_trim_frame.material_override = trim_mat
	add_child(_trim_frame)

	# Arte de tapa
	_cover_mesh = MeshInstance3D.new()
	_cover_mesh.mesh = PlaneMesh.new()
	_cover_mat = StandardMaterial3D.new()
	_cover_mat.roughness = 0.48
	_cover_mat.metallic = 0.02
	_cover_mesh.material_override = _cover_mat
	add_child(_cover_mesh)

	# Si el compromiso de "Sin referencia" esta activo, tapa el arte
	_blind_shroud = MeshInstance3D.new()
	_blind_shroud.mesh = PlaneMesh.new()
	var shroud_mat := StandardMaterial3D.new()
	shroud_mat.albedo_color = Color(0.075, 0.068, 0.088)
	shroud_mat.roughness = 0.94
	_blind_shroud.material_override = shroud_mat
	_blind_shroud.visible = false
	add_child(_blind_shroud)

	# Label poner el numero de piezas
	_count_label = Label3D.new()
	_count_label.pixel_size = 0.010
	_count_label.font_size = 24
	_count_label.outline_size = 8
	_count_label.modulate = Color(0.98, 0.92, 0.72, 0.96)
	_count_label.outline_modulate = Color(0.05, 0.06, 0.08, 0.95)
	_count_label.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_count_label)
	
	# Label para poner el nombre 
	_title_label = Label3D.new()
	_title_label.pixel_size = 0.0095
	_title_label.font_size = 20
	_title_label.outline_size = 6
	_title_label.modulate = Color(0.90, 0.85, 0.72, 0.92)
	_title_label.outline_modulate = Color(0.04, 0.05, 0.06, 0.92)
	_title_label.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_child(_title_label)

	# Hacemos esto clickeable (capa 8 exclusiva para que _raycast_box la agarre sin pisar piezas ni trays)
	_area = Area3D.new()
	_area.collision_layer = 8
	_area.collision_mask = 0
	_area.set_meta("puzzle_box", self)
	_col_shape = CollisionShape3D.new()
	_col_shape.shape = BoxShape3D.new()
	_area.add_child(_col_shape)
	add_child(_area)


## Actualiza el arte, los textos y las dimensiones 3D de la tapa según el aspect ratio del cuadro.
## También re-clampea la posición por si la caja se agrandó cerca del borde de la mesa.
func update_cover(tex: Texture2D, image_aspect: float, piece_count: String, title_text: String) -> void:
	var aspect: float = clampf(image_aspect, 0.85, 1.80)
	var art_w: float = BASE_WIDTH - 0.48
	var art_h: float = art_w / aspect
	box_size = Vector2(BASE_WIDTH, art_h + 0.76)

	var body_mesh := _box_body.mesh as BoxMesh
	if body_mesh == null:
		body_mesh = BoxMesh.new()
		_box_body.mesh = body_mesh
	body_mesh.size = Vector3(box_size.x, BOX_HEIGHT, box_size.y)
	_box_body.position = Vector3(0.0, BOX_HEIGHT * 0.5, 0.0)

	var trim_mesh := _trim_frame.mesh as PlaneMesh
	if trim_mesh == null:
		trim_mesh = PlaneMesh.new()
		_trim_frame.mesh = trim_mesh
	trim_mesh.size = Vector2(art_w + 0.14, art_h + 0.14)
	_trim_frame.position = Vector3(0.0, BOX_HEIGHT + 0.004, -0.12)

	var cover_plane := _cover_mesh.mesh as PlaneMesh
	if cover_plane == null:
		cover_plane = PlaneMesh.new()
		_cover_mesh.mesh = cover_plane
	cover_plane.size = Vector2(art_w, art_h)
	_cover_mesh.position = Vector3(0.0, BOX_HEIGHT + 0.008, -0.12)
	_cover_mat.albedo_texture = tex

	if _blind_shroud != null:
		var shroud_plane := _blind_shroud.mesh as PlaneMesh
		if shroud_plane == null:
			shroud_plane = PlaneMesh.new()
			_blind_shroud.mesh = shroud_plane
		shroud_plane.size = Vector2(art_w + 0.04, art_h + 0.04)
		_blind_shroud.position = Vector3(0.0, BOX_HEIGHT + 0.011, -0.12)
		_blind_shroud.visible = _blind_vow_active

	_count_label.text = "%s Piezas" % piece_count
	_count_label.position = Vector3(box_size.x * 0.5 - 0.24, BOX_HEIGHT + 0.012, box_size.y * 0.5 - 0.22)

	var short_title: String = title_text if title_text.length() <= 34 else (title_text.substr(0, 31) + "...")
	_title_label.text = short_title
	_title_label.position = Vector3(-box_size.x * 0.5 + 0.24, BOX_HEIGHT + 0.012, box_size.y * 0.5 - 0.22)

	var col_box := _col_shape.shape as BoxShape3D
	if col_box == null:
		col_box = BoxShape3D.new()
		_col_shape.shape = col_box
	col_box.size = Vector3(box_size.x, BOX_HEIGHT + 0.04, box_size.y)
	_col_shape.position = Vector3(0.0, BOX_HEIGHT * 0.5, 0.0)
	move_to_world_xz(position.x, position.z)


func set_drag_lifted(lifted: bool) -> void:
	is_dragged = lifted


func set_blind_vow(active: bool) -> void:
	_blind_vow_active = active
	if _blind_shroud != null:
		_blind_shroud.visible = active


func is_blind_shrouded() -> bool:
	return _blind_vow_active and _blind_shroud != null and _blind_shroud.visible


## Mueve la tapa en el plano XZ manteniéndola siempre dentro de los límites de la mesa.
func move_to_world_xz(new_x: float, new_z: float) -> void:
	var half_table: Vector2 = GameState.get_table_dimensions() * 0.5
	var max_x: float = maxf(half_table.x - box_size.x * 0.5 - 0.4, 1.0)
	var max_z: float = maxf(half_table.y - box_size.y * 0.5 - 0.4, 1.0)
	position.x = clampf(new_x, -max_x, max_x)
	position.z = clampf(new_z, -max_z, max_z)


## Devuelve true si el punto cae dentro de la tapa más un margen de seguridad (para no spawnear piezas abajo).
func contains_point_with_margin(world_pt: Vector3, margin: float = 0.8) -> bool:
	var half_x: float = (box_size.x * scale.x) * 0.5 + margin
	var half_z: float = (box_size.y * scale.z) * 0.5 + margin
	return absf(world_pt.x - position.x) <= half_x and absf(world_pt.z - position.z) <= half_z


func _process(delta: float) -> void:
	var target_y: float = 0.18 if is_dragged else 0.0
	if absf(position.y - target_y) > 0.002:
		position.y = lerpf(position.y, target_y, clampf(delta * 14.0, 0.0, 1.0))
