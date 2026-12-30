class_name PaintingLibrary
extends Node

## Biblioteca de pinturas en dominio público (`res://assets/paintings/` + manifiesto remoto Wikimedia Commons).
## Carga el catálogo local y remoto, prioriza obras sin resolver (evitando el cuello de botella 152/153),
## cachea miniaturas e imágenes remotas con tope LRU acotado y ofrece respaldo procedural offline.

signal remote_painting_cached(painting_id: String)
signal remote_thumbnail_cached(painting_id: String)

const CATALOG_RES_PATH: String = "res://assets/paintings/paintings_catalog.json"
const REMOTE_MANIFEST_PATH: String = "res://assets/paintings/remote_manifest.json"
const PAINTINGS_RES_DIR: String = "res://assets/paintings/"
const REMOTE_CACHE_DIR: String = "user://remote_paintings_cache/"
const NO_REPEAT_WINDOW: int = 10 # Ventana mínima de puzzles antes de poder repetir la misma obra.

const MAX_WEB_RAM_CACHE: int = 24 # Tope LRU de imágenes remotas completas en RAM (Web y Desktop).
const MAX_DESKTOP_DISK_CACHE: int = 100 # Tope duro LRU de archivos JPEG en `user://remote_paintings_cache/` (solo Desktop).
const MAX_REMOTE_THUMB_CACHE: int = 96 # Tope LRU de miniaturas remotas en RAM para no inflar memoria en Web.
const REMOTE_FETCH_COOLDOWN_SEC: float = 10.0 # Enfriamiento mínimo estricto entre descargas remotas para no saturar Wikimedia.
const REMOTE_USER_AGENT: String = "PuzzleTron/1.0 (https://github.com/lahire/PuzzleTron)"
const REMOTE_MAX_SIDE_PX: int = 1024
const REMOTE_THUMB_MAX_PX: int = 200
const REMOTE_TIMEOUT_SEC: float = 15.0

const FORBIDDEN_LICENSE_TERMS: Array[String] = [
	"cc-by",
	"creative commons attribution",
	"non-commercial",
	"copyright",
	"fair use",
	"trademark",
	"all rights reserved",
]

var _catalog: Array[Dictionary] = []
var _catalog_by_id: Dictionary = {} # painting_id -> Dictionary de catálogo.
var _local_count: int = 0
var _remote_count: int = 0
var _recent_ids: Array[String] = []
var _thumb_cache: Dictionary = {} # Caché en memoria: painting_id -> ImageTexture (miniatura).
var _remote_thumb_order: Array[String] = [] # Orden LRU para miniaturas remotas en `_thumb_cache`.
var _remote_img_cache: Dictionary = {} # Caché LRU en RAM: painting_id -> Image completa normalizada.
var _remote_img_order: Array[String] = [] # Orden LRU de `_remote_img_cache` (índice 0 = más antiguo).
var _disk_cache_lru: Array[String] = [] # Nombres de archivo en `REMOTE_CACHE_DIR` ordenados de antiguo a reciente.
var _disk_cache_indexed: bool = false

var _http_request: HTTPRequest = null
var _active_fetch_pid: String = ""
var _active_fetch_url: String = ""
var _active_fetch_is_thumb: bool = false
var _last_remote_fetch_msec: int = -1
var _fallback_counter: int = 0

static var _re_qs_leak: RegEx = null
static var _re_multi_ws: RegEx = null


## Limpia fugas de QuickStatements de Wikimedia (`date QS:...`, `title QS:...`, `label QS:...`, `wga QS:...`, `institution QS:...`),
## normaliza espacios duros (`\u00A0`) y colapsa duplicados de plantillas `{{Unknown}}` (`Unknown authorUnknown author` -> `Unknown author`).
static func clean_wikimedia_metadata(raw_text: String) -> String:
	if raw_text.is_empty():
		return ""
	if _re_qs_leak == null:
		_re_qs_leak = RegEx.new()
		_re_qs_leak.compile("(?i)\\s*(?:date|title|label|institution|wga|creator|artist|author|credit)\\s*QS:.*$")
	if _re_multi_ws == null:
		_re_multi_ws = RegEx.new()
		_re_multi_ws.compile("\\s+")

	var cleaned: String = raw_text.replace("\u00A0", " ")
	cleaned = _re_qs_leak.sub(cleaned, "", true)
	cleaned = _re_multi_ws.sub(cleaned, " ", true).strip_edges()

	# Colapsa textos exactamente duplicados por plantillas {{Unknown}} de Wikimedia Commons.
	if cleaned.length() >= 8 and cleaned.length() % 2 == 0:
		var half_len: int = cleaned.length() / 2
		var first_half: String = cleaned.substr(0, half_len)
		if first_half == cleaned.substr(half_len) and (first_half.contains(" ") or first_half.to_lower().begins_with("unknown")):
			cleaned = first_half.strip_edges()

	return cleaned


func _ready() -> void:
	reload_catalog()


## Lee `paintings_catalog.json` (local) y `remote_manifest.json` (remoto PD/CC0 si existe),
## unificando ambos catálogos con bandera explícita `is_remote` y acceso indexado por ID.
func reload_catalog() -> void:
	_catalog.clear()
	_catalog_by_id.clear()
	_local_count = 0
	_remote_count = 0

	_load_local_catalog()
	_load_remote_manifest()


func _load_local_catalog() -> void:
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

	for raw_entry in json.data:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry.duplicate(true)
		if not entry.has("filename"):
			continue
		var res_file: String = PAINTINGS_RES_DIR.path_join(str(entry["filename"]))
		if not (FileAccess.file_exists(res_file) or ResourceLoader.exists(res_file)):
			continue
		var pid: String = str(entry.get("id", entry.get("filename", ""))).strip_edges()
		if pid.is_empty() or _catalog_by_id.has(pid):
			continue
		entry["id"] = pid
		entry["is_remote"] = false
		entry["title"] = clean_wikimedia_metadata(str(entry.get("title", "")))
		entry["artist"] = clean_wikimedia_metadata(str(entry.get("artist", "")))
		entry["date"] = clean_wikimedia_metadata(str(entry.get("date", "")))
		if entry.has("credit"):
			entry["credit"] = clean_wikimedia_metadata(str(entry.get("credit", "")))
		entry["source"] = str(entry.get("source", "Wikimedia Commons"))
		entry["license"] = str(entry.get("license", "Public Domain"))
		entry["commons_url"] = str(entry.get("commons_url", ""))
		entry["collection"] = str(entry.get("collection", "Local Archive"))
		_catalog.append(entry)
		_catalog_by_id[pid] = entry
		_local_count += 1


func _load_remote_manifest() -> void:
	if not FileAccess.file_exists(REMOTE_MANIFEST_PATH):
		return
	var f := FileAccess.open(REMOTE_MANIFEST_PATH, FileAccess.READ)
	if f == null:
		return
	var text: String = f.get_as_text()
	f.close()

	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Array):
		return

	for raw_entry in json.data:
		if not (raw_entry is Dictionary):
			continue
		var entry: Dictionary = raw_entry.duplicate(true)
		entry["title"] = clean_wikimedia_metadata(str(entry.get("title", "")))
		entry["artist"] = clean_wikimedia_metadata(str(entry.get("artist", "")))
		entry["date"] = clean_wikimedia_metadata(str(entry.get("date", "")))
		if entry.has("credit"):
			entry["credit"] = clean_wikimedia_metadata(str(entry.get("credit", "")))
		if not _is_valid_remote_entry(entry):
			continue
		var pid: String = str(entry["id"]).strip_edges()
		if _catalog_by_id.has(pid):
			continue
		entry["id"] = pid
		entry["is_remote"] = true
		entry["source"] = str(entry.get("source", "Wikimedia Commons"))
		entry["collection"] = str(entry.get("collection", "Wikimedia Commons"))
		if str(entry.get("thumb_url", "")).strip_edges().is_empty():
			entry["thumb_url"] = str(entry["image_url"])
		_catalog.append(entry)
		_catalog_by_id[pid] = entry
		_remote_count += 1


## Valida campos obligatorios y licencia estricta de Dominio Público / CC0 para entradas remotas.
func _is_valid_remote_entry(entry: Dictionary) -> bool:
	var pid: String = str(entry.get("id", "")).strip_edges()
	var title: String = str(entry.get("title", "")).strip_edges()
	var artist: String = str(entry.get("artist", "")).strip_edges()
	var image_url: String = str(entry.get("image_url", "")).strip_edges()
	var commons_url: String = str(entry.get("commons_url", "")).strip_edges()
	var license_str: String = str(entry.get("license", "")).strip_edges()

	if pid.is_empty() or title.is_empty() or artist.is_empty():
		return false
	if not image_url.begins_with("https://") or not commons_url.begins_with("https://"):
		return false
	return _is_strict_public_domain(license_str)


func _is_strict_public_domain(license_str: String) -> bool:
	var lic_norm: String = license_str.strip_edges().to_lower()
	if lic_norm.is_empty():
		return false
	for forbidden in FORBIDDEN_LICENSE_TERMS:
		if lic_norm.contains(forbidden):
			return false
	return (
		lic_norm == "public domain"
		or lic_norm == "cc0"
		or lic_norm.begins_with("pd-")
		or lic_norm.begins_with("cc0")
	)


## Carga una imagen desde `res://` probando primero bytes crudos (editor, headless, `.pck` con `include_filter`) y luego `ResourceLoader`.
func _load_image_from_res(res_path: String) -> Image:
	# 1. Funciona en editor, headless y .pck exportado si los archivos crudos van en include_filter.
	if FileAccess.file_exists(res_path):
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(res_path)
		if not bytes.is_empty():
			var img := _decode_image_from_bytes(bytes, res_path)
			if img != null and not img.is_empty():
				return img

	# 2. Respaldo para Texture2D importados dentro de builds Web/Desktop exportados (OJO: sin esto, FileAccess falla en .pck sin archivos crudos).
	if ResourceLoader.exists(res_path):
		var res := ResourceLoader.load(res_path)
		if res is Texture2D:
			var tex_img: Image = (res as Texture2D).get_image()
			if tex_img != null and not tex_img.is_empty():
				return tex_img.duplicate() as Image
	return null


func _decode_image_from_bytes(bytes: PackedByteArray, hint_path: String = "") -> Image:
	if bytes.is_empty():
		return null
	var img := Image.new()
	var err: Error = ERR_FILE_UNRECOGNIZED
	# Detectamos por cabecera mágica primero para no depender de la extensión de URLs remotas.
	if bytes.size() >= 8 and bytes[0] == 0x89 and bytes[1] == 0x50 and bytes[2] == 0x4E and bytes[3] == 0x47:
		err = img.load_png_from_buffer(bytes)
	elif bytes.size() >= 3 and bytes[0] == 0xFF and bytes[1] == 0xD8 and bytes[2] == 0xFF:
		err = img.load_jpg_from_buffer(bytes)
	elif bytes.size() >= 12 and bytes[0] == 0x52 and bytes[1] == 0x49 and bytes[2] == 0x46 and bytes[3] == 0x46:
		err = img.load_webp_from_buffer(bytes)
	else:
		var lower: String = hint_path.to_lower()
		if lower.ends_with(".png"):
			err = img.load_png_from_buffer(bytes)
		elif lower.ends_with(".webp"):
			err = img.load_webp_from_buffer(bytes)
		else:
			err = img.load_jpg_from_buffer(bytes)
	if err == OK and not img.is_empty():
		return img
	return null


func get_catalog_count() -> int:
	return _catalog.size()


func get_local_catalog_count() -> int:
	return _local_count


func get_remote_catalog_count() -> int:
	return _remote_count


func get_catalog_entries() -> Array[Dictionary]:
	if _catalog.is_empty():
		reload_catalog()
	return _catalog


## Devuelve la miniatura (`ImageTexture`) de una obra escalada a máximo 200 px de lado mayor y la guarda en `_thumb_cache`.
## Para obras remotas ya cacheadas en RAM o disco construye la miniatura sin red; si falta, devuelve `null` hasta que se descargue.
func get_thumbnail_for_id(painting_id: String) -> ImageTexture:
	if _thumb_cache.has(painting_id):
		if _catalog_by_id.has(painting_id) and bool(_catalog_by_id[painting_id].get("is_remote", false)):
			_touch_remote_thumb_lru(painting_id)
		return _thumb_cache[painting_id]

	var entry: Dictionary = _catalog_by_id.get(painting_id, {})
	if entry.is_empty():
		return null

	if not bool(entry.get("is_remote", false)):
		var img: Image = _load_image_from_res(PAINTINGS_RES_DIR.path_join(str(entry["filename"])))
		if img != null and not img.is_empty():
			var tex := _make_thumbnail_texture(img)
			_thumb_cache[painting_id] = tex
			return tex
		return null

	# Obra remota: intentamos primero derivar miniatura desde RAM o disco sin tocar la red.
	var cached_img: Image = _remote_img_cache.get(painting_id, null)
	if cached_img == null and not _is_web_platform():
		cached_img = _load_from_disk_cache(painting_id)
	if cached_img != null and not cached_img.is_empty():
		var tex := _make_thumbnail_texture(cached_img.duplicate() as Image)
		_put_remote_thumb_cache(painting_id, tex)
		return tex
	return null


## Solicita en segundo plano la miniatura de una obra remota desbloqueada si no está en caché y el cooldown lo permite.
func request_thumbnail_for_id(painting_id: String) -> void:
	if _thumb_cache.has(painting_id):
		return
	var entry: Dictionary = _catalog_by_id.get(painting_id, {})
	if entry.is_empty() or not bool(entry.get("is_remote", false)):
		return
	if get_thumbnail_for_id(painting_id) != null:
		remote_thumbnail_cached.emit(painting_id)
		return
	var thumb_url: String = str(entry.get("thumb_url", entry.get("image_url", ""))).strip_edges()
	if not thumb_url.begins_with("https://"):
		return
	_start_http_fetch(painting_id, thumb_url, true)


## Busca una obra específica por `painting_id` (locales y remotas cacheadas), la normaliza a máx. 1024 px con Lanczos
## y, si la obra remota aún no está cacheada, dispara un prefetch asíncrono y cae de forma segura a `get_next_painting()`.
func get_painting_by_id(painting_id: String) -> Dictionary:
	if _catalog.is_empty():
		reload_catalog()
	var pick: Dictionary = _catalog_by_id.get(painting_id, {})
	if not pick.is_empty():
		var is_remote: bool = bool(pick.get("is_remote", false))
		var img: Image = null
		if is_remote:
			img = _get_cached_remote_image(painting_id)
			if img == null:
				_prefetch_specific_remote(pick)
		else:
			img = _load_image_from_res(PAINTINGS_RES_DIR.path_join(str(pick["filename"])))
		if img != null and not img.is_empty():
			var normalized := _normalize_puzzle_image(img)
			return _build_painting_result(pick, normalized)
	return get_next_painting()


## Sortea la próxima pintura fuera de `_recent_ids` priorizando SIEMPRE obras sin resolver (`not is_painting_solved`),
## resolviendo de inmediato desde caché/local y pre-cargando en segundo plano 1 obra remota cuando el enfriamiento lo permite.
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

		var unsolved_cached_remote: Array[Dictionary] = []
		var unsolved_local: Array[Dictionary] = []
		var unsolved_uncached_remote: Array[Dictionary] = []
		var solved_cached_remote: Array[Dictionary] = []
		var solved_local: Array[Dictionary] = []
		var solved_uncached_remote: Array[Dictionary] = []

		for item in eligible:
			var pid: String = str(item.get("id", item.get("filename", "")))
			var is_solved: bool = GameState.is_painting_solved(pid)
			var is_remote: bool = bool(item.get("is_remote", false))
			if not is_solved:
				if is_remote:
					if _has_cached_remote_image(pid):
						unsolved_cached_remote.append(item)
					else:
						unsolved_uncached_remote.append(item)
				else:
					unsolved_local.append(item)
			else:
				if is_remote:
					if _has_cached_remote_image(pid):
						solved_cached_remote.append(item)
					else:
						solved_uncached_remote.append(item)
				else:
					solved_local.append(item)

		# 1. Obra remota sin resolver ya lista en caché RAM/disco -> entrega inmediata + prefetch de la siguiente remota.
		unsolved_cached_remote.shuffle()
		for pick in unsolved_cached_remote:
			var pid: String = str(pick["id"])
			var img: Image = _get_cached_remote_image(pid)
			if img != null and not img.is_empty():
				_record_recent(pid)
				_prefetch_remote_candidate(unsolved_uncached_remote, pid)
				return _build_painting_result(pick, _normalize_puzzle_image(img))

		# 2. Obra local sin resolver -> 100% instantánea offline + prefetch asíncrono de 1 obra remota sin resolver.
		unsolved_local.shuffle()
		for pick in unsolved_local:
			var fname: String = str(pick["filename"])
			var img: Image = _load_image_from_res(PAINTINGS_RES_DIR.path_join(fname))
			if img != null and not img.is_empty():
				var pid: String = str(pick.get("id", fname))
				_record_recent(pid)
				_prefetch_remote_candidate(unsolved_uncached_remote, pid)
				return _build_painting_result(pick, _normalize_puzzle_image(img))

		# 3. Si solo quedan obras remotas sin cachear (p. ej. todas las locales ya resueltas), disparamos prefetch
		#    y caemos sin bloquear a una obra ya resuelta disponible en caché/local.
		if not unsolved_uncached_remote.is_empty():
			_prefetch_remote_candidate(unsolved_uncached_remote)

		var solved_ready: Array[Dictionary] = []
		solved_ready.append_array(solved_cached_remote)
		solved_ready.append_array(solved_local)
		solved_ready.shuffle()
		for pick in solved_ready:
			var pid: String = str(pick["id"])
			var is_remote: bool = bool(pick.get("is_remote", false))
			var img: Image = _get_cached_remote_image(pid) if is_remote else _load_image_from_res(PAINTINGS_RES_DIR.path_join(str(pick["filename"])))
			if img != null and not img.is_empty():
				_record_recent(pid)
				if unsolved_uncached_remote.is_empty() and not solved_uncached_remote.is_empty():
					_prefetch_remote_candidate(solved_uncached_remote, pid)
				return _build_painting_result(pick, _normalize_puzzle_image(img))

	# Si falta el catálogo o no se pudo cargar ninguna imagen, generamos un cuadro procedural para no frenar la partida.
	return _generate_procedural_fallback()


func _normalize_puzzle_image(src: Image) -> Image:
	var img: Image = src.duplicate() as Image
	img.convert(Image.FORMAT_RGBA8)
	if img.get_width() > REMOTE_MAX_SIDE_PX or img.get_height() > REMOTE_MAX_SIDE_PX:
		var sc: float = float(REMOTE_MAX_SIDE_PX) / float(maxi(img.get_width(), img.get_height()))
		img.resize(maxi(int(img.get_width() * sc), 16), maxi(int(img.get_height() * sc), 16), Image.INTERPOLATE_LANCZOS)
	return img


func _make_thumbnail_texture(src: Image) -> ImageTexture:
	var img: Image = src.duplicate() as Image
	img.convert(Image.FORMAT_RGBA8)
	var sc: float = float(REMOTE_THUMB_MAX_PX) / float(maxi(img.get_width(), img.get_height()))
	img.resize(maxi(int(img.get_width() * sc), 16), maxi(int(img.get_height() * sc), 16), Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


func _build_painting_result(pick: Dictionary, img: Image) -> Dictionary:
	var pid: String = str(pick.get("id", pick.get("filename", "")))
	var artist_str: String = str(pick.get("artist", "Unknown Artist"))
	var date_str: String = str(pick.get("date", ""))
	if not date_str.is_empty() and not artist_str.contains(date_str):
		artist_str = "%s (%s)" % [artist_str, date_str]
	return {
		"id": pid,
		"image": img,
		"title": str(pick.get("title", "Untitled Painting")),
		"artist": artist_str,
		"date": date_str,
		"source": str(pick.get("source", "Wikimedia Commons")),
		"license": str(pick.get("license", "Public Domain")),
		"commons_url": str(pick.get("commons_url", "")),
		"collection": str(pick.get("collection", "Archive")),
		"is_remote": bool(pick.get("is_remote", false)),
	}


# --- Caché LRU en RAM y Disco (Desktop) ---

func _is_web_platform() -> bool:
	return OS.has_feature("web")


func _has_cached_remote_image(pid: String) -> bool:
	if _remote_img_cache.has(pid):
		return true
	if not _is_web_platform():
		return FileAccess.file_exists(_get_disk_cache_path(pid))
	return false


func _get_cached_remote_image(pid: String) -> Image:
	if _remote_img_cache.has(pid):
		_touch_remote_ram_lru(pid)
		return _remote_img_cache[pid]
	if not _is_web_platform():
		var disk_img: Image = _load_from_disk_cache(pid)
		if disk_img != null and not disk_img.is_empty():
			_put_remote_ram_cache(pid, disk_img)
			return disk_img
	return null


func _touch_remote_ram_lru(pid: String) -> void:
	_remote_img_order.erase(pid)
	_remote_img_order.append(pid)


func _put_remote_ram_cache(pid: String, img: Image) -> void:
	_remote_img_cache[pid] = img
	_touch_remote_ram_lru(pid)
	while _remote_img_order.size() > MAX_WEB_RAM_CACHE:
		var oldest: String = _remote_img_order.pop_front()
		_remote_img_cache.erase(oldest)


func _touch_remote_thumb_lru(pid: String) -> void:
	_remote_thumb_order.erase(pid)
	_remote_thumb_order.append(pid)


func _put_remote_thumb_cache(pid: String, tex: ImageTexture) -> void:
	_thumb_cache[pid] = tex
	_touch_remote_thumb_lru(pid)
	while _remote_thumb_order.size() > MAX_REMOTE_THUMB_CACHE:
		var oldest: String = _remote_thumb_order.pop_front()
		_thumb_cache.erase(oldest)


func _sanitize_cache_id(pid: String) -> String:
	var out := ""
	for i in range(pid.length()):
		var c: int = pid.unicode_at(i)
		var is_alpha: bool = (c >= 65 and c <= 90) or (c >= 97 and c <= 122)
		var is_digit: bool = (c >= 48 and c <= 57)
		if is_alpha or is_digit or c == 95 or c == 45:
			out += char(c)
		else:
			out += "_"
	if out.is_empty():
		out = "remote_%d" % pid.hash()
	return out


func _get_disk_cache_filename(pid: String) -> String:
	return _sanitize_cache_id(pid) + ".jpg"


func _get_disk_cache_path(pid: String) -> String:
	return REMOTE_CACHE_DIR.path_join(_get_disk_cache_filename(pid))


func _ensure_disk_cache_indexed() -> void:
	if _disk_cache_indexed or _is_web_platform():
		return
	_disk_cache_indexed = true
	_disk_cache_lru.clear()
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(REMOTE_CACHE_DIR)):
		return
	var dir := DirAccess.open(REMOTE_CACHE_DIR)
	if dir == null:
		return
	var items: Array[Dictionary] = []
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.to_lower().ends_with(".jpg"):
			var mtime: int = FileAccess.get_modified_time(REMOTE_CACHE_DIR.path_join(fname))
			items.append({"name": fname, "mtime": mtime})
		fname = dir.get_next()
	dir.list_dir_end()

	items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["mtime"]) < int(b["mtime"])
	)
	for it in items:
		_disk_cache_lru.append(str(it["name"]))
	_evict_disk_cache_if_needed()


func _load_from_disk_cache(pid: String) -> Image:
	if _is_web_platform():
		return null
	var path: String = _get_disk_cache_path(pid)
	if not FileAccess.file_exists(path):
		return null
	_ensure_disk_cache_indexed()
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
	var img: Image = _decode_image_from_bytes(bytes, path)
	var fname: String = _get_disk_cache_filename(pid)
	if img == null or img.is_empty():
		# Si quedó un archivo corrupto en disco, lo purgamos para no bloquear futuros reintentos.
		var dir := DirAccess.open(REMOTE_CACHE_DIR)
		if dir != null:
			dir.remove(fname)
		_disk_cache_lru.erase(fname)
		return null
	_disk_cache_lru.erase(fname)
	_disk_cache_lru.append(fname)
	return img


func _save_to_disk_cache(pid: String, img: Image) -> void:
	if _is_web_platform() or img == null or img.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(REMOTE_CACHE_DIR))
	_ensure_disk_cache_indexed()
	var save_img: Image = img.duplicate() as Image
	save_img.convert(Image.FORMAT_RGB8)
	var path: String = _get_disk_cache_path(pid)
	if save_img.save_jpg(path, 0.90) != OK:
		return
	var fname: String = _get_disk_cache_filename(pid)
	_disk_cache_lru.erase(fname)
	_disk_cache_lru.append(fname)
	_evict_disk_cache_if_needed()


func _evict_disk_cache_if_needed() -> void:
	if _is_web_platform():
		return
	if _disk_cache_lru.size() <= MAX_DESKTOP_DISK_CACHE:
		return
	var dir := DirAccess.open(REMOTE_CACHE_DIR)
	while _disk_cache_lru.size() > MAX_DESKTOP_DISK_CACHE:
		var oldest: String = _disk_cache_lru.pop_front()
		if dir != null:
			dir.remove(oldest)


# --- Descarga asíncrona en segundo plano con enfriamiento estricto ---

func _is_remote_fetch_on_cooldown() -> bool:
	if _last_remote_fetch_msec < 0:
		return false
	var elapsed_sec: float = float(Time.get_ticks_msec() - _last_remote_fetch_msec) / 1000.0
	return elapsed_sec < REMOTE_FETCH_COOLDOWN_SEC


func _can_start_remote_fetch() -> bool:
	if OS.has_feature("headless") or DisplayServer.get_name() == "headless":
		return false
	if not is_inside_tree():
		return false
	if not _active_fetch_pid.is_empty():
		return false
	if _is_remote_fetch_on_cooldown():
		return false
	return true


func _prefetch_remote_candidate(candidates: Array[Dictionary], exclude_pid: String = "") -> void:
	if candidates.is_empty() or not _can_start_remote_fetch():
		return
	var pool: Array[Dictionary] = candidates.duplicate()
	pool.shuffle()
	for cand in pool:
		var pid: String = str(cand.get("id", ""))
		if pid.is_empty() or pid == exclude_pid or _has_cached_remote_image(pid):
			continue
		var url: String = str(cand.get("image_url", "")).strip_edges()
		if url.begins_with("https://"):
			_start_http_fetch(pid, url, false)
			return


func _prefetch_specific_remote(entry: Dictionary) -> void:
	if entry.is_empty() or not _can_start_remote_fetch():
		return
	var pid: String = str(entry.get("id", ""))
	var url: String = str(entry.get("image_url", "")).strip_edges()
	if not pid.is_empty() and url.begins_with("https://") and not _has_cached_remote_image(pid):
		_start_http_fetch(pid, url, false)


func _ensure_http_request() -> HTTPRequest:
	if _http_request != null and is_instance_valid(_http_request):
		return _http_request
	_http_request = HTTPRequest.new()
	_http_request.name = "RemotePaintingFetcher"
	_http_request.timeout = REMOTE_TIMEOUT_SEC
	# En WebGL2 sin hilos compartidos, use_threads=false evita errores de SharedArrayBuffer.
	_http_request.use_threads = not _is_web_platform()
	_http_request.request_completed.connect(_on_http_request_completed)
	add_child(_http_request)
	return _http_request


func _start_http_fetch(pid: String, url: String, is_thumb: bool) -> void:
	if not _can_start_remote_fetch() or not url.begins_with("https://"):
		return
	var req: HTTPRequest = _ensure_http_request()
	var headers := PackedStringArray()
	# Los navegadores gestionan el User-Agent en Web; en Desktop enviamos el identificador exigido por Wikimedia.
	if not _is_web_platform():
		headers.append("User-Agent: %s" % REMOTE_USER_AGENT)
	_active_fetch_pid = pid
	_active_fetch_url = url
	_active_fetch_is_thumb = is_thumb
	_last_remote_fetch_msec = Time.get_ticks_msec()
	var err: Error = req.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		_active_fetch_pid = ""
		_active_fetch_url = ""
		_active_fetch_is_thumb = false


func _on_http_request_completed(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var pid: String = _active_fetch_pid
	var url: String = _active_fetch_url
	var is_thumb: bool = _active_fetch_is_thumb
	_active_fetch_pid = ""
	_active_fetch_url = ""
	_active_fetch_is_thumb = false

	if pid.is_empty() or result != HTTPRequest.RESULT_SUCCESS or response_code != 200 or body.is_empty():
		return

	var img: Image = _decode_image_from_bytes(body, url)
	if img == null or img.is_empty() or img.get_width() < 32 or img.get_height() < 32:
		return

	if is_thumb:
		var thumb_tex := _make_thumbnail_texture(img)
		_put_remote_thumb_cache(pid, thumb_tex)
		remote_thumbnail_cached.emit(pid)
	else:
		var normalized := _normalize_puzzle_image(img)
		_put_remote_ram_cache(pid, normalized)
		_save_to_disk_cache(pid, normalized)
		var thumb_tex := _make_thumbnail_texture(normalized)
		_put_remote_thumb_cache(pid, thumb_tex)
		remote_painting_cached.emit(pid)
		remote_thumbnail_cached.emit(pid)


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
		"date": "",
		"source": "Tu Casa",
		"license": "Public Domain",
		"commons_url": "",
		"collection": "Offline Fallback",
		"is_remote": false,
	}
