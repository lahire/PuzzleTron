extends Node


#Robadísimo
## JSON Auto-Save & Load manager (Autoload: SaveManager).
## Persists meta & economy progress (Credits, Shop levels, Research, Prestige/Skills, Gallery, Cosmetics, Void Tables)
## to user://puzzletron_save.json every 15s and on key milestones.

const DEFAULT_SAVE_PATH: String = "user://puzzletron_save.json"
const WEB_LOCALSTORAGE_KEY: String = "puzzletron_save_v2"
const AUTOSAVE_INTERVAL_SEC: float = 15.0

var auto_save_enabled: bool = true
var _autosave_timer: float = 0.0
var _is_loading: bool = false
var _event_save_pending: bool = false


func _ready() -> void:
	GameState.upgrade_purchased.connect(func(_id, _l): _trigger_event_save())
	GameState.tier_unlocked.connect(func(_m): _trigger_event_save())
	GameState.research_started.connect(func(_r): _trigger_event_save())
	GameState.research_completed.connect(func(_r): _trigger_event_save())
	GameState.prestige_updated.connect(_trigger_event_save)
	GameState.reincarnated.connect(func(_c, _g): _trigger_event_save())
	GameState.cosmetic_changed.connect(_trigger_event_save)
	GameState.puzzle_completed.connect(func(_t, _b): _trigger_event_save())
	GameState.tutorial_completed_changed.connect(func(_c): _trigger_event_save())
	GameState.achievement_unlocked.connect(func(_a): _trigger_event_save())
	GameState.play_mode_changed.connect(func(_m): _trigger_event_save())


func _process(delta: float) -> void:
	if not auto_save_enabled:
		return
	_autosave_timer += delta
	if _autosave_timer >= AUTOSAVE_INTERVAL_SEC:
		_autosave_timer = 0.0
		save_game()


func _trigger_event_save() -> void:
	# Evita guardar de forma recursiva durante `load_game()` y agrupa múltiples señales del mismo frame en un solo guardado.
	if not auto_save_enabled or _is_loading or _event_save_pending:
		return
	_event_save_pending = true
	_flush_event_save.call_deferred()


func _flush_event_save() -> void:
	_event_save_pending = false
	if auto_save_enabled and not _is_loading:
		save_game()


func serialize_state() -> Dictionary:
	return {
		"version": 2,
		"credits_m": GameState.credits.mantissa,
		"credits_e": GameState.credits.exponent,
		"lifetime_m": GameState.lifetime_credits.mantissa,
		"lifetime_e": GameState.lifetime_credits.exponent,
		"shop_unlocked": GameState.shop_unlocked,
		"tutorial_completed": GameState.tutorial_completed,
		"puzzles_solved": GameState.puzzles_solved,
		"total_pieces_connected": GameState.total_pieces_connected,
		"current_painting_id": GameState.current_painting_id,
		"unlocked_achievements": GameState.unlocked_achievements.duplicate(),
		"current_tier_index": GameState.current_tier_index,
		"unlocked_tier_max": GameState.unlocked_tier_max,
		"upgrade_levels": GameState.upgrade_levels.duplicate(),
		"completed_research": GameState.completed_research.duplicate(),
		"active_research_id": GameState.active_research_id,
		"active_research_elapsed": GameState.active_research_elapsed,
		"solved_paintings": GameState.solved_paintings.duplicate(true),
		"has_conquered_1000": GameState.has_conquered_1000,
		"reincarnation_count": GameState.reincarnation_count,
		"epiphany": GameState.epiphany,
		"total_epiphany_earned": GameState.total_epiphany_earned,
		"prestige_skills": GameState.prestige_skills.duplicate(),
		"owned_table_themes": GameState.owned_table_themes.duplicate(),
		"active_table_theme": GameState.active_table_theme,
		"owned_helper_palettes": GameState.owned_helper_palettes.duplicate(),
		"active_helper_palette": GameState.active_helper_palette,
		"cozy_fog_enabled": GameState.cozy_fog_enabled,
		"selected_vows": GameState.selected_vows.duplicate(),
		"play_mode": GameState.play_mode,
	}


## Restaura todo el estado desde un diccionario deserializado de JSON.
## Usa helpers tipados (`_load_bn`, `_load_int_dict`, `_load_bool_dict`, etc.) para
## validar claves contra `GameCatalog` y evitar que saves viejos o corruptos rompan los tipos.
func deserialize_state(data: Dictionary) -> bool:
	if data.is_empty():
		return false

	_is_loading = true
	GameState.reset_state()
	GameState.credits = _load_bn(data, "credits")
	GameState.lifetime_credits = _load_bn(data, "lifetime")
	GameState.shop_unlocked = bool(data.get("shop_unlocked", false))
	GameState.puzzles_solved = int(data.get("puzzles_solved", 0))
	GameState.total_pieces_connected = int(data.get("total_pieces_connected", 0))
	GameState.current_painting_id = str(data.get("current_painting_id", ""))
	_load_bool_dict(data, "unlocked_achievements", GameState.unlocked_achievements, GameState.ACHIEVEMENT_DEFS)
	# Si cargamos un save viejo que no tenía el campo, evitamos mostrarle el tutorial a alguien que ya avanzó.
	var default_tut_done: bool = GameState.shop_unlocked or GameState.puzzles_solved > 0
	GameState.tutorial_completed = bool(data.get("tutorial_completed", default_tut_done))
	GameState.has_conquered_1000 = bool(data.get("has_conquered_1000", false))
	GameState.reincarnation_count = int(data.get("reincarnation_count", 0))
	GameState.epiphany = int(data.get("epiphany", 0))
	GameState.total_epiphany_earned = int(data.get("total_epiphany_earned", 0))

	var max_t: int = GameState.get_max_playable_tier_index()
	GameState.unlocked_tier_max = clampi(int(data.get("unlocked_tier_max", 0)), 0, max_t)
	GameState.current_tier_index = clampi(int(data.get("current_tier_index", 0)), 0, GameState.unlocked_tier_max)

	_load_int_dict(data, "upgrade_levels", GameState.upgrade_levels, GameState.UPGRADE_DEFS)
	_load_bool_dict(data, "completed_research", GameState.completed_research, GameState.RESEARCH_DEFS)

	# Si un save viejo de v2 tenía una investigación en curso con reloj, la completamos al instante al migrar.
	var active_res: String = str(data.get("active_research_id", ""))
	if not active_res.is_empty() and GameState.RESEARCH_DEFS.has(active_res):
		GameState.completed_research[active_res] = true
	GameState.active_research_id = ""
	GameState.active_research_elapsed = 0.0

	_load_gallery(data)
	_load_int_dict(data, "prestige_skills", GameState.prestige_skills, GameState.SKILL_DEFS)

	_load_bool_dict(data, "owned_table_themes", GameState.owned_table_themes, GameState.TABLE_THEMES)
	GameState.active_table_theme = _pick_owned_cosmetic(
		data, "active_table_theme", GameState.TABLE_THEMES, GameState.owned_table_themes, GameCatalog.ThemeId.CULTIST_TEAL
	)

	_load_bool_dict(data, "owned_helper_palettes", GameState.owned_helper_palettes, GameState.HELPER_PALETTES)
	GameState.active_helper_palette = _pick_owned_cosmetic(
		data, "active_helper_palette", GameState.HELPER_PALETTES, GameState.owned_helper_palettes, GameCatalog.PaletteId.SPECTRAL
	)
	GameState.cozy_fog_enabled = bool(data.get("cozy_fog_enabled", false))

	_load_bool_dict(data, "selected_vows", GameState.selected_vows, GameState.VOW_DEFS)
	GameState.play_mode = clampi(int(data.get("play_mode", GameState.PlayMode.FULL_IDLE)), GameState.PlayMode.MANUAL, GameState.PlayMode.FULL_IDLE)
	GameState.automation_paused = (GameState.play_mode == GameState.PlayMode.MANUAL)

	# Emit refresh signals so UI & 3D scene sync cleanly
	GameState.shop_unlocked_changed.emit(GameState.shop_unlocked)
	GameState.credits_changed.emit(GameState.credits)
	GameState.tier_changed.emit(GameState.current_tier_index)
	GameState.prestige_updated.emit()
	GameState.cosmetic_changed.emit()
	GameState.table_size_changed.emit(GameState.get_table_size_tier())
	GameState.void_tables_changed.emit()
	GameState.gallery_updated.emit(GameState.solved_paintings.size())
	GameState.play_mode_changed.emit(GameState.play_mode)
	GameState.automation_paused_changed.emit(GameState.automation_paused)
	_is_loading = false
	return true


func _load_bn(data: Dictionary, key: String) -> BigNumber:
	return BigNumber.from_parts(float(data.get(key + "_m", 0.0)), int(data.get(key + "_e", 0)))


func _load_int_dict(data: Dictionary, key: String, target: Dictionary, valid_keys: Dictionary = {}) -> void:
	var src: Variant = data.get(key, {})
	if not (src is Dictionary):
		return
	for k in src.keys():
		if valid_keys.is_empty() or valid_keys.has(k):
			target[k] = int(src[k])


func _load_bool_dict(data: Dictionary, key: String, target: Dictionary, valid_keys: Dictionary = {}) -> void:
	var src: Variant = data.get(key, {})
	if not (src is Dictionary):
		return
	for k in src.keys():
		if bool(src[k]) and (valid_keys.is_empty() or valid_keys.has(k)):
			target[k] = true


func _load_gallery(data: Dictionary) -> void:
	var gallery: Variant = data.get("solved_paintings", {})
	if not (gallery is Dictionary):
		return
	for pid in gallery.keys():
		var rec: Variant = gallery[pid]
		if rec is Dictionary:
			GameState.solved_paintings[str(pid)] = {
				"solve_count": int(rec.get("solve_count", 1)),
				"best_pieces": int(rec.get("best_pieces", 50)),
				"masterpiece_seals": int(rec.get("masterpiece_seals", 0)),
			}


func _pick_owned_cosmetic(data: Dictionary, key: String, valid_defs: Dictionary, owned: Dictionary, fallback: String) -> String:
	var candidate: String = str(data.get(key, fallback))
	if valid_defs.has(candidate) and owned.has(candidate):
		return candidate
	return fallback


## Serializa el progreso actual a JSON y lo escribe en disco en `path`.
## En builds Web (GitHub Pages), además espeja el JSON de forma síncrona en `window.localStorage`
## para que cerrar la pestaña enseguida tras un Ascenso nunca pierda el guardado por el flush asíncrono de IndexedDB.
func save_game(path: String = DEFAULT_SAVE_PATH) -> bool:
	var json_txt: String = JSON.stringify(serialize_state(), "\t")
	var web_ok: bool = false
	if path == DEFAULT_SAVE_PATH and OS.has_feature("web"):
		web_ok = _web_localstorage_write(json_txt)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return web_ok
	f.store_string(json_txt)
	f.close()
	return true


## Lee y parsea el archivo JSON de guardado en `path` para restaurar la partida.
## En Web prioriza `window.localStorage` (síncrono) y cae en `user://` si está vacío o corrupto.
func load_game(path: String = DEFAULT_SAVE_PATH) -> bool:
	if path == DEFAULT_SAVE_PATH and OS.has_feature("web"):
		var web_txt: String = _web_localstorage_read()
		if not web_txt.is_empty():
			var wjson := JSON.new()
			if wjson.parse(web_txt) == OK and (wjson.data is Dictionary):
				return deserialize_state(wjson.data)

	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var txt: String = f.get_as_text()
	f.close()

	var json := JSON.new()
	if json.parse(txt) != OK or not (json.data is Dictionary):
		return false
	return deserialize_state(json.data)


func delete_save(path: String = DEFAULT_SAVE_PATH) -> void:
	if path == DEFAULT_SAVE_PATH and OS.has_feature("web"):
		_web_localstorage_clear()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _web_localstorage_write(json_txt: String) -> bool:
	var js_str: String = JSON.stringify(json_txt)
	var res: Variant = JavaScriptBridge.eval("try { window.localStorage.setItem('%s', %s); true; } catch (e) { false; }" % [WEB_LOCALSTORAGE_KEY, js_str])
	return bool(res)


func _web_localstorage_read() -> String:
	var res: Variant = JavaScriptBridge.eval("try { window.localStorage.getItem('%s') || ''; } catch (e) { ''; }" % WEB_LOCALSTORAGE_KEY)
	return str(res) if res != null else ""


func _web_localstorage_clear() -> void:
	JavaScriptBridge.eval("try { window.localStorage.removeItem('%s'); } catch (e) {}" % WEB_LOCALSTORAGE_KEY)
