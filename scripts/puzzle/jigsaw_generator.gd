## Generador lógico de la topología del puzzle (`cols x rows`):
## decide qué bordes llevan saliente/hueco, muestrea el color de cada celda sobre la imagen
## y agrupa las piezas en buckets de color adaptativos antes de construir los meshes 3D.
class_name JigsawGenerator
extends RefCounted

const HUE_BUCKET_NAMES: Array[String] = [
	"Crimson",
	"Ochre",
	"Emerald",
	"Cobalt",
	"Amethyst",
	"Umber",
]

const HUE_BUCKET_COLORS: Array[Color] = [
	Color(0.82, 0.26, 0.26), # 0: Red/Warm
	Color(0.90, 0.72, 0.24), # 1: Yellow/Orange
	Color(0.24, 0.66, 0.44), # 2: Green
	Color(0.24, 0.52, 0.82), # 3: Cyan/Blue
	Color(0.64, 0.32, 0.74), # 4: Purple/Magenta
	Color(0.48, 0.46, 0.44), # 5: Neutral/Dark/Light
]


## Genera la topología completa del rompecabezas y sus paletas por pieza.
## Cada costura interna se sortea una sola vez (`+1` / `-1`): la celda vecina lee el signo opuesto
## (`-h_edges`, `-v_edges`) para garantizar encastre 1:1, y los bordes exteriores quedan en `0` (rectos).
## Devuelve `{ "specs": Array[Dictionary], "h_edges": Array, "v_edges": Array, "palette_colors": Array[Color] }`.
static func generate_topology(cols: int, rows: int, image: Image = null, rng: RandomNumberGenerator = null) -> Dictionary:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()

	# Bordes internos horizontales de la pieza (rows - 1) x cols
	var h_edges: Array = []
	for r in range(rows - 1):
		var sign_row: Array[int] = []
		for c in range(cols):
			sign_row.append(1 if rng.randi() % 2 == 0 else -1)
		h_edges.append(sign_row)

	# Bordes internos verticales: rows x (cols - 1)
	var v_edges: Array = []
	for r in range(rows):
		var sign_row: Array[int] = []
		for c in range(cols - 1):
			sign_row.append(1 if rng.randi() % 2 == 0 else -1)
		v_edges.append(sign_row)

	var specs: Array[Dictionary] = []
	for r in range(rows):
		for c in range(cols):
			var top_e: int = 0 if r == 0 else -h_edges[r - 1][c]
			var bottom_e: int = 0 if r == rows - 1 else h_edges[r][c]
			var left_e: int = 0 if c == 0 else -v_edges[r][c - 1]
			var right_e: int = 0 if c == cols - 1 else v_edges[r][c]

			var flat_count: int = int(top_e == 0) + int(right_e == 0) + int(bottom_e == 0) + int(left_e == 0)
			var is_border: bool = flat_count >= 1
			var is_corner: bool = flat_count >= 2
			var edges_v := Vector4(float(top_e), float(right_e), float(bottom_e), float(left_e))

			var color_info: Dictionary = _sample_cell_color_info(image, c, r, cols, rows)
			var dom_col: Color = color_info["color"]
			var bucket: int = classify_hue_bucket(dom_col)

			specs.append({
				"col": c,
				"row": r,
				"edges": edges_v,
				"is_border": is_border,
				"is_corner": is_corner,
				"shape_code": compute_shape_code(edges_v),
				"dominant_color": dom_col,
				"color_variance": float(color_info["variance"]),
				"hue_bucket": bucket,
			})

	var palette_colors: Array[Color] = _cluster_painting_colors(specs, HUE_BUCKET_NAMES.size())

	return {
		"specs": specs,
		"h_edges": h_edges,
		"v_edges": v_edges,
		"palette_colors": palette_colors,
	}


## Agrupamiento de piezas por color usando k-means++ determinista en espacio RGB perceptual.
##
## Por qué NO usamos buckets HSV fijos de arcoíris (`classify_hue_bucket`):
## En pinturas al óleo apagadas o tenebristas (ej. Rembrandt, Vermeer), casi toda la imagen tiene
## saturación baja o tonos tierra/oscuros; con un arcoíris fijo, el 85-95% de las piezas caía en
## 1 o 2 buckets ("piel" y "negro") y los platos de colores quedaban casi vacíos o inutilizables.
##
## Cómo lo resuelve k-means++ (https://es.wikipedia.org/wiki/K-means%2B%2B):
## 1. Elige `k` semillas lo más separadas posible dentro de la pintura real (`_pick_farthest_seeds`).
## 2. Si la imagen es casi uniforme (test plano), reparte por módulo y genera una paleta graduada.
## 3. Refina 5 iteraciones de k-means y reordena los grupos de mayor a menor cantidad de piezas
##    para que los primeros platos siempre reciban los colores más frecuentes del cuadro.
static func _cluster_painting_colors(specs: Array[Dictionary], k: int) -> Array[Color]:
	if specs.is_empty() or k <= 0:
		return HUE_BUCKET_COLORS.duplicate()

	var centroids: Array[Color] = _pick_farthest_seeds(specs, k)
	var first_col: Color = centroids[0]

	# Si la pintura es casi sólida (ej. textura de prueba), repartimos parejo por grilla
	var spread_max: float = 0.0
	for i in range(1, centroids.size()):
		spread_max = maxf(spread_max, _color_dist_sq(first_col, centroids[i]))
	if spread_max < 0.0005:
		for i in range(specs.size()):
			specs[i]["hue_bucket"] = i % k
		var fallback_pal: Array[Color] = []
		for i in range(k):
			var shade: float = lerpf(-0.18, 0.18, float(i) / float(maxi(k - 1, 1)))
			fallback_pal.append(first_col.lightened(shade) if shade >= 0.0 else first_col.darkened(-shade))
		return fallback_pal

	# 2. 5 iteraciones rápidas alcanzan para estabilizar 6 centroides sobre la grilla
	var counts: PackedInt32Array = PackedInt32Array()
	counts.resize(k)
	var sums: Array[Vector3] = []
	sums.resize(k)

	for _iter in range(5):
		_run_kmeans_iteration(specs, centroids, counts, sums, k)

	# 3. Ordenamos por cantidad descendente para que Plato 0..N-1 tomen los tonos más poblados
	return _remap_clusters_by_size(specs, centroids, counts, k)


## Inicialización farthest-first determinista (variante de k-means++ sin ruido aleatorio entre recargas):
## cada nuevo centroide es el color más lejano al conjunto ya elegido.
static func _pick_farthest_seeds(specs: Array[Dictionary], k: int) -> Array[Color]:
	var centroids: Array[Color] = []
	var first_col: Color = specs[0]["dominant_color"]
	centroids.append(first_col)
	while centroids.size() < k:
		var best_col: Color = first_col
		var best_min_d2: float = -1.0
		for spec in specs:
			var col: Color = spec["dominant_color"]
			var min_d2: float = INF
			for c in centroids:
				var d2: float = _color_dist_sq(col, c)
				if d2 < min_d2:
					min_d2 = d2
			if min_d2 > best_min_d2:
				best_min_d2 = min_d2
				best_col = col
		centroids.append(best_col)
	return centroids


static func _run_kmeans_iteration(
	specs: Array[Dictionary],
	centroids: Array[Color],
	counts: PackedInt32Array,
	sums: Array[Vector3],
	k: int
) -> void:
	for i in range(k):
		counts[i] = 0
		sums[i] = Vector3.ZERO
	for spec in specs:
		var col: Color = spec["dominant_color"]
		var best_idx: int = 0
		var best_d2: float = INF
		for i in range(k):
			var d2: float = _color_dist_sq(col, centroids[i])
			if d2 < best_d2:
				best_d2 = d2
				best_idx = i
		spec["hue_bucket"] = best_idx
		counts[best_idx] += 1
		sums[best_idx] += Vector3(col.r, col.g, col.b)
	for i in range(k):
		if counts[i] > 0:
			var inv: float = 1.0 / float(counts[i])
			centroids[i] = Color(sums[i].x * inv, sums[i].y * inv, sums[i].z * inv, 1.0)


static func _remap_clusters_by_size(
	specs: Array[Dictionary],
	centroids: Array[Color],
	counts: PackedInt32Array,
	k: int
) -> Array[Color]:
	var order: Array[int] = []
	for i in range(k):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return counts[a] > counts[b])

	var remap: PackedInt32Array = PackedInt32Array()
	remap.resize(k)
	var sorted_palette: Array[Color] = []
	for new_idx in range(k):
		var old_idx: int = order[new_idx]
		remap[old_idx] = new_idx
		sorted_palette.append(centroids[old_idx])

	for spec in specs:
		var old_b: int = clampi(int(spec["hue_bucket"]), 0, k - 1)
		spec["hue_bucket"] = remap[old_b]

	return sorted_palette


static func _color_dist_sq(a: Color, b: Color) -> float:
	# Distancia cuadrática RGB ponderada por luminancia perceptual (el ojo es mucho más sensible al verde)
	var dr: float = a.r - b.r
	var dg: float = a.g - b.g
	var db: float = a.b - b.b
	return dr * dr * 0.30 + dg * dg * 0.59 + db * db * 0.11


static func generate_specs(cols: int, rows: int, image: Image = null, rng: RandomNumberGenerator = null) -> Array[Dictionary]:
	var topo: Dictionary = generate_topology(cols, rows, image, rng)
	return topo["specs"]


## Codifica los 4 bordes (-1, 0, +1) en base 3 (0..80) para comparar siluetas en O(1) al buscar piezas parecidas.
static func compute_shape_code(e: Vector4) -> int:
	var t: int = int(round(e.x)) + 1
	var r: int = int(round(e.y)) + 1
	var b: int = int(round(e.z)) + 1
	var l: int = int(round(e.w)) + 1
	return t * 27 + r * 9 + b * 3 + l


## Mapea la celda (col, row) a su región de píxeles en la imagen y muestrea una subgrilla 3x3
## (con `clampi` para no salir de los bordes) para calcular su color promedio y varianza cromática.
static func _sample_cell_color_info(image: Image, col: int, row: int, cols: int, rows: int) -> Dictionary:
	if image == null or image.is_empty():
		return {"color": Color(0.5, 0.5, 0.5), "variance": 0.0}

	var w: int = image.get_width()
	var h: int = image.get_height()
	var x0: int = int(floor(float(col) / float(cols) * float(w)))
	var x1: int = int(floor(float(col + 1) / float(cols) * float(w)))
	var y0: int = int(floor(float(row) / float(rows) * float(h)))
	var y1: int = int(floor(float(row + 1) / float(rows) * float(h)))

	var r_sum: float = 0.0
	var g_sum: float = 0.0
	var b_sum: float = 0.0
	var samples: Array[Color] = []
	var samples_per_axis: int = 3

	for sy in range(samples_per_axis):
		var py: int = clampi(int(lerpf(float(y0), float(max(y1 - 1, y0)), (float(sy) + 0.5) / float(samples_per_axis))), 0, h - 1)
		for sx in range(samples_per_axis):
			var px: int = clampi(int(lerpf(float(x0), float(max(x1 - 1, x0)), (float(sx) + 0.5) / float(samples_per_axis))), 0, w - 1)
			var px_col: Color = image.get_pixel(px, py)
			r_sum += px_col.r
			g_sum += px_col.g
			b_sum += px_col.b
			samples.append(px_col)

	var count: float = float(max(samples.size(), 1))
	var avg := Color(r_sum / count, g_sum / count, b_sum / count, 1.0)
	var var_sum: float = 0.0
	for s in samples:
		var dr: float = s.r - avg.r
		var dg: float = s.g - avg.g
		var db: float = s.b - avg.b
		var_sum += dr * dr + dg * dg + db * db
	return {"color": avg, "variance": var_sum / count}


static func classify_hue_bucket(col: Color) -> int:
	var sat: float = col.s
	var val: float = col.v
	if sat < 0.18 or val < 0.14:
		return 5
	var h: float = col.h
	if h < 0.07 or h >= 0.90:
		return 0
	elif h < 0.21:
		return 1
	elif h < 0.46:
		return 2
	elif h < 0.71:
		return 3
	else:
		return 4
