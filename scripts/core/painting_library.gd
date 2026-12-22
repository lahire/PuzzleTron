class_name PaintingLibrary
extends Node

## Busco pinturas en dominio público

const CATALOG_RES_PATH: String = "res://assets/paintings/paintings_catalog.json"
const PAINTINGS_RES_DIR: String = "res://assets/paintings/"
const NO_REPEAT_WINDOW: int = 10 #se permite repetir imagen cada 10 puzzles

var _catalog: Array[Dictionary] = []
var _recent_ids: Array[String] = []
var _thumb_cache: Dictionary = {} # painting_id -> ImageTexture (el thumbnail)
var _fallback_counter: int = 0


func _ready() -> void:
	reload_catalog()


func reload_catalog() -> void:
	_catalog.clear()
	var abs_path: String = ProjectSettings.globalize_path(CATALOG_RES_PATH)
	if not FileAccess.file_exists(abs_path):
		return
	var f := FileAccess.open(abs_path, FileAccess.READ)
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()

	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Array):
		return

	var base_dir: String = ProjectSettings.globalize_path(PAINTINGS_RES_DIR)
	for entry in json.data:
		if entry is Dictionary and entry.has("filename"):
			var full_file: String = base_dir.path_join(str(entry["filename"]))
			if FileAccess.file_exists(full_file):
				_catalog.append(entry)


func get_catalog_count() -> int:
	return _catalog.size()


func get_catalog_entries() -> Array[Dictionary]:
	if _catalog.is_empty():
		reload_catalog()
	return _catalog


func get_thumbnail_for_id(painting_id: String) -> ImageTexture:
	if _thumb_cache.has(painting_id):
		return _thumb_cache[painting_id]
	var base_dir: String = ProjectSettings.globalize_path(PAINTINGS_RES_DIR)
	for entry in _catalog:
		var pid: String = str(entry.get("id", entry.get("filename", "")))
		if pid == painting_id:
			var img := Image.new()
			if img.load(base_dir.path_join(str(entry["filename"]))) == OK and not img.is_empty():
				img.convert(Image.FORMAT_RGBA8)
				var sc: float = 200.0 / float(maxi(img.get_width(), img.get_height()))
				img.resize(maxi(int(img.get_width() * sc), 16), maxi(int(img.get_height() * sc), 16), Image.INTERPOLATE_BILINEAR)
				var tex := ImageTexture.create_from_image(img)
				_thumb_cache[painting_id] = tex
				return tex
			break
	return null


func get_painting_by_id(painting_id: String) -> Dictionary:
	if _catalog.is_empty():
		reload_catalog()
	var base_dir: String = ProjectSettings.globalize_path(PAINTINGS_RES_DIR)
	for pick in _catalog:
		var pid: String = str(pick.get("id", pick.get("filename", "")))
		if pid == painting_id:
			var fname: String = str(pick["filename"])
			var img := Image.new()
			var err: Error = img.load(base_dir.path_join(fname))
			if err == OK and not img.is_empty():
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
			# Fallback if catalog size <= NO_REPEAT_WINDOW
			eligible = _catalog.duplicate()

		eligible.shuffle()
		var base_dir: String = ProjectSettings.globalize_path(PAINTINGS_RES_DIR)
		for pick in eligible:
			var fname: String = str(pick["filename"])
			var img := Image.new()
			var err: Error = img.load(base_dir.path_join(fname))
			if err == OK and not img.is_empty():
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

	# Si no hay internet para bajar las fotos, creo imágenes
	return _generate_procedural_fallback()


func _record_recent(pid: String) -> void:
	_recent_ids.erase(pid)
	_recent_ids.append(pid)
	var cap: int = mini(NO_REPEAT_WINDOW, maxi(_catalog.size() - 1, 1))
	while _recent_ids.size() > cap:
		_recent_ids.pop_front()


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
