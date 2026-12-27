## El tablero principal donde ocurre todo el armado del puzzle.
## - Spawn de piezas distribuidas en el plano de manera random (~50% boca abajo según tier/upgrades).
## - Evento doble click para dar vuelta la pieza.
## - Rotación de la pieza con tecla R (o Q/E) y mouse wheel mientras arrastrás (pasos de 45 grados).
## - Un poco de autoaim inspirado en Doom para encajar piezas que están muy cerca de estar ok.
## - El cluster más grande de piezas queda en el medio; si el user lo toca, la automatización no lo mueve tanto.
## - Soporta shuffle de piezas sueltas, highlight de piezas dadas vuelta, sorting trays y caja de referencia.
class_name PuzzleBoard
extends Node3D

signal connection_made_at(world_pos: Vector3, reward: BigNumber, by_player: bool)
signal board_rebuilt(cols: int, rows: int)
signal box_reference_toggled()
signal player_dragged_piece()
signal player_rotated_piece()
signal player_flipped_piece()
signal player_dropped_piece_in_plate()
signal human_milestone_ready(message: String)

const TABLE_SIZE: Vector2 = Vector2(46.0, 30.0)
const STARTER_ANCHOR: Vector3 = Vector3(-0.8, 0.0, 0.0)
const BASE_PUZZLE_WIDTH: float = 13.0
const FACE_DOWN_RATIO: float = 0.50
const DOUBLE_CLICK_MS: int = 380
const DRAG_MOVE_THRESHOLD_PX: float = 12.0
const ROTATE_STEP_RAD: float = PI / 4.0      # 45 grados por paso
const AUTO_AIM_ROT_TOL_RAD: float = 0.88     # autoaim ~50 grados
const NEIGHBOR_OFFSETS: Array[Vector2i] = [
	Vector2i(0, -1),
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0),
]
const KEY_ROT_SIGNS: Dictionary = {
	KEY_Q: -1.0,
	KEY_E: 1.0,
	KEY_R: 1.0,
}

var _piece_shader: Shader = preload("res://shaders/jigsaw_piece.gdshader")
var _felt_shader: Shader = preload("res://shaders/felt_table.gdshader")

var pieces: Array[PuzzlePiece] = []
var pieces_by_grid: Array[PuzzlePiece] = []
var clusters: Array[PuzzleCluster] = []
var plates: Array[SortingPlate] = []
var main_blob: PuzzleCluster = null
var main_blob_player_anchored: bool = false

var current_image: Image
var current_texture: ImageTexture
var current_palette_colors: Array[Color] = JigsawGenerator.HUE_BUCKET_COLORS.duplicate()
var cols: int = 10
var rows: int = 5
var cell_world_size: Vector2 = Vector2(1.3, 1.5)

var _shared_piece_mat: ShaderMaterial
var _shared_back_mat: ShaderMaterial
var _shared_rim_mat: StandardMaterial3D
var table_furniture: TableFurniture
var _table_mesh: MeshInstance3D
var _table_mat: ShaderMaterial

var _merges_done: int = 0
var _puzzle_done: bool = false
var _next_cluster_id: int = 1
var _stack_counter: int = 0

var _bag_cols: int = 1
var _bag_rows: int = 1
var _bag_target_counts: Dictionary = {}
var _completed_bags: Dictionary = {}
var _announced_human_ready: bool = false

var _highlight_facedown_active: bool = false
var _highlight_pulse_time: float = 0.0

var _pieces_root: Node3D
var _plates_root: Node3D
var puzzle_box: PuzzleBox
var puzzle_box_bottom: PuzzleBoxBottom
var _camera: Camera3D

# Estado de interacción
var _dragged_cluster: PuzzleCluster = null
var _dragged_plate: SortingPlate = null
var _dragged_box: bool = false
var _hovered_piece: PuzzlePiece = null
var _drag_last_table_pt: Vector3 = Vector3.ZERO
var _drag_plate_offset: Vector3 = Vector3.ZERO
var _drag_box_offset: Vector3 = Vector3.ZERO
var _last_click_piece: PuzzlePiece = null
var _last_click_time_ms: int = -10000
var _piece_drag_start_screen: Vector2 = Vector2.ZERO
var _piece_drag_moved: bool = false
var _last_box_click_time_ms: int = -10000
var _box_drag_start_screen: Vector2 = Vector2.ZERO
var _box_drag_moved: bool = false
var _suppress_box_os_dbl: bool = false
var _last_box_drag_end_ms: int = -10000

const BOX_DEFAULT_POS: Vector3 = Vector3(-10.4, 0.0, -4.4)
const BOX_BOTTOM_DEFAULT_POS: Vector3 = Vector3(-10.4, 0.0, 2.8)

const PLATE_DEFAULT_SLOTS: Array[Vector3] = [
	Vector3(-15.5, 0.0, -5.2),
	Vector3(-15.5, 0.0,  0.0),
	Vector3(-15.5, 0.0,  5.2),
	Vector3( 15.5, 0.0, -5.2),
	Vector3( 15.5, 0.0,  0.0),
	Vector3( 15.5, 0.0,  5.2),
]

const COLOR_PILE_POSITIONS: Array[Vector3] = [
	Vector3( 12.2, 0.0, -6.5), # 0: Carmesí
	Vector3( 15.2, 0.0, -3.5), # 1: Ocre
	Vector3( 12.2, 0.0, -0.3), # 2: Esmeralda
	Vector3( 15.2, 0.0,  2.9), # 3: Cobalto
	Vector3( 12.2, 0.0,  6.2), # 4: Amatista
	Vector3(-12.5, 0.0,  6.8), # 5: Sombra/Neutro
]

const ISLAND_ZONES: Array[Vector3] = [
	Vector3(-7.6, 0.0, -6.4),
	Vector3( 5.8, 0.0, -6.4),
	Vector3(-7.6, 0.0,  6.4),
	Vector3( 5.8, 0.0,  6.4),
	Vector3(-9.8, 0.0,  0.8),
	Vector3( 8.0, 0.0,  0.8),
]


func _ready() -> void:
	_build_table_surface()
	_build_starter_anchor_emblem()

	_plates_root = Node3D.new()
	_plates_root.name = "SortingPlates"
	add_child(_plates_root)

	_pieces_root = Node3D.new()
	_pieces_root.name = "PuzzlePieces"
	add_child(_pieces_root)

	puzzle_box = PuzzleBox.new()
	puzzle_box.name = "PuzzleBox"
	puzzle_box.position = BOX_DEFAULT_POS
	add_child(puzzle_box)

	puzzle_box_bottom = PuzzleBoxBottom.new()
	puzzle_box_bottom.name = "PuzzleBoxBottom"
	puzzle_box_bottom.position = BOX_BOTTOM_DEFAULT_POS
	add_child(puzzle_box_bottom)

	_shared_rim_mat = StandardMaterial3D.new()
	_shared_rim_mat.albedo_color = Color(0.32, 0.28, 0.23)
	_shared_rim_mat.roughness = 0.92

	GameState.cosmetic_changed.connect(apply_table_theme)
	GameState.table_size_changed.connect(func(_t): apply_table_size())
	GameState.play_mode_changed.connect(func(_m): _refresh_hybrid_glows())
	apply_table_theme()
	apply_table_size()


func _process(delta: float) -> void:
	# Pulso en rojo cuando resalto las piezas dadas vuelta
	if _shared_back_mat != null:
		if _highlight_facedown_active:
			_highlight_pulse_time += delta * 6.0
			var pulse: float = 0.72 + 0.28 * sin(_highlight_pulse_time)
			_shared_back_mat.set_shader_parameter("highlight_facedown_global", pulse)
		else:
			_shared_back_mat.set_shader_parameter("highlight_facedown_global", 0.0)

	# Evita que un cluster rote pieza por pieza y en vez de eso rote entero
	for cl in PuzzleCluster.active_rotating.duplicate():
		if cl.is_rotating():
			cl.step_visual_rotation(delta)
		else:
			PuzzleCluster.active_rotating.erase(cl)

	# mantiene el blob principal cerca de la mitad de la mesa a menos que el user lo toque
	if not is_macro_bag_mode() and not main_blob_player_anchored and main_blob != null and not main_blob.pieces.is_empty() and main_blob != _dragged_cluster:
		if not main_blob.is_any_reserved_or_dragged():
			var c: Vector3 = main_blob.get_center_world_pos()
			var offset := Vector3(STARTER_ANCHOR.x - c.x, 0.0, STARTER_ANCHOR.z - c.z)
			var dist: float = Vector2(offset.x, offset.z).length()
			if dist > 2.2:
				var pull: Vector3 = offset.normalized() * minf(dist - 2.2, delta * 3.8)
				main_blob.translate_xz(pull)


func set_camera(cam: Camera3D) -> void:
	_camera = cam


func set_highlight_facedown(active: bool) -> void:
	_highlight_facedown_active = active
	if not active and _shared_back_mat != null:
		_shared_back_mat.set_shader_parameter("highlight_facedown_global", 0.0)


func is_highlight_facedown_active() -> bool:
	return _highlight_facedown_active


## Redistribuye sobre la mesa las piezas sueltas que no están conectadas ni guardadas en un tray.
## Si alguna estaba reservada por un bot, la interrumpe primero para que el agente no quede apuntando a la nada.
func shuffle_unsorted_pieces() -> void:
	var blob_rect := Rect2()
	var has_blob: bool = (main_blob != null and main_blob.size() >= 2)
	if has_blob:
		blob_rect = main_blob.get_bounds_xz().grow(0.75)

	for p in pieces:
		if not is_instance_valid(p):
			continue
		if p.is_in_connected_cluster() or p.current_plate != null or p.is_dragged:
			continue
		if p.reserved_by != null and p.reserved_by.has_method("interrupt_piece"):
			p.reserved_by.interrupt_piece(p)

		var pos: Vector3 = get_dispersed_scatter_pos(blob_rect if has_blob else Rect2())
		p.position.x = pos.x
		p.position.z = pos.z
		p.is_sorted_in_pile = false
		_stack_counter += 1
		p.base_y = 0.032 + float(_stack_counter % 140) * 0.0014
		p.wake_animation()
		if p.cluster != null and p.cluster.is_singleton():
			p.cluster.sync_origin_from_piece(p)


func _build_table_surface() -> void:
	_table_mat = ShaderMaterial.new()
	_table_mat.shader = _felt_shader
	table_furniture = TableFurniture.new()
	table_furniture.name = "MainTableFurniture"
	add_child(table_furniture)
	table_furniture.build(GameState.get_table_dimensions(), _table_mat, 1.0)
	_table_mesh = table_furniture.felt_mesh


## Adapta el paño/mueble cuando cambia el tamaño de la mesa y re-clampea cajas, trays y piezas sueltas
## para que nada quede flotando fuera de los bordes.
func apply_table_size() -> void:
	var sz: Vector2 = GameState.get_table_dimensions()
	if table_furniture != null:
		table_furniture.resize(sz)
	elif _table_mesh != null and _table_mesh.mesh is PlaneMesh:
		(_table_mesh.mesh as PlaneMesh).size = sz
	if puzzle_box != null:
		puzzle_box.move_to_world_xz(puzzle_box.position.x, puzzle_box.position.z)
	if puzzle_box_bottom != null:
		puzzle_box_bottom.move_to_world_xz(puzzle_box_bottom.position.x, puzzle_box_bottom.position.z)
	for pl in plates:
		if is_instance_valid(pl):
			pl.move_to_world_xz(pl.position.x, pl.position.z)
	for p in pieces:
		if is_instance_valid(p) and p.current_plate == null and p.cluster != null and p.cluster.is_singleton():
			var clp: Vector3 = clamp_point_to_table(p.position, 1.1)
			if absf(clp.x - p.position.x) > 0.01 or absf(clp.z - p.position.z) > 0.01:
				p.cluster.place_singleton_at(p, clp, p.cluster.rotation_rad)
	if _camera != null and _camera.has_method("set_table_bounds"):
		_camera.set_table_bounds(sz, GameState.get_visible_hall_table_count() > 0)


func clamp_point_to_table(pt: Vector3, margin: float = 1.25) -> Vector3:
	var half: Vector2 = GameState.get_table_dimensions() * 0.5
	var mx: float = maxf(half.x - margin, 2.0)
	var mz: float = maxf(half.y - margin, 2.0)
	return Vector3(clampf(pt.x, -mx, mx), pt.y, clampf(pt.z, -mz, mz))


func apply_table_theme() -> void:
	if _table_mat == null:
		return
	var th: Dictionary = GameState.TABLE_THEMES.get(GameState.active_table_theme, GameState.TABLE_THEMES["cultist_teal"])
	_table_mat.set_shader_parameter("center_color", th["center"])
	_table_mat.set_shader_parameter("edge_color", th["edge"])
	_table_mat.set_shader_parameter("trim_color", th["trim"])


func _build_starter_anchor_emblem() -> void:
	var mark_root := Node3D.new()
	mark_root.name = "StarterAnchorMark"
	mark_root.position = STARTER_ANCHOR + Vector3(0.0, 0.006, 0.0)
	add_child(mark_root)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.36, 0.24, 0.36)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.47
	torus.rings = 32
	torus.ring_segments = 8
	ring.mesh = torus
	ring.material_override = mat
	mark_root.add_child(ring)

	var bar_x := MeshInstance3D.new()
	var px := PlaneMesh.new()
	px.size = Vector2(0.55, 0.04)
	bar_x.mesh = px
	bar_x.material_override = mat
	mark_root.add_child(bar_x)

	var bar_z := MeshInstance3D.new()
	var pz := PlaneMesh.new()
	pz.size = Vector2(0.04, 0.55)
	bar_z.mesh = pz
	bar_z.material_override = mat
	mark_root.add_child(bar_z)


func get_all_plates() -> Array[SortingPlate]:
	var out: Array[SortingPlate] = []
	out.append_array(plates)
	if is_instance_valid(puzzle_box_bottom):
		out.append(puzzle_box_bottom)
	return out


## Ajusta la cantidad de sorting trays visibles en sus slots laterales y les asigna los colores del cuadro actual.
func sync_sorting_plates(desired_count: int) -> void:
	var target: int = clampi(desired_count, 0, PLATE_DEFAULT_SLOTS.size())
	while plates.size() > target:
		var old_p: SortingPlate = plates.pop_back()
		if is_instance_valid(old_p):
			old_p.clear_all_pieces()
			old_p.queue_free()
	while plates.size() < target:
		var idx: int = plates.size()
		var plate := SortingPlate.new()
		var bucket_id: int = idx % JigsawGenerator.HUE_BUCKET_NAMES.size()
		plate.setup(idx, PLATE_DEFAULT_SLOTS[idx], bucket_id)
		plate.move_to_world_xz(PLATE_DEFAULT_SLOTS[idx].x, PLATE_DEFAULT_SLOTS[idx].z)
		_plates_root.add_child(plate)
		plates.append(plate)
	_apply_palette_colors_to_plates()


func _apply_palette_colors_to_plates() -> void:
	for i in range(plates.size()):
		var plate: SortingPlate = plates[i]
		if not is_instance_valid(plate):
			continue
		var bucket_id: int = i % JigsawGenerator.HUE_BUCKET_NAMES.size()
		plate.assigned_hue_bucket = bucket_id
		if bucket_id < current_palette_colors.size():
			plate.set_palette_color(current_palette_colors[bucket_id])


## Limpia el tablero anterior y genera un puzzle nuevo desde cero con la imagen y grilla pedidas.
## OJO: usa free() inmediato sobre piezas viejas para que sus Area3D no queden fantasma en el mismo frame.
func start_new_puzzle(image: Image, p_cols: int, p_rows: int) -> void:
	_dragged_cluster = null
	_dragged_plate = null
	_dragged_box = false
	_box_drag_moved = false
	_last_box_click_time_ms = -10000
	_suppress_box_os_dbl = false
	_hovered_piece = null
	_last_click_piece = null
	_piece_drag_moved = false
	main_blob = null
	main_blob_player_anchored = false

	for p in pieces:
		if is_instance_valid(p):
			p.free()
	pieces.clear()
	pieces_by_grid.clear()
	clusters.clear()
	PuzzleCluster.active_rotating.clear()

	for plate in get_all_plates():
		plate.clear_all_pieces()

	cols = p_cols
	rows = p_rows
	_merges_done = 0
	_puzzle_done = false
	_next_cluster_id = 1
	_stack_counter = 0

	_bag_target_counts.clear()
	_completed_bags.clear()
	_announced_human_ready = false
	if GameState.active_tier_index <= 1:
		_bag_cols = 1
		_bag_rows = 1
	elif GameState.active_tier_index <= 3:
		_bag_cols = 2
		_bag_rows = 2
	else:
		_bag_cols = 3
		_bag_rows = 2

	current_image = image
	current_texture = ImageTexture.create_from_image(image)

	var aspect: float = clampf(float(image.get_width()) / float(max(image.get_height(), 1)), 0.85, 1.80)
	var puzzle_w: float = BASE_PUZZLE_WIDTH
	var puzzle_h: float = BASE_PUZZLE_WIDTH / aspect
	cell_world_size = Vector2(puzzle_w / float(cols), puzzle_h / float(rows))

	if puzzle_box != null:
		var count_text: String = GameState.get_tier_piece_count_text(GameState.active_tier_index)
		puzzle_box.update_cover(current_texture, aspect, count_text, GameState.current_painting_title)
		puzzle_box.set_blind_vow(GameState.is_vow_active_and_intact("blind_canvas"))
	if puzzle_box_bottom != null:
		puzzle_box_bottom.update_dimensions(aspect)

	_shared_piece_mat = ShaderMaterial.new()
	_shared_piece_mat.shader = _piece_shader
	_shared_piece_mat.set_shader_parameter("painting_tex", current_texture)
	_shared_piece_mat.set_shader_parameter("is_back_face", false)
	_shared_piece_mat.set_shader_parameter("highlight_facedown_global", 0.0)

	_shared_back_mat = ShaderMaterial.new()
	_shared_back_mat.shader = _piece_shader
	_shared_back_mat.set_shader_parameter("painting_tex", current_texture)
	_shared_back_mat.set_shader_parameter("is_back_face", true)
	_shared_back_mat.set_shader_parameter("highlight_facedown_global", 0.0)

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var topo: Dictionary = JigsawGenerator.generate_topology(cols, rows, image, rng)
	var specs: Array[Dictionary] = topo["specs"]
	current_palette_colors = topo.get("palette_colors", JigsawGenerator.HUE_BUCKET_COLORS.duplicate())
	_apply_palette_colors_to_plates()
	var piece_meshes: Dictionary = JigsawMeshBuilder.build_puzzle_meshes(
		cols, rows, cell_world_size, topo["h_edges"], topo["v_edges"], _shared_rim_mat, rng
	)

	pieces_by_grid.resize(cols * rows)
	specs.shuffle()

	var fd_ratio: float = GameState.get_face_down_ratio()
	for spec in specs:
		var c: int = int(spec["col"])
		var r: int = int(spec["row"])
		var piece := PuzzlePiece.new()
		_stack_counter += 1
		var stack_y: float = 0.032 + float(_stack_counter % 140) * 0.0014
		var face_down: bool = randf() < fd_ratio
		var mesh_res: ArrayMesh = piece_meshes[Vector2i(c, r)]
		piece.setup(
			spec,
			Vector2i(cols, rows),
			cell_world_size,
			mesh_res,
			_shared_piece_mat,
			_shared_back_mat,
			stack_y,
			face_down
		)
		var pos: Vector3 = get_dispersed_scatter_pos()
		piece.position = Vector3(pos.x, stack_y, pos.z)
		piece.bag_id = mini(int((r * _bag_rows) / maxi(rows, 1)), _bag_rows - 1) * _bag_cols + mini(int((c * _bag_cols) / maxi(cols, 1)), _bag_cols - 1)
		_bag_target_counts[piece.bag_id] = int(_bag_target_counts.get(piece.bag_id, 0)) + 1
		_pieces_root.add_child(piece)
		pieces.append(piece)
		pieces_by_grid[r * cols + c] = piece

		# Arrancan las piezas sueltas con rotación random realista (múltiplos de 45 grados)
		var rand_rot: float = float(randi() % 8) * ROTATE_STEP_RAD
		var cl := PuzzleCluster.new(_next_cluster_id, piece, cell_world_size, rand_rot)
		_next_cluster_id += 1
		clusters.append(cl)

	for p in pieces:
		p.neighbors.clear()
		for d in NEIGHBOR_OFFSETS:
			var nb: PuzzlePiece = get_piece_at(p.col + d.x, p.row + d.y)
			if nb != null:
				p.neighbors.append(nb)
		if p.cluster != null:
			p.cluster.refresh_frontier()

	# En tiers 0-1 (Keystone mode) elegimos 1 o 2 piezas centrales doradas para el cierre humano
	if not is_macro_bag_mode():
		var interior: Array[PuzzlePiece] = []
		for p in pieces:
			if not p.is_border:
				interior.append(p)
		var center := Vector2(float(cols - 1) * 0.5, float(rows - 1) * 0.5)
		interior.sort_custom(func(a: PuzzlePiece, b: PuzzlePiece) -> bool:
			var da: float = Vector2(float(a.col), float(a.row)).distance_squared_to(center)
			var db: float = Vector2(float(b.col), float(b.row)).distance_squared_to(center)
			return da < db
		)
		var central_pool: Array[PuzzlePiece] = interior.slice(0, mini(4, interior.size()))
		central_pool.shuffle()
		var keystone_count: int = 1 if GameState.active_tier_index <= 0 else 2
		var respect_shadow_vow: bool = GameState.is_vow_active_and_intact(GameCatalog.VowId.SHADOW_SPREAD)
		var hybrid_active: bool = GameState.is_hybrid_human_gate_active()
		for i in range(mini(keystone_count, central_pool.size())):
			var kp: PuzzlePiece = central_pool[i]
			kp.is_keystone = true
			if not respect_shadow_vow:
				kp.flip_instant_face_up()
			kp.set_golden_glow(1.0 if hybrid_active else 0.0)

	var total_links: BigNumber = BigNumber.from_float(float(max(pieces.size() - 1, 1)))
	GameState.report_progress(0, total_links)
	board_rebuilt.emit(cols, rows)


func get_piece_at(c: int, r: int) -> PuzzlePiece:
	if c < 0 or c >= cols or r < 0 or r >= rows:
		return null
	var idx: int = r * cols + c
	if idx < 0 or idx >= pieces_by_grid.size():
		return null
	return pieces_by_grid[idx]


func get_neighbors(p: PuzzlePiece) -> Array[PuzzlePiece]:
	if p == null:
		var empty: Array[PuzzlePiece] = []
		return empty
	return p.neighbors


## Calcula una posición aleatoria válida dentro de la mesa según la cantidad de piezas.
## Evita caer debajo de las cajas, dentro de avoid_rect o en el centro (STARTER_ANCHOR), salvo un 10% de chance.
func get_dispersed_scatter_pos(avoid_rect: Rect2 = Rect2()) -> Vector3:
	var count_f: float = float(cols * rows)
	var half_table: Vector2 = GameState.get_table_dimensions() * 0.5
	var limit_x: float = maxf(half_table.x - 1.35, 5.0)
	var limit_z: float = maxf(half_table.y - 1.35, 3.8)
	var max_x: float
	var max_z: float
	var clear_x: float
	var clear_z: float
	if count_f <= 60.0:
		max_x = minf(7.4, limit_x)
		max_z = minf(4.6, limit_z)
		clear_x = 1.9
		clear_z = 1.4
	elif count_f <= 150.0:
		max_x = minf(9.4, limit_x)
		max_z = minf(5.8, limit_z)
		clear_x = 2.4
		clear_z = 1.8
	elif count_f <= 350.0:
		max_x = minf(12.6, limit_x)
		max_z = minf(7.8, limit_z)
		clear_x = 3.0
		clear_z = 2.2
	else:
		max_x = minf(16.5, limit_x)
		max_z = minf(10.2, limit_z)
		clear_x = 3.6
		clear_z = 2.6

	for _attempt in range(24):
		var x: float = randf_range(-max_x, max_x)
		var z: float = randf_range(-max_z, max_z)
		var candidate := Vector3(x, 0.04, z)
		if puzzle_box != null and puzzle_box.contains_point_with_margin(candidate, 0.65):
			continue
		if puzzle_box_bottom != null and puzzle_box_bottom.contains_point_with_margin(candidate, 0.65):
			continue
		if avoid_rect.size.x > 0.1 and avoid_rect.has_point(Vector2(x, z)):
			continue
		var dx: float = (x - STARTER_ANCHOR.x) / clear_x
		var dz: float = (z - STARTER_ANCHOR.z) / clear_z
		if dx * dx + dz * dz > 1.0 or randf() < 0.10:
			return candidate
	return Vector3(randf_range(-max_x, max_x), 0.04, randf_range(-max_z, max_z))


func get_color_pile_pos(hue_bucket: int) -> Vector3:
	var idx: int = clampi(hue_bucket, 0, COLOR_PILE_POSITIONS.size() - 1)
	var base: Vector3 = COLOR_PILE_POSITIONS[idx]
	var raw: Vector3 = base + Vector3(randf_range(-1.1, 1.1), 0.0, randf_range(-0.9, 0.9))
	return clamp_point_to_table(raw, 1.4)


func get_island_zone_pos(zone_index: int) -> Vector3:
	return clamp_point_to_table(ISLAND_ZONES[posmod(zone_index, ISLAND_ZONES.size())], 2.2)


func is_macro_bag_mode() -> bool:
	return (_bag_cols * _bag_rows) > 1


## Devuelve la zona espaciada sobre el paño donde se arma y estaciona cada bolsa macro.
func get_bag_zone_pos(bag_id: int) -> Vector3:
	if not is_macro_bag_mode():
		return STARTER_ANCHOR
	var bc: int = clampi(bag_id % maxi(_bag_cols, 1), 0, maxi(_bag_cols - 1, 0))
	var br: int = clampi(bag_id / maxi(_bag_cols, 1), 0, maxi(_bag_rows - 1, 0))
	var bag_w: float = (cell_world_size.x * float(cols)) / float(maxi(_bag_cols, 1))
	var bag_h: float = (cell_world_size.y * float(rows)) / float(maxi(_bag_rows, 1))
	var half_t: Vector2 = GameState.get_table_dimensions() * 0.5
	var step_x: float = clampf(bag_w + 2.6, 5.8, maxf((half_t.x * 1.1) / float(maxi(_bag_cols - 1, 1)), 6.2))
	var step_z: float = clampf(bag_h + 2.4, 5.6, maxf((half_t.y * 1.1) / float(maxi(_bag_rows - 1, 1)), 6.0))
	var nx: float = float(bc) - float(_bag_cols - 1) * 0.5
	var nz: float = float(br) - float(_bag_rows - 1) * 0.5
	var raw := Vector3(1.5 + nx * step_x, 0.0, nz * step_z)
	return clamp_point_to_table(raw, 2.5)


func is_cluster_bag_completed(cl: PuzzleCluster) -> bool:
	if cl == null or cl.pieces.is_empty() or not is_macro_bag_mode():
		return false
	for p in cl.pieces:
		if not _completed_bags.has(p.bag_id):
			return false
	return true


func get_snap_tolerance() -> float:
	return maxf(minf(cell_world_size.x, cell_world_size.y) * 0.50, 0.36)


## Intenta unir un cluster con sus vecinos cercanos usando un loop en cadena (si encaja uno, re-chequea).
## Las piezas boca abajo nunca encajan; el ángulo tiene tolerancia de auto-aim (~50 grados).
func try_snap_cluster(moving_cluster: PuzzleCluster, by_player: bool) -> int:
	if moving_cluster == null or moving_cluster.pieces.is_empty():
		return 0
	if moving_cluster.is_singleton() and moving_cluster.pieces[0].is_face_down:
		return 0
	# OJO: cerramos cualquier rotación suave en curso para evaluar el encaje contra el ángulo final real
	moving_cluster.snap_rotation_to_target()

	var tol: float = get_snap_tolerance()
	var total_merges: int = 0
	var active: PuzzleCluster = moving_cluster
	var keep_checking: bool = true

	while keep_checking:
		keep_checking = false
		var match_cluster: PuzzleCluster = null
		var snap_world_pos: Vector3 = active.get_center_world_pos()

		for p in active.pieces:
			if p.is_face_down:
				continue
			for nb in get_neighbors(p):
				if nb.is_face_down or nb.cluster == active or nb.cluster == null:
					continue
				if nb.is_dragged:
					continue
				# Auto aim
				if PuzzleCluster.angle_diff_abs(active.rotation_rad, nb.cluster.rotation_rad) > AUTO_AIM_ROT_TOL_RAD:
					continue
				# revisa cercania de la pieza con el lugar donde va
				var expected_p: Vector3 = nb.cluster.get_expected_world_pos_for(p.col, p.row)
				var dist: float = Vector2(p.position.x, p.position.z).distance_to(Vector2(expected_p.x, expected_p.z))
				if dist <= tol:
					match_cluster = nb.cluster
					snap_world_pos = (p.position + nb.position) * 0.5
					break
			if match_cluster != null:
				break

		if match_cluster != null:
			active = merge_clusters(match_cluster, active, snap_world_pos, by_player)
			total_merges += 1
			keep_checking = true

	return total_merges


## Fusiona dos clusters en uno solo, interrumpe reservas de bots, acredita recompensa y chequea fin de puzzle.
## Asegura que el main_blob (o el bloque más grande) sea el keeper para evitar el teleport del puzzle por toda la mesa.
func merge_clusters(target_cluster: PuzzleCluster, incoming_cluster: PuzzleCluster, fx_pos: Vector3, by_player: bool) -> PuzzleCluster:
	if target_cluster == null or incoming_cluster == null or target_cluster == incoming_cluster:
		return target_cluster

	var keeper: PuzzleCluster = target_cluster
	var absorbed: PuzzleCluster = incoming_cluster
	if absorbed == main_blob or (keeper != main_blob and incoming_cluster.size() > target_cluster.size()):
		keeper = incoming_cluster
		absorbed = target_cluster

	var has_keystone: bool = _cluster_has_keystone(keeper) or _cluster_has_keystone(absorbed)
	var is_keystone_snap: bool = by_player and has_keystone
	var distinct_bags: bool = is_macro_bag_mode() and _clusters_have_distinct_bags(keeper, absorbed)
	# Solo damos el premio de Macro-Bag si al menos uno de los dos clusters unidos ya es una bolsa completa (evita farmear singletons en la costura).
	var involves_completed_bag: bool = is_cluster_bag_completed(keeper) or is_cluster_bag_completed(absorbed)
	var is_macro_bag_join: bool = by_player and distinct_bags and involves_completed_bag

	_straighten_keeper_on_merge(keeper, by_player)

	for p in absorbed.pieces:
		if p.reserved_by != null and p.reserved_by.has_method("interrupt_piece"):
			p.reserved_by.interrupt_piece(p)

	var merged_piece_count: int = absorbed.size()
	keeper.absorb(absorbed)
	clusters.erase(absorbed)
	_update_main_blob_on_merge(keeper, by_player)

	# Siempre limpiamos `is_keystone` y el brillo dorado aunque lo haya encastrado un bot en FULL_IDLE.
	if has_keystone:
		for p in keeper.pieces:
			if p.is_keystone:
				p.is_keystone = false
				p.set_golden_glow(0.0)
	if distinct_bags:
		for p in keeper.pieces:
			if p.golden_glow > 0.0:
				p.set_golden_glow(0.0)

	_merges_done += 1
	var base_reward: BigNumber = GameState.get_piece_credit_value()
	var bonus_mult: float = 1.0 + GameState.get_island_merge_bonus_rate() * float(mini(merged_piece_count - 1, 10))
	var reward: BigNumber = base_reward.mul_float(bonus_mult).floor_bn()
	if is_keystone_snap or is_macro_bag_join:
		var frenzy_bonus: BigNumber = base_reward.mul_float(GameState.KEYSTONE_INSTANT_MULT).floor_bn()
		reward = reward.add(frenzy_bonus)
		GameState.trigger_golden_frenzy()

	GameState.add_credits(reward, not by_player)
	GameState.report_progress(_merges_done, BigNumber.from_float(float(max(pieces.size() - 1, 1))))
	SfxSynth.play("snap", 0.08)
	connection_made_at.emit(fx_pos, reward, by_player)

	if clusters.size() <= 1 and not _puzzle_done:
		_handle_puzzle_completed(keeper)
	elif is_macro_bag_mode() and not _puzzle_done:
		_check_bag_completed(keeper, by_player)
	elif not is_macro_bag_mode() and not _puzzle_done and not _announced_human_ready and GameState.is_hybrid_human_gate_active():
		if _are_only_keystones_remaining():
			_announced_human_ready = true
			human_milestone_ready.emit("YOUR TURN — Place the glowing gold piece for 10× Cr + 4× Frenzy!")

	return keeper


func _cluster_has_keystone(cl: PuzzleCluster) -> bool:
	if cl == null:
		return false
	for p in cl.pieces:
		if p.is_keystone:
			return true
	return false


func _clusters_have_distinct_bags(a: PuzzleCluster, b: PuzzleCluster) -> bool:
	if a == null or b == null or a.pieces.is_empty() or b.pieces.is_empty():
		return false
	var bags_a: Dictionary = {}
	for p in a.pieces:
		bags_a[p.bag_id] = true
	for p in b.pieces:
		if bags_a.has(p.bag_id):
			return false
	return true


## Detecta cuando una bolsa macro queda 100% armada por separado, la ilumina en dorado
## y (en modo Hybrid) la estaciona girada un múltiplo de 45° para el cierre manual.
func _check_bag_completed(keeper: PuzzleCluster, by_player: bool) -> void:
	if keeper == null or keeper.pieces.is_empty():
		return
	var bid: int = keeper.pieces[0].bag_id
	if _completed_bags.has(bid):
		return
	for p in keeper.pieces:
		if p.bag_id != bid:
			return
	var target_count: int = int(_bag_target_counts.get(bid, -1))
	if target_count <= 0 or keeper.size() != target_count:
		return

	_completed_bags[bid] = true
	var hybrid_active: bool = GameState.is_hybrid_human_gate_active()
	if hybrid_active:
		for p in keeper.pieces:
			p.set_golden_glow(0.85)

	if not by_player and hybrid_active:
		var zone_pos: Vector3 = get_bag_zone_pos(bid)
		var center: Vector3 = keeper.get_center_world_pos()
		keeper.translate_xz(Vector3(zone_pos.x - center.x, 0.0, zone_pos.z - center.z))
		var rand_rot: float = ROTATE_STEP_RAD * float(randi_range(1, 7))
		keeper.set_rotation_around_pivot(rand_rot, keeper.get_center_world_pos(), true)

	if hybrid_active and _completed_bags.size() >= _bag_target_counts.size() and not _announced_human_ready:
		_announced_human_ready = true
		human_milestone_ready.emit("YOUR TURN — Rotate (R) & join the %d glowing sections for 10× Cr + 4× Frenzy!" % _bag_target_counts.size())


## Enciende o apaga el brillo dorado de piezas/secciones al cambiar entre Auto, Hybrid y Manual.
func _refresh_hybrid_glows() -> void:
	if _puzzle_done:
		return
	var hybrid_active: bool = GameState.is_hybrid_human_gate_active()
	if not hybrid_active:
		_announced_human_ready = false
		for p in pieces:
			if is_instance_valid(p) and p.golden_glow > 0.0:
				p.set_golden_glow(0.0)
		return
	if not is_macro_bag_mode():
		for p in pieces:
			if is_instance_valid(p) and p.is_keystone:
				p.set_golden_glow(1.0)
		if _are_only_keystones_remaining() and not _announced_human_ready:
			_announced_human_ready = true
			human_milestone_ready.emit("YOUR TURN — Place the glowing gold piece for 10× Cr + 4× Frenzy!")
	else:
		for cl in clusters:
			if is_cluster_bag_completed(cl):
				for p in cl.pieces:
					p.set_golden_glow(0.85)
		if _completed_bags.size() >= _bag_target_counts.size() and not _announced_human_ready:
			_announced_human_ready = true
			human_milestone_ready.emit("YOUR TURN — Rotate (R) & join the %d glowing sections for 10× Cr + 4× Frenzy!" % _bag_target_counts.size())


func _are_only_keystones_remaining() -> bool:
	var non_keystone_clusters: int = 0
	var remaining_keystones: int = 0
	for cl in clusters:
		if cl.pieces.is_empty():
			continue
		var has_normal: bool = false
		for p in cl.pieces:
			if p.is_keystone:
				remaining_keystones += 1
			else:
				has_normal = true
		if has_normal:
			non_keystone_clusters += 1
	return remaining_keystones > 0 and non_keystone_clusters <= 1


## Endereza el cluster que absorbe si lo armó un bot o si es una pieza suelta dentro del rango de auto-aim.
## Si el jugador ya ancló el main_blob, no lo toca para respetar dónde lo dejó.
func _straighten_keeper_on_merge(keeper: PuzzleCluster, by_player: bool) -> void:
	# rota y posiciona el cluster principal
	if keeper == main_blob and main_blob_player_anchored:
		return
	var rot_abs: float = absf(keeper.rotation_rad)
	var straighten_auto: bool = (not by_player) and rot_abs > 0.01
	var straighten_singleton: bool = keeper.size() == 1 and rot_abs <= AUTO_AIM_ROT_TOL_RAD
	if straighten_auto or straighten_singleton:
		keeper.set_rotation_around_pivot(0.0, keeper.get_center_world_pos(), true)


func _update_main_blob_on_merge(keeper: PuzzleCluster, by_player: bool) -> void:
	if main_blob == null or main_blob.pieces.is_empty() or keeper.size() > main_blob.size():
		main_blob = keeper
	if keeper == main_blob and by_player:
		main_blob_player_anchored = true


## Cierra el puzzle al quedar 1 solo cluster, alinea al centro si el jugador no lo ancló y notifica a GameState.
func _handle_puzzle_completed(keeper: PuzzleCluster) -> void:
	_puzzle_done = true
	for p in keeper.pieces:
		if p.is_keystone:
			p.is_keystone = false
		p.set_golden_glow(0.0)
	# alinea todo el puzzle a menos que el player lo haya tocado
	keeper.set_rotation_around_pivot(0.0, keeper.get_center_world_pos(), true)
	if not main_blob_player_anchored:
		var final_center: Vector3 = keeper.get_center_world_pos()
		keeper.translate_xz(Vector3(STARTER_ANCHOR.x - final_center.x, 0.0, STARTER_ANCHOR.z - final_center.z))
	SfxSynth.play("complete", 0.01)
	GameState.mark_puzzle_completed()


func move_cluster_to_world_pos(cl: PuzzleCluster, piece_anchor: PuzzlePiece, world_xz: Vector3) -> void:
	if cl == null or piece_anchor == null:
		return
	var clamped: Vector3 = clamp_point_to_table(world_xz, 0.9)
	var delta := Vector3(clamped.x - piece_anchor.position.x, 0.0, clamped.z - piece_anchor.position.z)
	cl.translate_xz(delta)


# --- Helpers para automatizacion ---

func get_largest_cluster() -> PuzzleCluster:
	if main_blob != null and not main_blob.pieces.is_empty() and main_blob.size() > 1:
		return main_blob
	var best: PuzzleCluster = null
	for cl in clusters:
		if cl.size() > 1 and (best == null or cl.size() > best.size()):
			best = cl
	return best


func get_face_down_piece_for_flipper(from_pos: Vector3) -> PuzzlePiece:
	var best: PuzzlePiece = null
	var best_d2: float = INF
	for p in pieces:
		# Excluimos piezas que ya están en plena animación de volteo para que 12 flippers en modo Blink
		# no se amontonen sobre la misma pieza antes de que `is_face_down` cambie a mitad de animación.
		if is_instance_valid(p) and p.is_face_down and not p.is_flipping() and p.is_available_for_agent():
			var dx: float = p.position.x - from_pos.x
			var dz: float = p.position.z - from_pos.z
			var d2: float = dx * dx + dz * dz
			if d2 < best_d2:
				best_d2 = d2
				best = p
	return best


func get_face_down_count() -> int:
	var c: int = 0
	for p in pieces:
		if is_instance_valid(p) and p.is_face_down:
			c += 1
	return c


func find_plate_for_drop(world_pos: Vector3) -> SortingPlate:
	for plate in get_all_plates():
		if plate.contains_world_point(world_pos) and plate.has_space():
			return plate
	return null


## Elige el mejor sorting tray para una pieza según su hue_bucket (o el menos lleno si no coincide),
## usando la base de la caja como último fallback gratuito.
func find_best_plate_for_hue(hue_bucket: int) -> SortingPlate:
	# Intenta encontrar el mejor sorting plate para una pieza
	# TODO Mejorar esto es mendio wonky
	for plate in plates:
		if is_instance_valid(plate) and plate.assigned_hue_bucket == hue_bucket and plate.has_space():
			return plate

	var best_open: SortingPlate = null
	var best_fill: int = 999999
	for plate in plates:
		if is_instance_valid(plate) and plate.has_space():
			var fill: int = plate.stored_pieces.size()
			if fill < best_fill:
				best_fill = fill
				best_open = plate
	if best_open != null:
		return best_open

	# si no hay trays compradas usa la caja de fallback
	if is_instance_valid(puzzle_box_bottom) and puzzle_box_bottom.has_space():
		return puzzle_box_bottom
	return null


## Elige la mejor pieza suelta para el bot Sorter evaluando prioridades por puntaje (menor score gana).
func get_unsorted_piece_for_sorter(from_pos: Vector3 = Vector3.ZERO) -> PuzzlePiece:
	var smart_sort: bool = GameState.has_research("precision_sorting")
	var has_open_plate: bool = is_instance_valid(puzzle_box_bottom) and puzzle_box_bottom.has_space()
	var open_plate_buckets: Dictionary = {}
	for pl in plates:
		if is_instance_valid(pl) and pl.has_space():
			has_open_plate = true
			if pl.assigned_hue_bucket >= 0:
				open_plate_buckets[pl.assigned_hue_bucket] = true

	var best_piece: PuzzlePiece = null
	var best_score: float = INF
	for p in pieces:
		var score: float = _score_sorter_candidate(p, from_pos, smart_sort, open_plate_buckets, has_open_plate)
		if score < best_score:
			best_score = score
			best_piece = p
	return best_piece


## Puntúa una pieza candidata para ordenar (INF la descarta).
## Prioridad: bordes (con research) -> tonos que tienen tray abierto -> resto suelto -> ya apiladas por color.
func _score_sorter_candidate(
	p: PuzzlePiece,
	from_pos: Vector3,
	smart_sort: bool,
	open_plate_buckets: Dictionary,
	has_open_plate: bool
) -> float:
	if not is_instance_valid(p) or p.is_face_down or not p.is_available_for_agent():
		return INF
	if p.is_in_connected_cluster() or p.current_plate != null:
		return INF

	var dx: float = p.position.x - from_pos.x
	var dz: float = p.position.z - from_pos.z
	var d2: float = dx * dx + dz * dz

	if p.is_sorted_in_pile:
		return (3.0e9 + d2) if has_open_plate else INF
	if smart_sort and p.is_border:
		return d2
	if open_plate_buckets.has(p.hue_bucket):
		return 1.0e9 + d2
	return 2.0e9 + d2


## Busca en las trays una pieza a colocar
## la automatizacion intenta usar los platos antes que las piesas sueltas en la mesa
func find_any_plated_frontier_match(ignore_agent: Node = null) -> Dictionary:
	var main_hits: Array[Dictionary] = []
	var other_hits: Array[Dictionary] = []
	var hybrid_gate: bool = GameState.is_hybrid_human_gate_active()
	var macro_bags: bool = is_macro_bag_mode()

	for plate in get_all_plates():
		if plate == null or not is_instance_valid(plate):
			continue
		for p in plate.stored_pieces:
			if not is_instance_valid(p) or p.is_face_down or p.cluster == null:
				continue
			if hybrid_gate and p.is_keystone:
				continue
			if p.cluster.is_any_reserved_or_dragged(ignore_agent):
				continue
			for nb in get_neighbors(p):
				if nb.is_face_down or nb.cluster == null or nb.cluster == p.cluster:
					continue
				if hybrid_gate and nb.is_keystone:
					continue
				if hybrid_gate and macro_bags and p.bag_id != nb.bag_id:
					continue
				if nb.is_dragged:
					continue
				# no se arman piezas en los trays, las piezas salen para afuera only (TODO: no se si esta ok)
				if nb.current_plate != null:
					continue
				var entry: Dictionary = {
					"piece": p,
					"cluster": p.cluster,
					"anchor_cluster": nb.cluster,
					"anchor_piece": nb,
					"target_world_pos": nb.cluster.get_expected_world_pos_for(p.col, p.row),
					"same_hue": (p.hue_bucket == nb.hue_bucket),
					"from_plate": true,
				}
				if nb.cluster == main_blob or nb.cluster.size() > 1:
					main_hits.append(entry)
				else:
					other_hits.append(entry)

	if not main_hits.is_empty():
		return main_hits[randi() % main_hits.size()]
	if not other_hits.is_empty():
		return other_hits[randi() % other_hits.size()]
	return {}


## Busca un encaje disponible alrededor de target_cluster para que lo arme la automatización.
## Prioriza piezas que están en trays (bonus de plato) y luego coincidencia de tono si se pide.
func find_frontier_match_for_cluster(
	target_cluster: PuzzleCluster,
	border_only: bool = false,
	prefer_hue: int = -1,
	ignore_agent: Node = null
) -> Dictionary:
	if target_cluster == null:
		return {}

	var plated_matches: Array[Dictionary] = []
	var normal_matches: Array[Dictionary] = []
	var seen_candidates: Dictionary = {}
	var hybrid_gate: bool = GameState.is_hybrid_human_gate_active()
	var macro_bags: bool = is_macro_bag_mode()

	var search_pieces: Array[PuzzlePiece] = target_cluster.frontier_pieces if not target_cluster.frontier_pieces.is_empty() else target_cluster.pieces
	for anchor in search_pieces:
		if anchor.is_face_down:
			continue
		if hybrid_gate and anchor.is_keystone:
			continue
		for nb in get_neighbors(anchor):
			if nb.is_face_down or nb.cluster == target_cluster or nb.cluster == null:
				continue
			if hybrid_gate and nb.is_keystone:
				continue
			if hybrid_gate and macro_bags and anchor.bag_id != nb.bag_id:
				continue
			# RED FLAG: nunca dejes que una isla chica arrastre al main_blob hacia ella
			if nb.cluster == main_blob and target_cluster != main_blob:
				continue
			if border_only and not nb.is_border:
				continue
			if nb.cluster.is_any_reserved_or_dragged(ignore_agent):
				continue
			if seen_candidates.has(nb):
				continue
			seen_candidates[nb] = true

			var entry: Dictionary = {
				"piece": nb,
				"cluster": nb.cluster,
				"anchor_cluster": target_cluster,
				"anchor_piece": anchor,
				"target_world_pos": target_cluster.get_expected_world_pos_for(nb.col, nb.row),
				"same_hue": (prefer_hue >= 0 and nb.hue_bucket == prefer_hue),
				"from_plate": nb.get_plate_bonus_active(),
			}
			if nb.get_plate_bonus_active():
				plated_matches.append(entry)
			else:
				normal_matches.append(entry)

	if not plated_matches.is_empty():
		return plated_matches[randi() % plated_matches.size()]
	if prefer_hue >= 0:
		var hue_hits: Array[Dictionary] = []
		for m in normal_matches:
			if bool(m["same_hue"]):
				hue_hits.append(m)
		if not hue_hits.is_empty():
			return hue_hits[randi() % hue_hits.size()]
	if not normal_matches.is_empty():
		return normal_matches[randi() % normal_matches.size()]
	return {}


func find_lookalike_piece(real_piece: PuzzlePiece, match_by_shape: bool) -> PuzzlePiece:
	var candidates: Array[PuzzlePiece] = []
	var hybrid_gate: bool = GameState.is_hybrid_human_gate_active()
	for p in pieces:
		if p == real_piece or p.is_face_down or p.is_in_connected_cluster() or not p.is_available_for_agent():
			continue
		if hybrid_gate and p.is_keystone:
			continue
		if match_by_shape and p.shape_code == real_piece.shape_code:
			candidates.append(p)
		elif (not match_by_shape) and p.hue_bucket == real_piece.hue_bucket:
			candidates.append(p)
	if not candidates.is_empty():
		return candidates[randi() % candidates.size()]
	return real_piece


func find_seed_piece(border_only: bool, desired_hue: int = -1) -> PuzzlePiece:
	var loose_candidates: Array[PuzzlePiece] = []
	var plated_candidates: Array[PuzzlePiece] = []
	var hybrid_gate: bool = GameState.is_hybrid_human_gate_active()
	var macro_bags: bool = is_macro_bag_mode()
	for p in pieces:
		if p.is_face_down or p.is_in_connected_cluster() or not p.is_available_for_agent():
			continue
		if hybrid_gate and p.is_keystone:
			continue
		if border_only and not p.is_border:
			continue
		if desired_hue >= 0 and p.hue_bucket != desired_hue:
			continue
		var has_nb: bool = false
		for nb in get_neighbors(p):
			if hybrid_gate and nb.is_keystone:
				continue
			if hybrid_gate and macro_bags and p.bag_id != nb.bag_id:
				continue
			if not nb.is_face_down and (not border_only or nb.is_border):
				has_nb = true
				break
		if has_nb:
			if p.current_plate == null:
				loose_candidates.append(p)
			else:
				plated_candidates.append(p)

	if not loose_candidates.is_empty():
		return loose_candidates[randi() % loose_candidates.size()]
	if not plated_candidates.is_empty():
		return plated_candidates[randi() % plated_candidates.size()]
	return null


# --- Interacciones del jugador ---

func _unhandled_input(event: InputEvent) -> void:
	if _camera == null:
		return
	if event is InputEventKey:
		_handle_key_input(event as InputEventKey)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)


func _handle_key_input(key_event: InputEventKey) -> void:
	if key_event.echo:
		return
	if key_event.keycode == KEY_TAB:
		set_highlight_facedown(key_event.pressed)
		get_viewport().set_input_as_handled()
		return
	if key_event.pressed and key_event.keycode == KEY_F:
		var flip_target: PuzzlePiece = _hovered_piece
		if flip_target == null and _dragged_cluster != null and _dragged_cluster.is_singleton():
			flip_target = _dragged_cluster.pieces[0]
		if is_instance_valid(flip_target) and flip_target.toggle_flip():
			player_flipped_piece.emit()
		get_viewport().set_input_as_handled()
		return
	var dir_sign: float = float(KEY_ROT_SIGNS.get(key_event.keycode, 0.0))
	if not key_event.pressed or dir_sign == 0.0:
		return

	var rot_target: PuzzleCluster = _dragged_cluster
	if rot_target == null and is_instance_valid(_hovered_piece):
		rot_target = _hovered_piece.cluster
	if rot_target == null or rot_target.pieces.is_empty():
		return

	var pivot: Vector3 = _drag_last_table_pt if rot_target == _dragged_cluster else rot_target.get_center_world_pos()
	rot_target.rotate_by(dir_sign * ROTATE_STEP_RAD, pivot)
	if rot_target == main_blob and rot_target.size() > 1:
		main_blob_player_anchored = true
	player_rotated_piece.emit()
	get_viewport().set_input_as_handled()


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if _dragged_cluster != null and mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		var dir_sign: float = -1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
		_dragged_cluster.rotate_by(dir_sign * ROTATE_STEP_RAD, _drag_last_table_pt)
		player_rotated_piece.emit()
		get_viewport().set_input_as_handled()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if mb.pressed:
		_handle_left_press(mb)
	elif _dragged_cluster != null:
		_end_drag_cluster()
		get_viewport().set_input_as_handled()
	elif _dragged_plate != null:
		_end_drag_plate()
		get_viewport().set_input_as_handled()
	elif _dragged_box:
		_end_drag_box()
		get_viewport().set_input_as_handled()


## Resuelve el click izquierdo en orden de prioridad: pieza -> sorting tray -> tapa de la caja.
## OJO: filtra el doble click nativo del SO sobre la caja cuando venimos de clickear otra cosa o arrastrarla,
## para no abrir/cerrar la imagen de referencia por accidente.
func _handle_left_press(mb: InputEventMouseButton) -> void:
	var hit_piece: PuzzlePiece = _raycast_piece(mb.position)
	if hit_piece != null:
		_last_box_click_time_ms = -10000
		_suppress_box_os_dbl = true
		_last_box_drag_end_ms = Time.get_ticks_msec()
		var now_ms: int = Time.get_ticks_msec()
		if hit_piece == _last_click_piece and (now_ms - _last_click_time_ms) <= DOUBLE_CLICK_MS:
			# El flip es un toggle, por si queres poner una pieza boca abajo de nuevo (es una tecnica)
			if hit_piece.toggle_flip():
				player_flipped_piece.emit()
			_last_click_piece = null
			get_viewport().set_input_as_handled()
			return

		_last_click_piece = hit_piece
		_last_click_time_ms = now_ms
		_begin_drag_cluster(hit_piece, mb.position)
		get_viewport().set_input_as_handled()
		return

	var hit_plate: SortingPlate = _raycast_plate(mb.position)
	if hit_plate != null:
		_last_box_click_time_ms = -10000
		_suppress_box_os_dbl = true
		_last_box_drag_end_ms = Time.get_ticks_msec()
		_begin_drag_plate(hit_plate, mb.position)
		get_viewport().set_input_as_handled()
		return

	var hit_box: PuzzleBox = _raycast_box(mb.position)
	if hit_box != null:
		var now_box_ms: int = Time.get_ticks_msec()
		var allow_os_dbl: bool = mb.double_click and not (_suppress_box_os_dbl and (now_box_ms - _last_box_drag_end_ms) <= 1000)
		_suppress_box_os_dbl = false
		if allow_os_dbl or (now_box_ms - _last_box_click_time_ms) <= DOUBLE_CLICK_MS:
			_last_box_click_time_ms = -10000
			if not GameState.is_vow_active_and_intact("blind_canvas"):
				box_reference_toggled.emit()
			get_viewport().set_input_as_handled()
			return
		_last_box_click_time_ms = now_box_ms
		_begin_drag_box(mb.position)
		get_viewport().set_input_as_handled()


func _handle_mouse_motion(motion: InputEventMouseMotion) -> void:
	if _dragged_cluster != null:
		if not _piece_drag_moved:
			if motion.position.distance_to(_piece_drag_start_screen) <= DRAG_MOVE_THRESHOLD_PX:
				return
			_piece_drag_moved = true
			_drag_last_table_pt = _screen_to_table(motion.position)
			player_dragged_piece.emit()
		var table_pt: Vector3 = _screen_to_table(motion.position)
		var delta_xz := Vector3(table_pt.x - _drag_last_table_pt.x, 0.0, table_pt.z - _drag_last_table_pt.z)
		_drag_last_table_pt = table_pt
		_dragged_cluster.translate_xz(delta_xz)
	elif _dragged_plate != null:
		var table_pt: Vector3 = _screen_to_table(motion.position)
		_dragged_plate.move_to_world_xz(table_pt.x + _drag_plate_offset.x, table_pt.z + _drag_plate_offset.z)
	elif _dragged_box and puzzle_box != null:
		if motion.position.distance_to(_box_drag_start_screen) > 6.0:
			_box_drag_moved = true
		if _box_drag_moved:
			var table_pt: Vector3 = _screen_to_table(motion.position)
			puzzle_box.move_to_world_xz(table_pt.x + _drag_box_offset.x, table_pt.z + _drag_box_offset.z)
	else:
		var hit_piece: PuzzlePiece = _raycast_piece(motion.position)
		if hit_piece != _hovered_piece:
			if is_instance_valid(_hovered_piece):
				_hovered_piece.set_hovered(false)
			_hovered_piece = hit_piece
			if is_instance_valid(_hovered_piece):
				_hovered_piece.set_hovered(true)


## Inicia el arrastre de un cluster: interrumpe bots si lo tenían reservado, lo saca de cualquier tray
## y marca main_blob_player_anchored si el jugador movió el bloque principal.
func _begin_drag_cluster(piece: PuzzlePiece, screen_pos: Vector2) -> void:
	var cl: PuzzleCluster = piece.cluster
	if cl == null:
		return

	for p in cl.pieces:
		if p.reserved_by != null and p.reserved_by.has_method("interrupt_piece"):
			p.reserved_by.interrupt_piece(p)
		if p.current_plate != null:
			p.current_plate.remove_piece(p)
		p.is_sorted_in_pile = false

	_dragged_cluster = cl
	_piece_drag_start_screen = screen_pos
	_piece_drag_moved = false
	_dragged_cluster.set_dragged(true)
	if cl == main_blob and cl.size() > 1:
		main_blob_player_anchored = true
	if cl.is_singleton():
		_stack_counter += 1
		cl.set_base_y(0.032 + float(_stack_counter % 140) * 0.0014)

	_drag_last_table_pt = _screen_to_table(screen_pos)
	SfxSynth.play("pickup", 0.08)


## Suelta el cluster arrastrado: primero intenta encajarlo con vecinos; si es pieza suelta y cae en un tray, conserva su rotación.
func _end_drag_cluster() -> void:
	var cl: PuzzleCluster = _dragged_cluster
	_dragged_cluster = null
	if cl == null or cl.pieces.is_empty():
		return

	cl.set_dragged(false)
	var was_dragged: bool = _piece_drag_moved
	_piece_drag_moved = false

	var merges: int = try_snap_cluster(cl, true)
	if merges > 0:
		return

	if cl.is_singleton():
		var piece: PuzzlePiece = cl.pieces[0]
		var plate: SortingPlate = find_plate_for_drop(piece.position)
		if plate != null:
			var slot_pos: Vector3 = plate.get_next_slot_world_pos()
			# Conservamos cl.target_rotation_rad al guardar en un tray para que no funcione como "enderezador gratis".
			cl.place_singleton_at(piece, slot_pos, cl.target_rotation_rad)
			plate.add_piece(piece)
			if was_dragged:
				player_dropped_piece_in_plate.emit()
			SfxSynth.play("drop", 0.05)
			return

	SfxSynth.play("drop", 0.08)


func _begin_drag_plate(plate: SortingPlate, screen_pos: Vector2) -> void:
	_dragged_plate = plate
	plate.set_drag_lifted(true)
	var table_pt: Vector3 = _screen_to_table(screen_pos)
	_drag_plate_offset = Vector3(plate.position.x - table_pt.x, 0.0, plate.position.z - table_pt.z)


func _end_drag_plate() -> void:
	if _dragged_plate != null:
		_dragged_plate.set_drag_lifted(false)
		_dragged_plate = null


func _begin_drag_box(screen_pos: Vector2) -> void:
	if puzzle_box == null:
		return
	_dragged_box = true
	_box_drag_start_screen = screen_pos
	_box_drag_moved = false
	puzzle_box.set_drag_lifted(true)
	var table_pt: Vector3 = _screen_to_table(screen_pos)
	_drag_box_offset = Vector3(puzzle_box.position.x - table_pt.x, 0.0, puzzle_box.position.z - table_pt.z)


func _end_drag_box() -> void:
	_dragged_box = false
	if _box_drag_moved:
		_last_box_click_time_ms = -10000
		_suppress_box_os_dbl = true
		_last_box_drag_end_ms = Time.get_ticks_msec()
	_box_drag_moved = false
	if puzzle_box != null:
		puzzle_box.set_drag_lifted(false)


## Proyecta un rayo desde pantalla contra la capa 2 (piezas) usando Area3D.
func _raycast_piece(screen_pos: Vector2) -> PuzzlePiece:
	var from: Vector3 = _camera.project_ray_origin(screen_pos)
	var dir: Vector3 = _camera.project_ray_normal(screen_pos)
	var to: Vector3 = from + dir * 80.0

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, 2)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var res: Dictionary = space.intersect_ray(query)
	if not res.is_empty():
		var collider: Object = res["collider"]
		if collider != null and collider.has_meta("piece"):
			var p: PuzzlePiece = collider.get_meta("piece")
			if is_instance_valid(p):
				return p
	return null


## Proyecta un rayo desde pantalla contra la capa 4 (sorting trays y base de la caja).
func _raycast_plate(screen_pos: Vector2) -> SortingPlate:
	var from: Vector3 = _camera.project_ray_origin(screen_pos)
	var dir: Vector3 = _camera.project_ray_normal(screen_pos)
	var to: Vector3 = from + dir * 80.0

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, 4)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var res: Dictionary = space.intersect_ray(query)
	if not res.is_empty():
		var collider: Object = res["collider"]
		if collider != null and collider.has_meta("plate"):
			var pl: SortingPlate = collider.get_meta("plate")
			if is_instance_valid(pl):
				return pl
	return null


## Proyecta un rayo desde pantalla contra la capa 8 (tapa de la caja de referencia).
func _raycast_box(screen_pos: Vector2) -> PuzzleBox:
	var from: Vector3 = _camera.project_ray_origin(screen_pos)
	var dir: Vector3 = _camera.project_ray_normal(screen_pos)
	var to: Vector3 = from + dir * 80.0

	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, 8)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var res: Dictionary = space.intersect_ray(query)
	if not res.is_empty():
		var collider: Object = res["collider"]
		if collider != null and collider.has_meta("puzzle_box"):
			var b: PuzzleBox = collider.get_meta("puzzle_box")
			if is_instance_valid(b):
				return b
	return null


## Intersecta el rayo del mouse con el plano horizontal de la mesa (y = 0).
func _screen_to_table(screen_pos: Vector2) -> Vector3:
	var from: Vector3 = _camera.project_ray_origin(screen_pos)
	var dir: Vector3 = _camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return Vector3.ZERO
	var t: float = -from.y / dir.y
	return from + dir * t
