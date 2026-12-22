class_name PaintingLibrary
extends Node

## Biblioteca de pinturas en dominio público (`res://assets/paintings/`).
## Carga el catálogo JSON, cachea miniaturas para la galería, evita repetir obras recientes y genera fallbacks procedurales offline.

const CATALOG_RES_PATH: String = "res://assets/paintings/paintings_catalog.json"
const PAINTINGS_RES_DIR: String = "res://assets/paintings/"
const NO_REPEAT_WINDOW: int = 10 # Ventana mínima de puzzles antes de poder repetir la misma obra.

var _catalog: Array[Dictionary] = []
var _recent_ids: Array[String] = []
var _thumb_cache: Dictionary = {} # Caché en memoria: painting_id -> ImageTexture (miniatura).
var _fallback_counter: int = 0


func _ready() -> void:
	reload_catalog()


## Lee `paintings_catalog.json` y conserva solo las entradas cuyo archivo existe en disco o dentro del `.pck` exportado.
func reload_catalog() -> void:
	_catalog.clear()
	if not FileAccess.file_exists(CATALOG_RES_PATH):
		return
	var f := FileAccess.open(CATALOG_RES_PATH, FileAccess.READ)
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()

	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Array):
		return

	for entry in json.data:
		if entry is Dictionary and entry.has("filename"):
			var res_file: String = PAINTINGS_RES_DIR.path_join(str(entry["filename"]))
			if FileAccess.file_exists(res_file) or ResourceLoader.exists(res_file):
				_catalog.append(entry)


## Carga una imagen desde `res://` probando primero bytes crudos (editor, headless, `.pck` con `include_filter`) y luego `ResourceLoader`.
func _load_image_from_res(res_path: String) -> Image:
	# 1. Funciona en editor, headless y .pck exportado si los archivos crudos van en include_filter.
	if FileAccess.file_exists(res_path):
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(res_path)
		if not bytes.is_empty():
			var img := Image.new()
			var lower: String = res_path.to_lower()
			var err: Error = OK
			if lower.ends_with(".png"):
				err = img.load_png_from_buffer(bytes)
			elif lower.ends_with(".webp"):
				err = img.load_webp_from_buffer(bytes)
			else:
				err = img.load_jpg_from_buffer(bytes)
			if err == OK and not img.is_empty():
				return img

	# 2. Respaldo para Texture2D importados dentro de builds Web/Desktop exportados (OJO: sin esto, FileAccess falla en .pck sin archivos crudos).
	if ResourceLoader.exists(res_path):
		var res := ResourceLoader.load(res_path)
		if res is Texture2D:
			var tex_img: Image = (res as Texture2D).get_image()
			if tex_img != null and not tex_img.is_empty():
				return tex_img.duplicate() as Image
	return null


func get_catalog_count() -> int:
	return _catalog.size()


func get_catalog_entries() -> Array[Dictionary]:
	if _catalog.is_empty():
		reload_catalog()
	return _catalog


## Devuelve la miniatura (`ImageTexture`) de una obra escalada a máximo 200 px de lado mayor y la guarda en `_thumb_cache`.
func get_thumbnail_for_id(painting_id: String) -> ImageTexture:
	if _thumb_cache.has(painting_id):
		return _thumb_cache[painting_id]
	for entry in _catalog:
		var pid: String = str(entry.get("id", entry.get("filename", "")))
		if pid == painting_id:
			var img: Image = _load_image_from_res(PAINTINGS_RES_DIR.path_join(str(entry["filename"])))
			if img != null and not img.is_empty():
				img.convert(Image.FORMAT_RGBA8)
				var sc: float = 200.0 / float(maxi(img.get_width(), img.get_height()))
				img.resize(maxi(int(img.get_width() * sc), 16), maxi(int(img.get_height() * sc), 16), Image.INTERPOLATE_BILINEAR)
				var tex := ImageTexture.create_from_image(img)
				_thumb_cache[painting_id] = tex
				return tex
			break
	return null


## Busca una obra específica por `painting_id` (ej. al rejugar desde la galería), la escala a máx. 1024 px con Lanczos y si falta cae a `get_next_painting()`.
func get_painting_by_id(painting_id: String) -> Dictionary:
	if _catalog.is_empty():
		reload_catalog()
	for pick in _catalog:
		var pid: String = str(pick.get("id", pick.get("filename", "")))
		if pid == painting_id:
			var fname: String = str(pick["filename"])
			var img: Image = _load_image_from_res(PAINTINGS_RES_DIR.path_join(fname))
			if img != null and not img.is_empty():
				img.convert(Image.FORMAT_RGBA8)
				if img.get_width() > 1024 or img.get_height() > 1024:
					var sc: float = 1024.0 / float(maxi(img.get_width(), img.get_height()))
					img.resize(int(img.get_width() * sc), int(img.get_height() * sc), Image.INTERPOLATE_LANCZOS)
				var artist_str: String = str(pick.get("artist", "Unknown Artist"))
				var date_str: String = str(pick.get("date", ""))
				if not date_str.is_empty() and not artist_str.contains(date_str):
					artist_str = "%s (%s)" % [artist_str, date_str]
				return {
					"id": pid,
					"image": img,
					"title": str(pick.get("title", "Untitled Painting")),
					"artist": artist_str,
					"source": "%s • %s" % [str(pick.get("source", "Wikimedia Commons")), str(pick.get("license", "Public Domain"))],
					"commons_url": str(pick.get("commons_url", "")),
				}
			break
	return get_next_painting()


## Sortea la próxima pintura fuera de `_recent_ids`, la normaliza a `RGBA8` (máx. 1024 px) o genera un fallback procedural si no hay catálogo.
func get_next_painting() -> Dictionary:
	if _catalog.is_empty():
		reload_catalog()

	if not _catalog.is_empty():
		var eligible: Array[Dictionary] = []
		for item in _catalog:
			var pid: String = str(item.get("id", item.get("filename", "")))
			if not (pid in _recent_ids):
				eligible.append(item)

		if eligible.is_empty():
			# Respaldo si el catálogo tiene menos o igual obras que NO_REPEAT_WINDOW; si no, eligible quedaría vacío.
			eligible = _catalog.duplicate()

		eligible.shuffle()
		for pick in eligible:
			var fname: String = str(pick["filename"])
			var img: Image = _load_image_from_res(PAINTINGS_RES_DIR.path_join(fname))
			if img != null and not img.is_empty():
				img.convert(Image.FORMAT_RGBA8)
				if img.get_width() > 1024 or img.get_height() > 1024:
					var sc: float = 1024.0 / float(maxi(img.get_width(), img.get_height()))
					img.resize(int(img.get_width() * sc), int(img.get_height() * sc), Image.INTERPOLATE_LANCZOS)

				var pid: String = str(pick.get("id", fname))
				_record_recent(pid)
				var artist_str: String = str(pick.get("artist", "Unknown Artist"))
				var date_str: String = str(pick.get("date", ""))
				if not date_str.is_empty() and not artist_str.contains(date_str):
					artist_str = "%s (%s)" % [artist_str, date_str]
				return {
					"id": pid,
					"image": img,
					"title": str(pick.get("title", "Untitled Painting")),
					"artist": artist_str,
					"source": "%s • %s" % [str(pick.get("source", "Wikimedia Commons")), str(pick.get("license", "Public Domain"))],
					"commons_url": str(pick.get("commons_url", "")),
				}

	# Si falta el catálogo o no se pudo cargar ninguna imagen, generamos un cuadro procedural para no frenar la partida.
	return _generate_procedural_fallback()


## Agrega `pid` al final del historial reciente manteniendo un tope menor al tamaño del catálogo para dejar siempre al menos una obra libre.
func _record_recent(pid: String) -> void:
	_recent_ids.erase(pid)
	_recent_ids.append(pid)
	var cap: int = mini(NO_REPEAT_WINDOW, maxi(_catalog.size() - 1, 1))
	while _recent_ids.size() > cap:
		_recent_ids.pop_front()


## Genera uno de 3 lienzos procedurales (768x576) píxel a píxel como respaldo cuando no hay imágenes del catálogo.
func _generate_procedural_fallback() -> Dictionary:
	var idx: int = _fallback_counter
	_fallback_counter += 1
	var img := Image.create(768, 576, false, Image.FORMAT_RGBA8)
	var style: int = idx % 3
	var title: String
	match style:
		0:
			title = "Una noche en lo de Jota"
			for y in range(576):
				var v: float = float(y) / 576.0
				for x in range(768):
					var u: float = float(x) / 768.0
					var col: Color = Color(0.08, 0.16, 0.36).lerp(Color(0.94, 0.56, 0.22), smoothstep(0.0, 0.6, v))
					if v > 0.56:
						col = Color(0.06, 0.28, 0.34).lerp(Color(0.08, 0.12, 0.24), (v - 0.56) / 0.44)
					if Vector2(u, v).distance_to(Vector2(0.68, 0.34)) < 0.12:
						col = Color(0.99, 0.90, 0.52)
					if u < 0.28 and v > 0.48 and v < 0.72:
						col = Color(0.16, 0.42, 0.22)
					if absf(u - 0.32) < 0.07 and v > 0.38 and v < 0.60:
						col = Color(0.84, 0.20, 0.24)
					img.set_pixel(x, y, col)
		1:
			title = "Mesa faso Meta vino el que no banca a la acadé para que carajo vino"
			var pal: Array[Color] = [Color(0.84, 0.2, 0.24), Color(0.95, 0.72, 0.18), Color(0.16, 0.62, 0.44), Color(0.16, 0.44, 0.82), Color(0.58, 0.24, 0.68)]
			for y in range(576):
				var v: float = float(y) / 576.0
				for x in range(768):
					var u: float = float(x) / 768.0
					var p := Vector2(u - 0.5, (v - 0.5) * 0.75)
					var sector: int = int(floor((atan2(p.y, p.x) + PI) / (TAU / 10.0)))
					var ring: int = int(floor(p.length() * 6.0))
					img.set_pixel(x, y, pal[(sector + ring) % pal.size()])
		_:
			title = "Para Juana"
			for y in range(576):
				var v: float = float(y) / 576.0
				for x in range(768):
					var u: float = float(x) / 768.0
					var col: Color = Color(0.92, 0.88, 0.78)
					if Vector2(u, v).distance_to(Vector2(0.28, 0.35)) < 0.20:
						col = Color(0.85, 0.22, 0.22)
					elif Vector2(u, v).distance_to(Vector2(0.72, 0.35)) < 0.18:
						col = Color(0.18, 0.42, 0.78)
					elif Vector2(u, v).distance_to(Vector2(0.50, 0.66)) < 0.22:
						col = Color(0.94, 0.74, 0.20)
					img.set_pixel(x, y, col)
	return {
		"id": "procedural_%d" % style,
		"image": img,
		"title": title,
		"artist": "Tu Vieja",
		"source": "Tu Casa",
		"commons_url": "",
	}
