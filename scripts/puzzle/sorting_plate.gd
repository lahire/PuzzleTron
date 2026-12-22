## Bandeja organizadora (sorting tray) donde se agrupan piezas por color o criterio.
## Las piezas apoyadas acá se mueven junto con el tray y tienen prioridad en la automatización.
class_name SortingPlate
extends Node3D


var plate_index: int = 0
var assigned_hue_bucket: int = -1
var lock_hue_on_first_piece: bool = true
var palette_color_override: Color = Color(-1.0, -1.0, -1.0, 1.0)
var plate_size: Vector2 = Vector2(3.8, 2.8)
var stored_pieces: Array[PuzzlePiece] = []
var max_capacity: int = 24
var is_dragged: bool = false

var _rim_mat: StandardMaterial3D
var _felt_mat: StandardMaterial3D
var _area: Area3D


## Construye la geometría del tray (paño, bordes y pestaña) y su Area3D en capa 4 para poder arrastrarlo.
func setup(idx: int, world_pos: Vector3, hue_bucket: int = -1) -> void:
	plate_index = idx
	assigned_hue_bucket = hue_bucket
	position = world_pos
	# AESTHETHICS de la tray

	var felt_mesh := MeshInstance3D.new()
	var felt_plane := PlaneMesh.new()
	felt_plane.size = plate_size - Vector2(0.20, 0.20)
	felt_mesh.mesh = felt_plane
	felt_mesh.position = Vector3(0.0, 0.010, 0.0)
	_felt_mat = StandardMaterial3D.new()
	_felt_mat.albedo_color = Color(0.052, 0.092, 0.108)
	_felt_mat.roughness = 0.92
	felt_mesh.material_override = _felt_mat
	add_child(felt_mesh)

	_rim_mat = StandardMaterial3D.new()
	_rim_mat.albedo_color = _get_accent_color()
	_rim_mat.roughness = 0.45
	_rim_mat.metallic = 0.35

	var half_x: float = plate_size.x * 0.5
	var half_z: float = plate_size.y * 0.5
	var wall_t: float = 0.12
	var wall_h: float = 0.065

	_add_rim_bar(Vector3(0.0, wall_h * 0.5, -half_z), Vector3(plate_size.x, wall_h, wall_t))
	_add_rim_bar(Vector3(0.0, wall_h * 0.5,  half_z), Vector3(plate_size.x, wall_h, wall_t))
	_add_rim_bar(Vector3(-half_x, wall_h * 0.5, 0.0), Vector3(wall_t, wall_h, plate_size.y - wall_t))
	_add_rim_bar(Vector3( half_x, wall_h * 0.5, 0.0), Vector3(wall_t, wall_h, plate_size.y - wall_t))

	_add_rim_bar(Vector3(0.0, wall_h * 0.65, -half_z - 0.16), Vector3(1.5, wall_h * 0.9, 0.20))

	# Clickeable 
	_area = Area3D.new()
	_area.collision_layer = 4
	_area.collision_mask = 0
	_area.set_meta("plate", self)
	var col_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(plate_size.x + 0.18, 0.09, plate_size.y + 0.42)
	col_shape.shape = box
	col_shape.position = Vector3(0.0, 0.03, -0.10)
	_area.add_child(col_shape)
	add_child(_area)

	_refresh_visuals()


func _add_rim_bar(pos: Vector3, sz: Vector3) -> void:
	var m := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = sz
	m.mesh = box
	m.position = pos
	m.material_override = _rim_mat
	add_child(m)


func set_palette_color(col: Color) -> void:
	palette_color_override = col
	_refresh_visuals()


func _get_accent_color() -> Color:
	if palette_color_override.r >= 0.0:
		# Hace los trays visibles cuando hay mucho bardo visual
		var lifted := Color(
			clampf(palette_color_override.r * 0.85 + 0.22, 0.24, 0.96),
			clampf(palette_color_override.g * 0.85 + 0.22, 0.24, 0.96),
			clampf(palette_color_override.b * 0.85 + 0.22, 0.24, 0.96),
			1.0
		)
		return lifted.lerp(Color(0.76, 0.66, 0.42), 0.20)
	if assigned_hue_bucket >= 0 and assigned_hue_bucket < JigsawGenerator.HUE_BUCKET_COLORS.size():
		return JigsawGenerator.HUE_BUCKET_COLORS[assigned_hue_bucket].lerp(Color(0.68, 0.58, 0.34), 0.35)
	return Color(0.62, 0.52, 0.32)


func _refresh_visuals() -> void:
	if _rim_mat != null:
		_rim_mat.albedo_color = _get_accent_color()


func get_surface_base_y() -> float:
	return 0.045


## Desplaza el tray dentro de la mesa arrastrando con él todas las piezas que tiene encima.
func move_to_world_xz(new_x: float, new_z: float) -> void:
	var half_table: Vector2 = GameState.get_table_dimensions() * 0.5
	var max_x: float = maxf(half_table.x - plate_size.x * 0.5 - 0.45, 2.0)
	var max_z: float = maxf(half_table.y - plate_size.y * 0.5 - 0.45, 2.0)
	var cx: float = clampf(new_x, -max_x, max_x)
	var cz: float = clampf(new_z, -max_z, max_z)
	var dx: float = cx - position.x
	var dz: float = cz - position.z
	position.x = cx
	position.z = cz

	# Arrastra cada pieza apoyada en el tray junto con él (salvo si el jugador la está agarrando)
	for p in stored_pieces:
		if is_instance_valid(p) and not p.is_dragged:
			p.position.x += dx
			p.position.z += dz
			if p.cluster != null and p.cluster.is_singleton():
				p.cluster.sync_origin_from_piece(p)


func set_drag_lifted(lifted: bool) -> void:
	is_dragged = lifted
	position.y = 0.14 if lifted else 0.0
	for p in stored_pieces:
		if is_instance_valid(p):
			p.set_lifted(lifted)


func contains_world_point(world_pos: Vector3) -> bool:
	var local_x: float = absf(world_pos.x - position.x)
	var local_z: float = absf(world_pos.z - position.z)
	return local_x <= plate_size.x * 0.52 and local_z <= plate_size.y * 0.52


func has_space() -> bool:
	return stored_pieces.size() < max_capacity


## Devuelve la posición 3D del próximo lugar libre en la grilla 6x4 del tray,
## sumando un mínimo offset en Y por índice para evitar z-fighting entre piezas cercanas.
func get_next_slot_world_pos() -> Vector3:
	var idx: int = stored_pieces.size()
	var cols: int = 6
	var rows: int = 4
	var c: int = idx % cols
	var r: int = (idx / cols) % rows
	var inner_w: float = plate_size.x - 0.72
	var inner_h: float = plate_size.y - 0.66
	var fx: float = (float(c) / float(max(cols - 1, 1)) - 0.5) * inner_w
	var fz: float = (float(r) / float(max(rows - 1, 1)) - 0.5) * inner_h
	return Vector3(position.x + fx, get_surface_base_y() + float(idx) * 0.0018, position.z + fz)


## Registra una pieza sobre el tray; si está sin color asignado, puede fijar el bucket de la primera pieza.
func add_piece(piece: PuzzlePiece) -> void:
	if piece in stored_pieces:
		return
	if lock_hue_on_first_piece and assigned_hue_bucket == -1:
		assigned_hue_bucket = piece.hue_bucket
	stored_pieces.append(piece)
	piece.current_plate = self
	piece.base_y = get_surface_base_y() + float(stored_pieces.size()) * 0.0018
	piece.is_sorted_in_pile = true
	piece.wake_animation()
	_refresh_visuals()


## Saca una pieza del tray y la devuelve a la altura base de la mesa.
func remove_piece(piece: PuzzlePiece) -> void:
	if piece in stored_pieces:
		stored_pieces.erase(piece)
		piece.current_plate = null
		piece.base_y = 0.035
		piece.wake_animation()
		_refresh_visuals()


## Vacía el tray por completo devolviendo todas las piezas a la altura normal de mesa.
func clear_all_pieces() -> void:
	for p in stored_pieces:
		if is_instance_valid(p):
			p.current_plate = null
			p.base_y = 0.035
			p.wake_animation()
	stored_pieces.clear()
	_refresh_visuals()
