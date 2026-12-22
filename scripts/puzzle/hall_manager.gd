## Gestor de las mesas del Hall (salón de galería que rodea a la mesa principal).
## Una vez que se entra en la automation zone, permite expandir el multiverso puzzle
## creando hasta 8 HallTables en grilla 3x3 alrededor que muestran cuadros ya armados
## y generan créditos pasivos.
## TODO: Animar cambios de puzzles.
class_name HallManager
extends Node3D

# El Hall
#una vez que se entra en el automation zone, esto es para expandir mesas en el multiverso puzzle

var _library: PaintingLibrary
var _camera: TableCamera
var _hall_root: Node3D
var hall_tables: Array[HallTable] = []
var _passive_accum: float = 0.0

# 8 espacios amplios alrededor de la Mesa #1 formando la grilla 3x3 del hall
const HALL_OFFSETS: Array[Vector2] = [
	Vector2(-1.0,  0.0), # Oeste
	Vector2( 1.0,  0.0), # Este
	Vector2( 0.0, -1.0), # Norte
	Vector2( 0.0,  1.0), # Sur
	Vector2(-1.0, -1.0), # Noroeste
	Vector2( 1.0, -1.0), # Noreste
	Vector2(-1.0,  1.0), # Suroeste
	Vector2( 1.0,  1.0), # Sureste
]


func _ready() -> void:
	_hall_root = Node3D.new()
	_hall_root.name = "PlayCommunityHall"
	add_child(_hall_root)

	GameState.void_tables_changed.connect(sync_hall_tables)
	GameState.table_size_changed.connect(func(_t): sync_hall_tables())
	GameState.cosmetic_changed.connect(_apply_theme_to_hall)
	GameState.gallery_updated.connect(func(_n): refresh_hall_paintings())
	GameState.painting_info_changed.connect(func(_t, _a, _s): refresh_hall_paintings())


## Conecta la librería de pinturas y la cámara principal, y sincroniza las mesas visibles del hall.
func setup(library: PaintingLibrary, cam: TableCamera) -> void:
	_library = library
	_camera = cam
	sync_hall_tables()


## Ajusta la cantidad, posición y tamaño de las HallTable para que coincidan con el estado actual.
## También le avisa a la cámara para ampliar o contraer los límites de paneo.
func sync_hall_tables() -> void:
	var desired: int = GameState.get_visible_hall_table_count()
	var table_sz: Vector2 = GameState.get_table_dimensions()
	var step_x: float = table_sz.x + 11.5
	var step_z: float = table_sz.y + 10.5

	while hall_tables.size() > desired:
		var old_ht: HallTable = hall_tables.pop_back()
		if is_instance_valid(old_ht):
			old_ht.queue_free()

	while hall_tables.size() < desired:
		var idx: int = hall_tables.size()
		var ht := HallTable.new()
		ht.name = "HallTable_%d" % idx
		var slot: Vector2 = HALL_OFFSETS[idx % HALL_OFFSETS.size()]
		var world_pos := Vector3(slot.x * step_x, 0.0, slot.y * step_z)
		_hall_root.add_child(ht)
		ht.setup(idx, table_sz, world_pos)
		hall_tables.append(ht)

	# Todas las mesas son iguales, asi que si aumentamos tamaño de mesa las otras también lo hacen
	for i in range(hall_tables.size()):
		var slot: Vector2 = HALL_OFFSETS[i % HALL_OFFSETS.size()]
		hall_tables[i].position = Vector3(slot.x * step_x, 0.0, slot.y * step_z)
		hall_tables[i].resize_to_match(table_sz)

	refresh_hall_paintings()

	if _camera != null:
		_camera.set_table_bounds(table_sz, hall_tables.size() > 0)


func _apply_theme_to_hall() -> void:
	for ht in hall_tables:
		if is_instance_valid(ht):
			ht.apply_theme_colors()


## Asigna miniaturas de la galería a cada mesa del hall para que exhiban cuadros armados.
func refresh_hall_paintings() -> void:
	if _library == null or hall_tables.is_empty():
		return

	# Capturo imagenes de la galeria de puzzles que ya armo el user
	var candidate_ids: Array[String] = []
	for pid in GameState.solved_paintings.keys():
		if str(pid) != GameState.current_painting_id:
			candidate_ids.append(str(pid))

	# repetir si cantidad de cuadros < mesas (no deberia pasar salvo en un caso muy raro de playtest)
	if candidate_ids.size() < hall_tables.size():
		var all_entries: Array[Dictionary] = _library.get_catalog_entries()
		for entry in all_entries:
			var eid: String = str(entry.get("id", entry.get("filename", "")))
			if eid.is_empty() or eid == GameState.current_painting_id or candidate_ids.has(eid):
				continue
			candidate_ids.append(eid)
			if candidate_ids.size() >= hall_tables.size():
				break

	for i in range(hall_tables.size()):
		var ht: HallTable = hall_tables[i]
		if not is_instance_valid(ht):
			continue
		if candidate_ids.is_empty():
			continue
		var target_id: String = candidate_ids[i % candidate_ids.size()]
		if ht.assigned_painting_id == target_id:
			continue
		var thumb: Texture2D = _library.get_thumbnail_for_id(target_id)
		if thumb != null:
			ht.set_gallery_artwork(thumb, target_id)


func _process(delta: float) -> void:
	if GameState.time_scale <= 0.0:
		return
	var hall_cps: BigNumber = GameState.get_hall_credits_per_sec()
	if hall_cps.is_zero():
		return

	# Dame plata cada medio segundo
	_passive_accum += delta * GameState.time_scale
	if _passive_accum >= 0.50:
		var earned: BigNumber = hall_cps.mul_float(_passive_accum).floor_bn()
		_passive_accum = 0.0
		if not earned.is_zero():
			# OJO: pasamos from_automation=false para que get_credits_per_sec() no cuente doble el hall_cps exacto
			GameState.add_credits(earned, false)
