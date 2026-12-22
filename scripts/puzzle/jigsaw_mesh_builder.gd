class_name JigsawMeshBuilder
extends RefCounted

## Crea el arraymesh de la pieza de rompecabezas usando el algoritmo Draradech 3-segment Cubic Bezier jigsaw puzzle
# Robado de gh con algunos toques.
# aca hay mucho room para optimizar

const PIECE_THICKNESS: float = 0.036
const CURVE_SUBDIVISIONS: int = 6 # 6 steps * 3 Bezier segments = 18 smooth points per tabbed edge
const TAB_SIZE: float = 0.105     # Classic Ravensburger tab proportion (~21% total tab diameter)
const EDGE_JITTER: float = 0.038  # Organic asymmetry per edge
const CORNER_JITTER: float = 0.045 # Subtle organic vertex displacement on interior grid corners


static func _eval_cubic_bezier(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var u: float = 1.0 - t
	return (u * u * u) * p0 + (3.0 * u * u * t) * p1 + (3.0 * u * t * t) * p2 + (t * t * t) * p3


## Samples Draradech's 3-segment cubic Bezier curve from corner `start_pt` to `end_pt`
## in normalized grid coordinates. Returns intermediate + end points (excluding start_pt, including end_pt)
## OR full polyline including start_pt and end_pt when `include_endpoints` is true.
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
	# Perpendicular vector pointing outward to the right of start->end
	var perp_vec := Vector2(-edge_vec.y, edge_vec.x)
	var flip: float = float(sign_dir)

	var a: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var b: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var c: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var d: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var e: float = rng.randf_range(-EDGE_JITTER, EDGE_JITTER)
	var t: float = TAB_SIZE * rng.randf_range(0.90, 1.10)

	# Draradech P0..P9 control points in (length l, width w) coordinates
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


## Generates exact matching ArrayMesh objects for every cell in a cols x rows puzzle.
## Returns Dictionary keyed by Vector2i(col, row) -> ArrayMesh (surface 0 = top art, surface 1 = 3D cardboard rim).
static func build_puzzle_meshes(
	cols: int,
	rows: int,
	cell_world_size: Vector2,
	h_edge_signs: Array, # (rows - 1) x cols
	v_edge_signs: Array, # rows x (cols - 1)
	rim_material: Material,
	rng: RandomNumberGenerator
) -> Dictionary:
	# 1. Shared grid corners (rows + 1) x (cols + 1) with organic jitter on interior vertices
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

	# 2. Sample every horizontal edge (rows + 1) x cols from left -> right
	var h_polylines: Array = []
	for r in range(rows + 1):
		var row_p: Array[PackedVector2Array] = []
		for c in range(cols):
			var sign_dir: int = 0 if (r == 0 or r == rows) else int(h_edge_signs[r - 1][c])
			row_p.append(_sample_draradech_edge(corners[r][c], corners[r][c + 1], sign_dir, rng))
		h_polylines.append(row_p)

	# 3. Sample every vertical edge rows x (cols + 1) from top -> bottom
	var v_polylines: Array = []
	for r in range(rows):
		var row_p: Array[PackedVector2Array] = []
		for c in range(cols + 1):
			var sign_dir: int = 0 if (c == 0 or c == cols) else int(v_edge_signs[r][c - 1])
			row_p.append(_sample_draradech_edge(corners[r][c], corners[r + 1][c], sign_dir, rng))
		v_polylines.append(row_p)

	# 4. Assemble closed polygon & 3D ArrayMesh for each cell (c, r)
	var meshes: Dictionary = {}
	for r in range(rows):
		for c in range(cols):
			var poly := PackedVector2Array()
			# Top edge: left -> right (exclude final point since Right edge starts with it)
			var top_e: PackedVector2Array = h_polylines[r][c]
			for i in range(top_e.size() - 1):
				poly.append(top_e[i])
			# Right edge: top -> bottom
			var right_e: PackedVector2Array = v_polylines[r][c + 1]
			for i in range(right_e.size() - 1):
				poly.append(right_e[i])
			# Bottom edge: right -> left (reversed!)
			var bot_e: PackedVector2Array = h_polylines[r + 1][c]
			for i in range(bot_e.size() - 1, 0, -1):
				poly.append(bot_e[i])
			# Left edge: bottom -> top (reversed!)
			var left_e: PackedVector2Array = v_polylines[r][c]
			for i in range(left_e.size() - 1, 0, -1):
				poly.append(left_e[i])

			meshes[Vector2i(c, r)] = _build_piece_array_mesh(poly, c, r, cols, rows, cell_world_size, rim_material)

	return meshes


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

	# --- Surface 0: Top face (textured with painting OR card-back shader) ---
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

	# Guarantee +Y front-facing CLOCKWISE winding for Godot 4 cull_back:
	# Viewed from +Y looking down -Y, clockwise (v0 -> v1 -> v2) has (v1 - v0).cross(v2 - v0).y < 0.0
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

	# --- Surface 1: 3D die-cut cardboard side rim ---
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
		# Outward normal in XZ (polygon goes clockwise in XZ viewed from +Y, so outward is left-perp (dz, 0, -dx))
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

		# Verify outward CLOCKWISE winding for Godot 4: front normal is -(b-a)x(c-a), so (b-a)x(c-a).dot(out_n) <= 0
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
