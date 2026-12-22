## Base de la caja donde venían las piezas del puzzle.
## Hereda de SortingPlate para comportarse como un sorting tray gratuito de 28 lugares desde el arranque.
class_name PuzzleBoxBottom
extends SortingPlate

const BASE_WIDTH: float = 7.04 # La caja es mas chica que la tapa asi esta la fantasia de caja
const WALL_HEIGHT: float = 0.34
const WALL_THICKNESS: float = 0.16
const FLOOR_THICKNESS: float = 0.03

var _floor_mesh: MeshInstance3D
var _wall_n: MeshInstance3D
var _wall_s: MeshInstance3D
var _wall_w: MeshInstance3D
var _wall_e: MeshInstance3D
var _col_shape: CollisionShape3D


func _ready() -> void:
	assigned_hue_bucket = -1
	lock_hue_on_first_piece = false
	max_capacity = 28
	_build_empty_box_meshes()


func _build_empty_box_meshes() -> void:
	_floor_mesh = MeshInstance3D.new()
	_floor_mesh.mesh = BoxMesh.new()
	_felt_mat = StandardMaterial3D.new()
	_felt_mat.albedo_color = Color(0.22, 0.195, 0.165)
	_felt_mat.roughness = 0.94
	_floor_mesh.material_override = _felt_mat
	add_child(_floor_mesh)

	_rim_mat = StandardMaterial3D.new()
	_rim_mat.albedo_color = Color(0.11, 0.098, 0.090)
	_rim_mat.roughness = 0.78
	_rim_mat.metallic = 0.06

	var horiz_mesh := BoxMesh.new()
	var vert_mesh := BoxMesh.new()
	_wall_n = MeshInstance3D.new()
	_wall_n.mesh = horiz_mesh
	_wall_s = MeshInstance3D.new()
	_wall_s.mesh = horiz_mesh
	_wall_w = MeshInstance3D.new()
	_wall_w.mesh = vert_mesh
	_wall_e = MeshInstance3D.new()
	_wall_e.mesh = vert_mesh
	for w in [_wall_n, _wall_s, _wall_w, _wall_e]:
		w.material_override = _rim_mat
		add_child(w)

	# Esto hace la caja realmente un tray (capa 4 y meta "plate" igual que SortingPlate)
	_area = Area3D.new()
	_area.collision_layer = 4
	_area.collision_mask = 0
	_area.set_meta("plate", self)
	_col_shape = CollisionShape3D.new()
	_col_shape.shape = BoxShape3D.new()
	_area.add_child(_col_shape)
	add_child(_area)

	update_dimensions(1.333)


## Recalcula el tamaño de la base y las 4 paredes a partir del aspect ratio del cuadro,
## manteniendo un ancho menor al de PuzzleBox para que encastre visualmente debajo de la tapa.
func update_dimensions(image_aspect: float) -> void:
	var aspect: float = clampf(image_aspect, 0.85, 1.80)
	var art_w: float = PuzzleBox.BASE_WIDTH - 0.48
	var art_h: float = art_w / aspect
	var lid_h: float = art_h + 0.76
	plate_size = Vector2(BASE_WIDTH, lid_h - 0.16)

	var inner_w: float = plate_size.x - WALL_THICKNESS * 2.0
	var inner_h: float = plate_size.y - WALL_THICKNESS * 2.0

	var floor_box := _floor_mesh.mesh as BoxMesh
	if floor_box == null:
		floor_box = BoxMesh.new()
		_floor_mesh.mesh = floor_box
	floor_box.size = Vector3(plate_size.x - 0.04, FLOOR_THICKNESS, plate_size.y - 0.04)
	_floor_mesh.position = Vector3(0.0, FLOOR_THICKNESS * 0.5, 0.0)

	var half_x: float = plate_size.x * 0.5 - WALL_THICKNESS * 0.5
	var half_z: float = plate_size.y * 0.5 - WALL_THICKNESS * 0.5

	var horiz_mesh := _wall_n.mesh as BoxMesh
	if horiz_mesh == null:
		horiz_mesh = BoxMesh.new()
		_wall_n.mesh = horiz_mesh
		_wall_s.mesh = horiz_mesh
	horiz_mesh.size = Vector3(plate_size.x, WALL_HEIGHT, WALL_THICKNESS)
	_wall_n.position = Vector3(0.0, WALL_HEIGHT * 0.5, -half_z)
	_wall_s.position = Vector3(0.0, WALL_HEIGHT * 0.5, half_z)

	var vert_mesh := _wall_w.mesh as BoxMesh
	if vert_mesh == null:
		vert_mesh = BoxMesh.new()
		_wall_w.mesh = vert_mesh
		_wall_e.mesh = vert_mesh
	vert_mesh.size = Vector3(WALL_THICKNESS, WALL_HEIGHT, inner_h)
	_wall_w.position = Vector3(-half_x, WALL_HEIGHT * 0.5, 0.0)
	_wall_e.position = Vector3(half_x, WALL_HEIGHT * 0.5, 0.0)

	var col_box := _col_shape.shape as BoxShape3D
	if col_box == null:
		col_box = BoxShape3D.new()
		_col_shape.shape = col_box
	col_box.size = Vector3(plate_size.x, WALL_HEIGHT + 0.04, plate_size.y)
	_col_shape.position = Vector3(0.0, WALL_HEIGHT * 0.5, 0.0)

	move_to_world_xz(position.x, position.z)


func _refresh_visuals() -> void:
	pass


func get_surface_base_y() -> float:
	return FLOOR_THICKNESS + 0.015


## Calcula la posición del próximo slot libre en una grilla interna de 7x4 (hasta 28 piezas),
## dejando margen suficiente respecto a las paredes altas de la caja para que las pestañas no atraviesen el borde.
func get_next_slot_world_pos() -> Vector3:
	var idx: int = stored_pieces.size()
	var cols: int = 7
	var rows: int = 4
	var c: int = idx % cols
	var r: int = (idx / cols) % rows
	var inner_w: float = maxf(plate_size.x - 2.85, 0.6)
	var inner_h: float = maxf(plate_size.y - 3.15, 0.5)
	var fx: float = (float(c) / float(max(cols - 1, 1)) - 0.5) * inner_w
	var fz: float = (float(r) / float(max(rows - 1, 1)) - 0.5) * inner_h
	return Vector3(position.x + fx, get_surface_base_y() + float(idx) * 0.0018, position.z + fz)


## Mueve la caja dentro de los límites de la mesa y arrastra con ella todas las piezas guardadas adentro.
func move_to_world_xz(new_x: float, new_z: float) -> void:
	var half_table: Vector2 = GameState.get_table_dimensions() * 0.5
	var max_x: float = maxf(half_table.x - plate_size.x * 0.5 - 0.4, 1.0)
	var max_z: float = maxf(half_table.y - plate_size.y * 0.5 - 0.4, 1.0)
	var cx: float = clampf(new_x, -max_x, max_x)
	var cz: float = clampf(new_z, -max_z, max_z)
	var dx: float = cx - position.x
	var dz: float = cz - position.z
	position.x = cx
	position.z = cz

	for p in stored_pieces:
		if is_instance_valid(p) and not p.is_dragged:
			p.position.x += dx
			p.position.z += dz
			if p.cluster != null and p.cluster.is_singleton():
				p.cluster.sync_origin_from_piece(p)


func contains_point_with_margin(world_pt: Vector3, margin: float = 0.8) -> bool:
	var half_x: float = (plate_size.x * scale.x) * 0.5 + margin
	var half_z: float = (plate_size.y * scale.z) * 0.5 + margin
	return absf(world_pt.x - position.x) <= half_x and absf(world_pt.z - position.z) <= half_z
