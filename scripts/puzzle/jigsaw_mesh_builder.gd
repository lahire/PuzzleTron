## Constructor de meshes 3D para piezas de rompecabezas usando la curva Bézier cúbica
## de 3 segmentos de Draradech (https://draradech.github.io/jigsaw/jigsaw.html).
## Si querés repasar la intuición geométrica de las Bézier cúbicas y sus manejadores,
## mirá la charla de Freya Holmér: https://www.youtube.com/watch?v=aVwxzDHniEw
class_name JigsawMeshBuilder
extends RefCounted

const PIECE_THICKNESS: float = 0.036
const CURVE_SUBDIVISIONS: int = 6 # 6 pasos * 3 segmentos Bézier = 18 puntos suaves por borde con pestaña
const TAB_SIZE: float = 0.105     # Proporción clásica tipo Ravensburger (~21% de diámetro de pestaña)
const EDGE_JITTER: float = 0.038  # Asimetría orgánica distinta por cada borde
const CORNER_JITTER: float = 0.045 # Desplazamiento sutil en esquinas internas de la grilla


static func _eval_cubic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var u: float = 1.0 - t
	return (u * u * u) * p0 + (3.0 * u * u * t) * p1 + (3.0 * u * t * t) * p2 + (t * t * t) * p3


## Muestrea la curva de Draradech (3 segmentos Bézier cúbicos enlazados) entre `start_pt` y `end_pt`
## en coordenadas normalizadas de grilla. Los 10 puntos de control `P0..P9` en espacio `(largo, ancho)`
## dibujan cuello, cabeza de la pestaña y hombro de regreso, modulados por `EDGE_JITTER` para que no haya
## dos cortes iguales. Si `sign_dir == 0` (borde exterior del cuadro), devuelve solo la recta de 2 puntos.
static func _sample_draradech_edge(
	start_pt: Vector2,
	end_pt: Vector2,
	sign_dir: int,
	rng: RandomNumberGenerator
) -> PackedVector2Array:
	var pts := PackedVector2Array()
	if sign_dir == 0:
		pts.append(start_pt)
		pts.append(end_pt)
		return pts

	var edge_vec: Vector2 = end_pt - start_pt
	# Vector perpendicular hacia la derecha del sentido start -> end
	var perp_vec := Vector2(-edge_vec.y, edge_vec.x)
	var flip: float = float(sign_dir)

	var a: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var b: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var c: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var d: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var e: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var t: float = TAB_SIZE * rng.randf_range(0.90, 1.10)

	# 10 puntos de control P0..P9 de Draradech en coordenadas (largo l, ancho w)
	var c_pts: Array[Vector2] = [
		Vector2(0.0, 0.0),
		Vector2(0.2, flip * a),
		Vector2(0.5 + b + d, flip * (-t + c)),
		Vector2(0.5 - t + b, flip * (t + c)),
		Vector2(0.5 - 2.0 * t + b - d, flip * (3.0 * t + c)),
		Vector2(0.5 + 2.0 * t + b - d, flip * (3.0 * t + c)),
		Vector2(0.5 + t + b, flip * (t + c)),
		Vector2(0.5 + b + d, flip * (-t + c)),
		Vector2(0.8, flip * e),
		Vector2(1.0, 0.0),
	]

	var world_ctrl: Array[Vector2] = []
	for lw in c_pts:
		world_ctrl.append(start_pt + edge_vec * lw.x + perp_vec * lw.y)

	pts.append(world_ctrl[0])
	var seg_starts: Array[int] = [0, 3, 6]
	for seg_idx in seg_starts:
		var p0: Vector2 = world_ctrl[seg_idx]
		var p1: Vector2 = world_ctrl[seg_idx + 1]
		var p2: Vector2 = world_ctrl[seg_idx + 2]
		var p3: Vector2 = world_ctrl[seg_idx + 3]
		for step in range(1, CURVE_SUBDIVISIONS + 1):
			var u: float = float(step) / float(CURVE_SUBDIVISIONS)
			pts.append(_eval_cubic_bezier(p0, p1, p2, p3, u))
	return pts


## Genera un `ArrayMesh` exacto para cada celda `Vector2i(col, row)` del puzzle `cols x rows`
## (superficie 0 = cara superior con el arte, superficie 1 = canto 3D de cartón).
##
## Por qué muestreamos cada costura UNA sola vez y la invertimos al armar el borde inferior/izquierdo:
## si cada pieza calculara su propio borde por separado (aunque usara la misma fórmula), el jitter
## aleatorio o diferencias de coma flotante dejarían rendijas visibles o z-fighting entre vecinas.
## Al compartir la misma polilínea y recorrerla al revés en la pieza adyacente, el encastre es cero-luz.
static func build_puzzle_meshes(
	cols: int,
	rows: int,
	cell_world_size: Vector2,
	h_edge_signs: Array, # (rows - 1) x cols
	v_edge_signs: Array, # rows x (cols - 1)
	rim_material: Material,
	rng: RandomNumberGenerator
) -> Dictionary:
	# 1. Esquinas compartidas (rows + 1) x (cols + 1); solo desplazamos esquinas internas para conservar el marco recto
	var corners: Array = []
	for r in range(rows + 1):
		var row_c: Array[Vector2] = []
		for c in range(cols + 1):
			var jx: float = 0.0
			var jy: float = 0.0
			if c > 0 and c < cols:
				jx = rng.randf_range(-CORNER_JITTER, CORNER_JITTER)
			if r > 0 and r < rows:
				jy = rng.randf_range(-CORNER_JITTER, CORNER_JITTER)
			row_c.append(Vector2(float(c) + jx, float(r) + jy))
		corners.append(row_c)

	# 2. Costuras horizontales compartidas (izquierda -> derecha)
	var h_polylines: Array = []
	for r in range(rows + 1):
		var row_p: Array[PackedVector2Array] = []
		for c in range(cols):
			var sign_dir: int = 0 if (r == 0 or r == rows) else int(h_edge_signs[r - 1][c])
			row_p.append(_sample_draradech_edge(corners[r][c], corners[r][c + 1], sign_dir, rng))
		h_polylines.append(row_p)

	# 3. Costuras verticales compartidas (arriba -> abajo)
	var v_polylines: Array = []
	for r in range(rows):
		var row_p: Array[PackedVector2Array] = []
		for c in range(cols + 1):
			var sign_dir: int = 0 if (c == 0 or c == cols) else int(v_edge_signs[r][c - 1])
			row_p.append(_sample_draradech_edge(corners[r][c], corners[r + 1][c], sign_dir, rng))
		v_polylines.append(row_p)

	# 4. Arma el polígono cerrado en sentido horario (top -> right -> bottom invertido -> left invertido)
	var meshes: Dictionary = {}
	for r in range(rows):
		for c in range(cols):
			var poly := PackedVector2Array()
			# Borde superior: izq -> der (omitimos el último punto porque ya empieza el borde derecho)
			var top_e: PackedVector2Array = h_polylines[r][c]
			for i in range(top_e.size() - 1):
				poly.append(top_e[i])
			# Borde derecho: arriba -> abajo
			var right_e: PackedVector2Array = v_polylines[r][c + 1]
			for i in range(right_e.size() - 1):
				poly.append(right_e[i])
			# Borde inferior: der -> izq (¡invertido para compartir exactamente los vértices de la fila de abajo!)
			var bot_e: PackedVector2Array = h_polylines[r + 1][c]
			for i in range(bot_e.size() - 1, 0, -1):
				poly.append(bot_e[i])
			# Borde izquierdo: abajo -> arriba (¡invertido para compartir exactamente los vértices de la col izquierda!)
			var left_e: PackedVector2Array = v_polylines[r][c]
			for i in range(left_e.size() - 1, 0, -1):
				poly.append(left_e[i])

			meshes[Vector2i(c, r)] = _build_piece_array_mesh(poly, c, r, cols, rows, cell_world_size, rim_material)

	return meshes


## Convierte el polígono 2D de una pieza en un `ArrayMesh` 3D de 2 superficies:
## - Superficie 0: cara superior (+Y) con UV global del cuadro y UV2 local de celda.
## - Superficie 1: canto extruido de cartón (`PIECE_THICKNESS` hasta `y = 0`).
##
## Gotcha clave de Godot 4 (winding horario en +Y):
## Godot 4 usa sentido HORARIO como cara frontal para `cull_back`, y `Geometry2D.triangulate_polygon()`
## no garantiza el sentido en 3D al proyectar al plano XZ. Mirando desde `+Y` hacia `-Y`, un triángulo
## horario `(v0 -> v1 -> v2)` cumple `(v1 - v0).cross(v2 - v0).y <= 0.0`; si da `> 0.0`, invertimos
## `i1`/`i2` —sin este chequeo la pieza queda invisible desde arriba por backface culling.
static func _build_piece_array_mesh(
	poly: PackedVector2Array,
	col: int,
	row: int,
	cols: int,
	rows: int,
	cell_world_size: Vector2,
	rim_material: Material
) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var n: int = poly.size()
	if n < 3:
		return mesh

	var center_grid := Vector2(float(col) + 0.5, float(row) + 0.5)
	var inv_grid := Vector2(1.0 / float(cols), 1.0 / float(rows))

	# --- Superficie 0: Cara superior (pintura o dorso del shader) ---
	var tri_indices: PackedInt32Array = Geometry2D.triangulate_polygon(poly)
	if tri_indices.is_empty():
		return mesh

	var top_verts := PackedVector3Array()
	var top_norms := PackedVector3Array()
	var top_uvs := PackedVector2Array()
	var top_uv2s := PackedVector2Array()
	top_verts.resize(n)
	top_norms.resize(n)
	top_uvs.resize(n)
	top_uv2s.resize(n)

	for i in range(n):
		var pt: Vector2 = poly[i]
		var local: Vector2 = pt - center_grid
		top_verts[i] = Vector3(local.x * cell_world_size.x, PIECE_THICKNESS, local.y * cell_world_size.y)
		top_norms[i] = Vector3.UP
		top_uvs[i] = Vector2(pt.x * inv_grid.x, pt.y * inv_grid.y)
		top_uv2s[i] = local

	# Asegura winding horario mirando desde +Y para que cull_back no oculte la cara superior
	var fixed_indices := PackedInt32Array()
	fixed_indices.resize(tri_indices.size())
	for t in range(0, tri_indices.size(), 3):
		var i0: int = tri_indices[t]
		var i1: int = tri_indices[t + 1]
		var i2: int = tri_indices[t + 2]
		var v0: Vector3 = top_verts[i0]
		var v1: Vector3 = top_verts[i1]
		var v2: Vector3 = top_verts[i2]
		var cross_y: float = (v1 - v0).cross(v2 - v0).y
		if cross_y > 0.0:
			fixed_indices[t] = i0
			fixed_indices[t + 1] = i2
			fixed_indices[t + 2] = i1
		else:
			fixed_indices[t] = i0
			fixed_indices[t + 1] = i1
			fixed_indices[t + 2] = i2

	var top_arrays: Array = []
	top_arrays.resize(Mesh.ARRAY_MAX)
	top_arrays[Mesh.ARRAY_VERTEX] = top_verts
	top_arrays[Mesh.ARRAY_NORMAL] = top_norms
	top_arrays[Mesh.ARRAY_TEX_UV] = top_uvs
	top_arrays[Mesh.ARRAY_TEX_UV2] = top_uv2s
	top_arrays[Mesh.ARRAY_INDEX] = fixed_indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, top_arrays)

	# --- Superficie 1: Canto lateral de cartón troquelado ---
	var rim_verts := PackedVector3Array()
	var rim_norms := PackedVector3Array()
	var rim_indices := PackedInt32Array()

	for i in range(n):
		var j: int = (i + 1) % n
		var a_top: Vector3 = top_verts[i]
		var b_top: Vector3 = top_verts[j]
		var a_bot := Vector3(a_top.x, 0.0, a_top.z)
		var b_bot := Vector3(b_top.x, 0.0, b_top.z)

		var edge_d: Vector3 = b_top - a_top
		# Normal saliente en XZ (como el polígono va horario visto desde +Y, hacia afuera queda a la izquierda: (dz, 0, -dx))
		var out_n := Vector3(edge_d.z, 0.0, -edge_d.x)
		if out_n.length_squared() < 1e-8:
			continue
		out_n = out_n.normalized()

		var base_idx: int = rim_verts.size()
		rim_verts.append(a_top)
		rim_verts.append(b_top)
		rim_verts.append(b_bot)
		rim_verts.append(a_bot)
		rim_norms.append(out_n)
		rim_norms.append(out_n)
		rim_norms.append(out_n)
		rim_norms.append(out_n)

		# Mismo chequeo horario en Godot 4 para el canto: el frente es -(b-a)x(c-a), así que (b-a)x(c-a).dot(out_n) <= 0
		var tri_n: Vector3 = (b_top - a_top).cross(a_bot - a_top)
		if tri_n.dot(out_n) <= 0.0:
			rim_indices.append(base_idx)
			rim_indices.append(base_idx + 1)
			rim_indices.append(base_idx + 2)
			rim_indices.append(base_idx)
			rim_indices.append(base_idx + 2)
			rim_indices.append(base_idx + 3)
		else:
			rim_indices.append(base_idx)
			rim_indices.append(base_idx + 2)
			rim_indices.append(base_idx + 1)
			rim_indices.append(base_idx)
			rim_indices.append(base_idx + 3)
			rim_indices.append(base_idx + 2)

	var rim_arrays: Array = []
	rim_arrays.resize(Mesh.ARRAY_MAX)
	rim_arrays[Mesh.ARRAY_VERTEX] = rim_verts
	rim_arrays[Mesh.ARRAY_NORMAL] = rim_norms
	rim_arrays[Mesh.ARRAY_INDEX] = rim_indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, rim_arrays)
	if rim_material != null:
		mesh.surface_set_material(1, rim_material)

	return mesh
