## Representa un grupo rígido de 1 o más piezas encastradas que se mueven y rotan juntas.
## Todas las piezas del cluster comparten un origen virtual `origin_world_pos` (dónde caería la celda `(0, 0)`
## del cuadro a este ángulo) para garantizar posiciones exactas sin deriva acumulada.
class_name PuzzleCluster
extends RefCounted

# Lista estática con solo los clusters que están interpolando rotación en este momento.
# En tableros de 1,000+ piezas esto evita recorrer 1,000 clusters quietos por frame:
# cada cluster se anota al empezar a girar y se saca apenas termina.
static var active_rotating: Array[PuzzleCluster] = []

var cluster_id: int = 0
var origin_world_pos: Vector3 = Vector3.ZERO
var rotation_rad: float = 0.0
var target_rotation_rad: float = 0.0
var _rot_pivot_xz: Vector3 = Vector3.ZERO
var cell_size: Vector2 = Vector2(0.68, 0.68)
var pieces: Array[PuzzlePiece] = []
var frontier_pieces: Array[PuzzlePiece] = []
var is_border_cluster: bool = false
var primary_hue_bucket: int = -1
var base_y: float = 0.025


func _init(id: int, initial_piece: PuzzlePiece, p_cell_size: Vector2, initial_rot: float = 0.0) -> void:
	cluster_id = id
	cell_size = p_cell_size
	rotation_rad = wrapf(initial_rot, -PI, PI)
	target_rotation_rad = rotation_rad
	pieces.append(initial_piece)
	initial_piece.cluster = self
	initial_piece.set_rotation_rad_immediate(rotation_rad)
	sync_origin_from_piece(initial_piece)
	_rot_pivot_xz = get_center_world_pos()
	is_border_cluster = initial_piece.is_border
	primary_hue_bucket = initial_piece.hue_bucket
	base_y = initial_piece.base_y


func size() -> int:
	return pieces.size()


func is_singleton() -> bool:
	return pieces.size() == 1


func get_expected_world_pos_for(col: int, row: int) -> Vector3:
	var local := Vector2(float(col) * cell_size.x, float(row) * cell_size.y).rotated(rotation_rad)
	return Vector3(
		origin_world_pos.x + local.x,
		base_y,
		origin_world_pos.z + local.y
	)


func get_center_world_pos() -> Vector3:
	if pieces.is_empty():
		return origin_world_pos
	var sum := Vector3.ZERO
	for p in pieces:
		sum += p.position
	var c: Vector3 = sum / float(pieces.size())
	c.y = 0.0
	return c


func get_bounds_xz() -> Rect2:
	if pieces.is_empty():
		return Rect2(origin_world_pos.x, origin_world_pos.z, 1.0, 1.0)
	var min_x: float = INF
	var max_x: float = -INF
	var min_z: float = INF
	var max_z: float = -INF
	for p in pieces:
		min_x = minf(min_x, p.position.x)
		max_x = maxf(max_x, p.position.x)
		min_z = minf(min_z, p.position.z)
		max_z = maxf(max_z, p.position.z)
	return Rect2(min_x - cell_size.x, min_z - cell_size.y, (max_x - min_x) + cell_size.x * 2.0, (max_z - min_z) + cell_size.y * 2.0)


func sync_origin_from_piece(p: PuzzlePiece) -> void:
	var local := Vector2(float(p.col) * cell_size.x, float(p.row) * cell_size.y).rotated(rotation_rad)
	origin_world_pos.x = p.position.x - local.x
	origin_world_pos.z = p.position.z - local.y


## Coloca un cluster de 1 sola pieza en `world_xz` con rotación `new_rot_rad` de forma atómica.
##
## Por qué existe (el bug de salir volando al vacío):
## Si movés o rotás la pieza sin recalcular `origin_world_pos` al mismo tiempo, el origen virtual `(0, 0)`
## queda desfasado en otro lugar/ángulo de la mesa. En el siguiente sync rígido o giro, el offset `(col, row)`
## se rota respecto a ese origen viejo y la pieza sale disparada fuera de la mesa hacia el vacío.
func place_singleton_at(piece: PuzzlePiece, world_xz: Vector3, new_rot_rad: float = 0.0) -> void:
	if piece == null or not is_singleton() or pieces[0] != piece:
		return
	rotation_rad = wrapf(new_rot_rad, -PI, PI)
	target_rotation_rad = rotation_rad
	piece.position.x = world_xz.x
	piece.position.z = world_xz.z
	piece.set_rotation_rad_immediate(rotation_rad)
	sync_origin_from_piece(piece)
	_rot_pivot_xz = Vector3(world_xz.x, 0.0, world_xz.z)
	active_rotating.erase(self)


func translate_xz(delta_xz: Vector3, clamp_x: float = -1.0, clamp_z: float = -1.0) -> void:
	var half_table: Vector2 = GameState.get_table_dimensions() * 0.5
	var eff_cx: float = clamp_x if clamp_x > 0.0 else maxf(half_table.x - 1.1, 3.0)
	var eff_cz: float = clamp_z if clamp_z > 0.0 else maxf(half_table.y - 1.1, 3.0)
	var center: Vector3 = get_center_world_pos()
	var next_cx: float = clampf(center.x + delta_xz.x, -eff_cx, eff_cx)
	var next_cz: float = clampf(center.z + delta_xz.z, -eff_cz, eff_cz)
	var actual_dx: float = next_cx - center.x
	var actual_dz: float = next_cz - center.z

	origin_world_pos.x += actual_dx
	origin_world_pos.z += actual_dz
	_rot_pivot_xz.x += actual_dx
	_rot_pivot_xz.z += actual_dz
	for p in pieces:
		p.position.x += actual_dx
		p.position.z += actual_dz


## Rota todo el cluster alrededor de `pivot_xz` sumando `delta_rad` a la rotación objetivo.
func rotate_by(delta_rad: float, pivot_xz: Vector3, instant: bool = false) -> void:
	set_rotation_around_pivot(target_rotation_rad + delta_rad, pivot_xz, instant)


func set_rotation_around_pivot(new_rot: float, pivot_xz: Vector3, instant: bool = false) -> void:
	target_rotation_rad = wrapf(new_rot, -PI, PI)
	_rot_pivot_xz = Vector3(pivot_xz.x, 0.0, pivot_xz.z)
	if instant:
		snap_rotation_to_target()
	elif is_rotating():
		if not active_rotating.has(self):
			active_rotating.append(self)
	else:
		active_rotating.erase(self)


func is_rotating() -> bool:
	return absf(wrapf(target_rotation_rad - rotation_rad, -PI, PI)) > 0.0005


func snap_rotation_to_target() -> void:
	var delta: float = wrapf(target_rotation_rad - rotation_rad, -PI, PI)
	if absf(delta) < 0.00001:
		rotation_rad = target_rotation_rad
		active_rotating.erase(self)
		return
	_apply_rigid_rotation_step(delta, _rot_pivot_xz)
	rotation_rad = target_rotation_rad
	_sync_all_pieces_rigid()
	active_rotating.erase(self)


func step_visual_rotation(delta_sec: float) -> void:
	var diff: float = wrapf(target_rotation_rad - rotation_rad, -PI, PI)
	if absf(diff) <= 0.004:
		snap_rotation_to_target()
		return
	var step: float = diff * clampf(delta_sec * 18.0, 0.0, 1.0)
	_apply_rigid_rotation_step(step, _rot_pivot_xz)
	if not is_rotating():
		snap_rotation_to_target()


func _apply_rigid_rotation_step(delta_rad: float, pivot_xz: Vector3) -> void:
	rotation_rad = wrapf(rotation_rad + delta_rad, -PI, PI)
	var rel_origin := Vector2(origin_world_pos.x - pivot_xz.x, origin_world_pos.z - pivot_xz.z).rotated(delta_rad)
	origin_world_pos.x = pivot_xz.x + rel_origin.x
	origin_world_pos.z = pivot_xz.z + rel_origin.y
	_sync_all_pieces_rigid()


func _sync_all_pieces_rigid() -> void:
	for p in pieces:
		var exact: Vector3 = get_expected_world_pos_for(p.col, p.row)
		p.position.x = exact.x
		p.position.z = exact.z
		p.set_rotation_rad_immediate(rotation_rad)


static func angle_diff_abs(a: float, b: float) -> float:
	return absf(wrapf(a - b, -PI, PI))


func set_dragged(dragged: bool) -> void:
	for p in pieces:
		p.is_dragged = dragged
		p.wake_animation()


func set_lifted(lifted: bool) -> void:
	for p in pieces:
		p.set_lifted(lifted)


func set_base_y(y: float) -> void:
	base_y = y
	for p in pieces:
		p.base_y = y
		p.wake_animation()


func is_any_reserved_or_dragged(ignore_agent: Node = null) -> bool:
	for p in pieces:
		if p.is_dragged:
			return true
		if p.reserved_by != null and p.reserved_by != ignore_agent:
			return true
	return false


func reserve_all(agent: Node) -> void:
	for p in pieces:
		p.reserved_by = agent


func unreserve_all(agent: Node) -> void:
	for p in pieces:
		if p.reserved_by == agent:
			p.reserved_by = null
			p.set_lifted(false)


func refresh_frontier() -> void:
	frontier_pieces.clear()
	for p in pieces:
		for nb in p.neighbors:
			if nb.cluster != self:
				frontier_pieces.append(p)
				break


## Fusiona `other` dentro de `self` cuando dos piezas/clusters encastran.
## Primero clava cualquier rotación pendiente, baja `base_y` a `0.012` (para que los bloques armados
## queden apenas por debajo de piezas sueltas), saca las piezas de cualquier plato/pila,
## recalcula sus posiciones exactas en la grilla del cluster ganador y actualiza la frontera libre.
func absorb(other: PuzzleCluster) -> void:
	if other == self:
		return
	snap_rotation_to_target()
	base_y = 0.012
	for p in pieces:
		if p.current_plate != null:
			p.current_plate.remove_piece(p)
		p.is_sorted_in_pile = false
		p.base_y = base_y
		p.set_rotation_rad_immediate(rotation_rad)
		p.wake_animation()

	for p in other.pieces:
		if p.current_plate != null:
			p.current_plate.remove_piece(p)
		p.cluster = self
		p.is_sorted_in_pile = false
		p.base_y = base_y
		var exact: Vector3 = get_expected_world_pos_for(p.col, p.row)
		p.position.x = exact.x
		p.position.z = exact.z
		p.set_rotation_rad_immediate(rotation_rad)
		p.trigger_snap_flash()
		pieces.append(p)
		if p.is_border:
			is_border_cluster = true

	other.pieces.clear()
	other.frontier_pieces.clear()
	active_rotating.erase(other)
	refresh_frontier()
