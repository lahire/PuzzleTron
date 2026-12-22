## Cada una de las 8 mesas secundarias del salón (se ven al alejar la cámara).
## Reutiliza exactamente la misma `TableFurniture` de 4 patas que la Mesa #1 pero atenuada
## (`dim_factor = 0.44`), y muestra un lienzo simple + caja simbólica en lugar de simular miles de piezas extra.
class_name HallTable
extends Node3D

var table_index: int = 0
var assigned_painting_id: String = ""
var furniture: TableFurniture

var _felt_mat: StandardMaterial3D
var _canvas_mesh: MeshInstance3D
var _canvas_mat: StandardMaterial3D
var _box_stub: MeshInstance3D
var _cycle_phase: float = 0.0


## Inicializa la mesa secundaria en `world_pos`: arma el mueble atenuado con `dim_factor = 0.44`,
## agrega el lienzo de galería donde se proyecta la pintura asignada y una silueta de caja decorativa.
func setup(idx: int, table_sz: Vector2, world_pos: Vector3) -> void:
	table_index = idx
	_cycle_phase = float(idx) * 0.37
	position = Vector3(world_pos.x, 0.0, world_pos.z)

	_felt_mat = StandardMaterial3D.new()
	_felt_mat.roughness = 0.94
	_felt_mat.metallic = 0.02
	apply_theme_colors()

	# Misma clase de mueble que la mesa principal, pero con dim_factor = 0.44 para quedar en segundo plano
	furniture = TableFurniture.new()
	furniture.name = "HallTableFurniture"
	add_child(furniture)
	furniture.build(table_sz, _felt_mat, 0.44)

	# Lienzo plano donde se muestra la pintura de esta mesa (más liviano que instanciar piezas 3D)
	_canvas_mesh = MeshInstance3D.new()
	_canvas_mesh.name = "GalleryCanvas"
	var cp := PlaneMesh.new()
	cp.size = Vector2(13.2, 9.4)
	_canvas_mesh.mesh = cp
	_canvas_mesh.position = Vector3(1.2, 0.022, 0.0)
	_canvas_mat = StandardMaterial3D.new()
	_canvas_mat.albedo_color = Color(0.28, 0.28, 0.30)
	_canvas_mat.roughness = 0.85
	_canvas_mesh.material_override = _canvas_mat
	add_child(_canvas_mesh)

	# Silueta oscura de caja para que la mesa se lea como espacio de trabajo desde lejos
	_box_stub = MeshInstance3D.new()
	_box_stub.name = "BoxSilhouette"
	var bm := BoxMesh.new()
	bm.size = Vector3(6.8, 0.34, 5.2)
	_box_stub.mesh = bm
	_box_stub.position = Vector3(-10.8, 0.17, -3.8)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.055, 0.052, 0.050)
	bmat.roughness = 0.84
	_box_stub.material_override = bmat
	add_child(_box_stub)


func resize_to_match(table_sz: Vector2) -> void:
	if furniture != null:
		furniture.resize(table_sz)


## Sincroniza el paño con el tema activo, bajándolo al 48% de brillo para no competir con la Mesa #1.
func apply_theme_colors() -> void:
	if _felt_mat == null:
		return
	var th: Dictionary = GameState.TABLE_THEMES.get(GameState.active_table_theme, GameState.TABLE_THEMES["cultist_teal"])
	var c: Color = th["center"]
	_felt_mat.albedo_color = Color(c.r * 0.48, c.g * 0.48, c.b * 0.48)


## Asigna la textura de la pintura al lienzo de la mesa y ajusta su relación de aspecto.
func set_gallery_artwork(tex: Texture2D, painting_id: String = "") -> void:
	assigned_painting_id = painting_id
	if _canvas_mat == null:
		return
	_canvas_mat.albedo_texture = tex
	if tex != null and tex.get_height() > 0 and _canvas_mesh != null and _canvas_mesh.mesh is PlaneMesh:
		var aspect: float = clampf(float(tex.get_width()) / float(tex.get_height()), 0.85, 1.80)
		var w: float = 13.0
		(_canvas_mesh.mesh as PlaneMesh).size = Vector2(w, w / aspect)


func _process(delta: float) -> void:
	if _canvas_mat == null or GameState.time_scale <= 0.0:
		return
	# Pulso suave y desfasado por índice para dar vida sutil al salón
	_cycle_phase += delta * GameState.time_scale * 0.14
	var lum: float = 0.24 + 0.14 * (0.5 + 0.5 * sin(_cycle_phase))
	_canvas_mat.albedo_color = Color(lum, lum, lum)
