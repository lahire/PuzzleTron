extends Node

## El Core del State
## Act I (50 -> 1,000 pcs): Auto muy basico
## Act II (10K -> 1e20 pcs): Reincarnate, y demas


#TODO 90% de este codigo se puede sacar y meterlo en otro lado (en particular, research y prestige)

signal credits_changed(new_credits: BigNumber)
signal upgrade_purchased(upgrade_id: String, new_level: int)
signal tier_unlocked(new_max_tier: int)
signal shop_unlocked_changed(unlocked: bool)
signal time_scale_changed(new_scale: float)
signal automation_paused_changed(paused: bool)
signal stop_at_one_left_changed(enabled: bool)
signal puzzle_progress_changed(connected: int, total_links: BigNumber)
signal puzzle_completed(tier_index: int, bonus: BigNumber)
signal tier_changed(tier_index: int)
signal painting_info_changed(title: String, artist: String, source: String)
signal gallery_updated(unlocked_count: int)

# Phase 2 / Research signales
signal research_started(research_id: String)
signal research_progress_changed(research_id: String, elapsed: float, duration: float)
signal research_completed(research_id: String)
signal prestige_updated()
signal reincarnated(new_count: int, epiphany_gained: int)
signal cosmetic_changed()
signal table_size_changed(table_tier: int)
signal void_tables_changed()
signal vows_changed()
signal tutorial_completed_changed(completed: bool)
signal achievement_unlocked(achievement_id: String)
signal play_mode_changed(mode: int)
signal frenzy_changed(remaining_sec: float)

enum PlayMode {
	MANUAL,    # 100% manual (automatización pausada)
	HYBRID,    # Bots arman piezas normales, el jugador desbloquea piezas clave / bolsas
	FULL_IDLE, # Automatización completa sin compuerta humana
}

enum PuzzleMode {
	HANDS_ON = GameCatalog.PuzzleMode.HANDS_ON,       # Juego manual
	SWARM_MACRO = GameCatalog.PuzzleMode.SWARM_MACRO, # Escala masiva / modo macro
}

# --- Economy  ---
var credits: BigNumber = BigNumber.zero()
var lifetime_credits: BigNumber = BigNumber.zero()
var shop_unlocked: bool = false
var tutorial_completed: bool = false
var puzzles_solved: int = 0
var active_tier_index: int = 0   # Tier del puzzle
var current_tier_index: int = 0  # Tier del próximo puzzle
var unlocked_tier_max: int = 0
var time_scale: float = 1.0
var automation_paused: bool = false
var play_mode: int = PlayMode.HYBRID
var frenzy_remaining: float = 0.0
var stop_at_one_left: bool = false

var placed_pieces_current: int = 0
var total_pieces_current: BigNumber = BigNumber.from_float(49.0)

var current_painting_id: String = ""
var current_painting_title: String = "Preparando el tablero..."
var current_painting_artist: String = ""
var current_painting_source: String = ""

var upgrade_levels: Dictionary = {}

# --- Estado de Research  ---
var completed_research: Dictionary = {} # research_id -> true
var active_research_id: String = ""
var active_research_elapsed: float = 0.0

# --- Desafíos ---
var selected_vows: Dictionary = {}       # vow_id -> true (desafíos)
var active_puzzle_vows: Dictionary = {}  # vow_id -> true (desafíos activos)

# --- Tracker de credits per second ---
const CPS_WINDOW_SECS: int = 5
var _cps_buckets: Array[BigNumber] = []
var _cps_bucket_times: PackedInt32Array = PackedInt32Array()
var _sim_clock: float = 0.0
var _bench_accum: float = 0.0

# --- el Meta persiste entre resets ---
var solved_paintings: Dictionary = {} # painting_id -> { "solve_count": int, "best_pieces": int }
var unlocked_achievements: Dictionary = {} # achievement_id -> true (persiste entre Ascensos)
var total_pieces_connected: int = 0
var has_conquered_1000: bool = false
var reincarnation_count: int = 0
var epiphany: int = 0
var total_epiphany_earned: int = 0
var prestige_skills: Dictionary = {} # skill_id -> int level

var owned_table_themes: Dictionary = {GameCatalog.ThemeId.CULTIST_TEAL: true}
var active_table_theme: String = GameCatalog.ThemeId.CULTIST_TEAL
var owned_helper_palettes: Dictionary = {GameCatalog.PaletteId.SPECTRAL: true}
var active_helper_palette: String = GameCatalog.PaletteId.SPECTRAL
var cozy_fog_enabled: bool = false

## Re-exportamos las tablas del catálogo para mantener compatibilidad con toda la UI y los tests.
const TIERS := GameCatalog.TIERS
const UPGRADE_DEFS := GameCatalog.UPGRADE_DEFS
const UPGRADE_ORDER := GameCatalog.UPGRADE_ORDER
const RESEARCH_DEFS := GameCatalog.RESEARCH_DEFS
const RESEARCH_ORDER := GameCatalog.RESEARCH_ORDER
const SKILL_DEFS := GameCatalog.SKILL_DEFS
const SKILL_ORDER := GameCatalog.SKILL_ORDER
const VOW_DEFS := GameCatalog.VOW_DEFS
const VOW_ORDER := GameCatalog.VOW_ORDER
const TABLE_THEMES := GameCatalog.TABLE_THEMES
const TABLE_THEME_ORDER := GameCatalog.TABLE_THEME_ORDER
const HELPER_PALETTES := GameCatalog.HELPER_PALETTES
const HELPER_PALETTE_ORDER := GameCatalog.HELPER_PALETTE_ORDER
const ACHIEVEMENT_DEFS := GameCatalog.ACHIEVEMENT_DEFS
const ACHIEVEMENT_ORDER := GameCatalog.ACHIEVEMENT_ORDER

const ACHIEVEMENT_CREDIT_BONUS_PER: float = 0.03  # +3% Cr por cada logro desbloqueado
const ACHIEVEMENT_SPEED_BONUS_PER: float = 0.015  # +1.5% velocidad por cada logro desbloqueado
const HAND_MILESTONES: Array[int] = [25, 50, 100]
const COLLECTION_MILESTONES: Array[int] = [10, 25, 50, 100, 153, 250, 400, 600]

const FRENZY_DURATION_SEC: float = 20.0
const FRENZY_CREDIT_MULT: float = 4.0
const FRENZY_SPEED_MULT: float = 1.5
const KEYSTONE_INSTANT_MULT: float = 10.0
const OFFLINE_MIN_SECONDS: int = 60
const OFFLINE_BASE_CAP_SECONDS: int = 8 * 3600
const OFFLINE_CHRONO_BONUS_SECONDS: int = 4 * 3600
const OFFLINE_VAULT_STEP_SECONDS: int = 4 * 3600


func _ready() -> void:
	_reset_cps_buckets()
	reset_state()


func _process(delta: float) -> void:
	_sim_clock += delta

	if frenzy_remaining > 0.0 and time_scale > 0.0:
		frenzy_remaining = maxf(frenzy_remaining - delta * time_scale, 0.0)
		if frenzy_remaining <= 0.0:
			frenzy_changed.emit(0.0)

	# Ingreso pasivo por segundo de la Mesa de Aprendiz (Acto I/II)
	if time_scale > 0.0 and get_upgrade_level(GameCatalog.UpgradeId.APP_BENCH) > 0:
		_bench_accum += delta * time_scale
		if _bench_accum >= 1.0:
			var whole_secs: float = floor(_bench_accum)
			_bench_accum -= whole_secs
			var bench_rate: BigNumber = get_bench_credits_per_sec()
			if not bench_rate.is_zero():
				var earned: BigNumber = bench_rate.mul_float(whole_secs).floor_bn()
				if not earned.is_zero():
					# Pasamos from_automation=false para evitar doble conteo en get_credits_per_sec()
					add_credits(earned, false)

	if active_research_id.is_empty():
		return
	var dt: float = delta * maxf(time_scale, 0.0)
	if dt <= 0.0:
		return
	var def: Dictionary = RESEARCH_DEFS.get(active_research_id, {})
	if def.is_empty():
		active_research_id = ""
		return
	var dur: float = float(def["duration"]) / get_research_speed_multiplier()
	active_research_elapsed += dt
	if active_research_elapsed >= dur:
		var finished_id: String = active_research_id
		active_research_id = ""
		active_research_elapsed = 0.0
		completed_research[finished_id] = true
		research_completed.emit(finished_id)
		if finished_id == GameCatalog.ResearchId.TABLE_EXT_1 or finished_id == GameCatalog.ResearchId.TABLE_EXT_2:
			table_size_changed.emit(get_table_size_tier())
	else:
		research_progress_changed.emit(active_research_id, active_research_elapsed, dur)


func reset_state() -> void:
	credits = BigNumber.zero()
	lifetime_credits = BigNumber.zero()
	shop_unlocked = false
	tutorial_completed = false
	puzzles_solved = 0
	active_tier_index = 0
	current_tier_index = 0
	unlocked_tier_max = 0
	time_scale = 1.0
	automation_paused = false
	play_mode = PlayMode.FULL_IDLE
	frenzy_remaining = 0.0
	stop_at_one_left = false
	placed_pieces_current = 0
	current_painting_id = ""
	solved_paintings.clear()
	unlocked_achievements.clear()
	total_pieces_connected = 0
	selected_vows.clear()
	active_puzzle_vows.clear()
	_reset_cps_buckets()
	_bench_accum = 0.0

	completed_research.clear()
	active_research_id = ""
	active_research_elapsed = 0.0
	_reset_cps_buckets()

	has_conquered_1000 = false
	reincarnation_count = 0
	epiphany = 0
	total_epiphany_earned = 0
	prestige_skills.clear()
	for sid in SKILL_DEFS.keys():
		prestige_skills[sid] = 0

	owned_table_themes = {GameCatalog.ThemeId.CULTIST_TEAL: true}
	active_table_theme = GameCatalog.ThemeId.CULTIST_TEAL
	owned_helper_palettes = {GameCatalog.PaletteId.SPECTRAL: true}
	active_helper_palette = GameCatalog.PaletteId.SPECTRAL
	cozy_fog_enabled = false

	for id in UPGRADE_DEFS.keys():
		upgrade_levels[id] = 0


## Marca el tutorial del primer puzzle como completado (o salteado) y dispara guardado.
func complete_tutorial() -> void:
	if tutorial_completed:
		return
	tutorial_completed = true
	tutorial_completed_changed.emit(true)


# --- Logica de los resets (prestige) ---

func is_void_era_unlocked() -> bool:
	return reincarnation_count >= 1


func get_max_playable_tier_index() -> int:
	# Pre prestigio solo podes resolver hasta 10000, despues desbloquea mas tiers
	return (TIERS.size() - 1) if is_void_era_unlocked() else 5


func get_tier(index: int = -1) -> Dictionary:
	var idx: int = current_tier_index if index < 0 else index
	idx = clampi(idx, 0, TIERS.size() - 1)
	return TIERS[idx]


func is_active_tier_void_macro() -> bool:
	var t: Dictionary = get_tier(active_tier_index)
	return int(t["mode"]) == PuzzleMode.SWARM_MACRO


func get_tier_piece_count(index: int = -1) -> BigNumber:
	var t: Dictionary = get_tier(index)
	return BigNumber.from_parts(float(t["piece_count"]), int(t["piece_exp"]))


func get_tier_piece_count_text(index: int = -1) -> String:
	var bn: BigNumber = get_tier_piece_count(index)
	if bn.exponent < 4:
		return str(int(round(bn.to_float())))
	return bn.format(2)


func has_next_tier_to_unlock() -> bool:
	return unlocked_tier_max < get_max_playable_tier_index()


func get_next_tier_unlock_cost() -> BigNumber:
	if not has_next_tier_to_unlock():
		return BigNumber.zero()
	var next_t: Dictionary = TIERS[unlocked_tier_max + 1]
	return BigNumber.from_parts(float(next_t["unlock_cost"]), int(next_t.get("unlock_exp", 0)))


func can_afford_next_tier() -> bool:
	if not has_next_tier_to_unlock():
		return false
	return credits.gte(get_next_tier_unlock_cost())


func buy_next_tier_unlock() -> bool:
	if not can_afford_next_tier():
		return false
	var cost: BigNumber = get_next_tier_unlock_cost()
	credits = credits.sub(cost)
	if credits.lt(BigNumber.zero()):
		credits = BigNumber.zero()
	unlocked_tier_max += 1
	current_tier_index = unlocked_tier_max
	credits_changed.emit(credits)
	tier_unlocked.emit(unlocked_tier_max)
	tier_changed.emit(current_tier_index)
	check_achievements()
	return true


# --- El Shop ---

func get_upgrade_level(id: String) -> int:
	return int(upgrade_levels.get(id, 0))


func get_upgrade_cost_at_level(id: String, lvl: int) -> BigNumber:
	var def: Dictionary = UPGRADE_DEFS[id]
	var base: BigNumber = BigNumber.from_float(float(def["base_cost"]))
	var growth: BigNumber = BigNumber.from_float(float(def["growth"])).pow_int(lvl)
	var cost: BigNumber = base.mul(growth)
	if id == GameCatalog.UpgradeId.HALL_TABLE:
		var discount: float = pow(0.85, float(get_skill_level(GameCatalog.SkillId.HALL_ARCHITECTURE)))
		cost = cost.mul_float(discount)
	return cost.floor_bn()


func get_upgrade_cost(id: String) -> BigNumber:
	return get_upgrade_cost_at_level(id, get_upgrade_level(id))


## Calcula el costo total de comprar `qty` niveles seguidos de `id` usando la serie geométrica
## (igual que Cookie Clicker al cambiar el selector Buy 1 / 10 / 100).
func get_bulk_upgrade_cost(id: String, qty: int) -> BigNumber:
	if not UPGRADE_DEFS.has(id) or qty <= 0:
		return BigNumber.zero()
	var def: Dictionary = UPGRADE_DEFS[id]
	var lvl: int = get_upgrade_level(id)
	var max_lvl: int = int(def.get("max_level", 0))
	var eff_qty: int = qty
	if max_lvl > 0:
		eff_qty = mini(qty, maxi(max_lvl - lvl, 0))
	if eff_qty <= 0:
		return BigNumber.zero()
	if eff_qty == 1:
		return get_upgrade_cost_at_level(id, lvl)

	var first_cost: BigNumber = get_upgrade_cost_at_level(id, lvl)
	var r: float = float(def["growth"])
	if absf(r - 1.0) < 0.0001:
		return first_cost.mul_float(float(eff_qty)).floor_bn()
	# Serie geométrica: first * (r^n - 1) / (r - 1)
	var rn: BigNumber = BigNumber.from_float(r).pow_int(eff_qty)
	var numer: BigNumber = rn.sub(BigNumber.from_float(1.0))
	return first_cost.mul(numer).div_float(r - 1.0).floor_bn()


## Devuelve cuántos niveles de `id` podés pagar ahora mismo con `credits` (hasta `cap`).
func get_max_affordable_count(id: String, cap: int = 1000) -> int:
	if not UPGRADE_DEFS.has(id) or not is_upgrade_visible(id) or is_upgrade_maxed(id):
		return 0
	var def: Dictionary = UPGRADE_DEFS[id]
	var lvl: int = get_upgrade_level(id)
	var max_lvl: int = int(def.get("max_level", 0))
	var limit: int = cap
	if max_lvl > 0:
		limit = mini(limit, maxi(max_lvl - lvl, 0))
	if limit <= 0 or not credits.gte(get_upgrade_cost_at_level(id, lvl)):
		return 0

	# Búsqueda binaria sobre la serie geométrica para que "Buy Max" sea O(log N) incluso en 1e20+.
	var lo: int = 1
	var hi: int = limit
	while lo < hi:
		var mid: int = (lo + hi + 1) / 2
		if credits.gte(get_bulk_upgrade_cost(id, mid)):
			lo = mid
		else:
			hi = mid - 1
	return lo


func is_upgrade_visible(id: String) -> bool:
	var def: Dictionary = UPGRADE_DEFS.get(id, {})
	if bool(def.get("void_only", false)) and not is_void_era_unlocked():
		return false
	return true


func is_upgrade_maxed(id: String) -> bool:
	var def: Dictionary = UPGRADE_DEFS[id]
	var max_lvl: int = int(def.get("max_level", 0))
	return max_lvl > 0 and get_upgrade_level(id) >= max_lvl


func can_afford(id: String) -> bool:
	if not is_upgrade_visible(id) or is_upgrade_maxed(id):
		return false
	return credits.gte(get_upgrade_cost(id))


func buy_upgrade(id: String) -> bool:
	return buy_upgrade_bulk(id, 1) > 0


## Compra `qty` niveles de `id` de golpe (si `qty <= 0`, compra el máximo asequible).
## Devuelve cuántos niveles se compraron realmente.
func buy_upgrade_bulk(id: String, qty: int) -> int:
	if not UPGRADE_DEFS.has(id) or not is_upgrade_visible(id) or is_upgrade_maxed(id):
		return 0
	var buy_n: int = get_max_affordable_count(id) if qty <= 0 else qty
	var def: Dictionary = UPGRADE_DEFS[id]
	var max_lvl: int = int(def.get("max_level", 0))
	if max_lvl > 0:
		buy_n = mini(buy_n, maxi(max_lvl - get_upgrade_level(id), 0))
	if buy_n <= 0:
		return 0

	var cost: BigNumber = get_bulk_upgrade_cost(id, buy_n)
	if not credits.gte(cost):
		return 0
	credits = credits.sub(cost)
	if credits.lt(BigNumber.zero()):
		credits = BigNumber.zero()
	upgrade_levels[id] = get_upgrade_level(id) + buy_n
	credits_changed.emit(credits)
	upgrade_purchased.emit(id, upgrade_levels[id])
	if id == GameCatalog.UpgradeId.HALL_TABLE or id == GameCatalog.UpgradeId.GUILD_PATRONAGE or id == GameCatalog.UpgradeId.GRAND_CHAPTERS:
		void_tables_changed.emit()
	check_achievements()
	return buy_n


# --- Mejoras instantáneas de hitos (estilo Cookie Clicker, sin barra de espera) ---

func has_research(id: String) -> bool:
	return completed_research.has(id)


func is_research_unlocked(id: String) -> bool:
	var def: Dictionary = RESEARCH_DEFS.get(id, {})
	if def.is_empty():
		return false
	for req in def.get("requires", []):
		if not has_research(str(req)):
			return false
	return true


func get_research_cost(id: String) -> BigNumber:
	var def: Dictionary = RESEARCH_DEFS.get(id, {})
	if def.is_empty():
		return BigNumber.zero()
	var discount: float = pow(0.85, float(get_skill_level(GameCatalog.SkillId.SCHOLARLY_FOCUS)))
	return BigNumber.from_float(float(def["cost"]) * discount).floor_bn()


func can_start_research(id: String) -> bool:
	if has_research(id) or not is_research_unlocked(id):
		return false
	return credits.gte(get_research_cost(id))


## Compra y aplica al instante la mejora de hito `id` (sin espera de reloj).
func start_research(id: String) -> bool:
	if not can_start_research(id):
		return false
	var cost: BigNumber = get_research_cost(id)
	credits = credits.sub(cost)
	if credits.lt(BigNumber.zero()):
		credits = BigNumber.zero()
	completed_research[id] = true
	active_research_id = ""
	active_research_elapsed = 0.0
	credits_changed.emit(credits)
	research_started.emit(id)
	research_completed.emit(id)
	if id == GameCatalog.ResearchId.TABLE_EXT_1 or id == GameCatalog.ResearchId.TABLE_EXT_2:
		table_size_changed.emit(get_table_size_tier())
	check_achievements()
	return true


func get_research_speed_multiplier() -> float:
	return 1.0 + 0.5 * float(get_skill_level(GameCatalog.SkillId.SCHOLARLY_FOCUS))


func get_active_research_duration() -> float:
	if active_research_id.is_empty() or not RESEARCH_DEFS.has(active_research_id):
		return 1.0
	return float(RESEARCH_DEFS[active_research_id]["duration"]) / get_research_speed_multiplier()


func get_table_size_tier() -> int:
	if has_research(GameCatalog.ResearchId.TABLE_EXT_2):
		return 2
	if has_research(GameCatalog.ResearchId.TABLE_EXT_1):
		return 1
	return 0


func get_table_dimensions() -> Vector2:
	match get_table_size_tier():
		0:
			return Vector2(36.0, 24.0)
		1:
			return Vector2(46.0, 30.0)
		_:
			return Vector2(58.0, 38.0)


# --- Prestige / Reincarnation / Cosas permanentes ---

## Devuelve los créditos mínimos que hay que juntar en la partida actual para poder volver a Ascender
## (escala exponencialmente con `reincarnation_count` para evitar spammear el botón gratis).
func get_next_ascension_credit_threshold() -> BigNumber:
	if reincarnation_count <= 0:
		return BigNumber.zero()
	var exp_req: int = 7 + 2 * reincarnation_count # 1e9, 1e11, 1e13, 1e15...
	return BigNumber.from_parts(1.0, exp_req)


func can_reincarnate() -> bool:
	if not has_conquered_1000:
		return false
	if reincarnation_count > 0 and lifetime_credits.lt(get_next_ascension_credit_threshold()):
		return false
	return get_pending_epiphany() > 0


## Calcula las Estrellas de Prestigio pendientes calibradas para la curva Economy 2.0 (10-40 ★ por Ascenso).
func get_pending_epiphany() -> int:
	if not has_conquered_1000:
		return 0
	if reincarnation_count > 0 and lifetime_credits.lt(get_next_ascension_credit_threshold()):
		return 0
	var log_cr: float = 0.0
	if not lifetime_credits.is_zero():
		log_cr = float(lifetime_credits.exponent) + log(maxf(absf(lifetime_credits.mantissa), 1.0)) / log(10.0)
	var excess_log: float = maxf(0.0, log_cr - 6.0)
	var base_ep: float = 5.0 + pow(excess_log, 1.15) * 1.4
	var gallery_mult: float = 1.0 + 0.25 * log(1.0 + float(solved_paintings.size())) + 0.15 * float(get_masterpiece_seal_count())
	var raw_total: int = int(floor(base_ep * gallery_mult))
	return maxi(raw_total, 8)


func get_skill_level(id: String) -> int:
	return int(prestige_skills.get(id, 0))


func get_skill_cost(id: String) -> int:
	var def: Dictionary = SKILL_DEFS[id]
	var lvl: int = get_skill_level(id)
	return int(round(float(def["base_cost"]) * pow(float(def["growth"]), float(lvl))))


func is_skill_maxed(id: String) -> bool:
	var def: Dictionary = SKILL_DEFS[id]
	return get_skill_level(id) >= int(def["max_level"])


func can_buy_skill(id: String) -> bool:
	if not SKILL_DEFS.has(id) or is_skill_maxed(id):
		return false
	return epiphany >= get_skill_cost(id)


func buy_skill(id: String) -> bool:
	if not can_buy_skill(id):
		return false
	epiphany -= get_skill_cost(id)
	var new_lvl: int = get_skill_level(id) + 1
	prestige_skills[id] = new_lvl
	# Si compra Inicio Asistido justo después de ascender y todavía no tiene ese ayudante, se lo damos al instante.
	if id == GameCatalog.SkillId.STARTING_ENTOURAGE:
		var granted_id: String = ""
		if new_lvl == 1 and get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR) == 0:
			granted_id = GameCatalog.UpgradeId.AUTO_CURSOR
		elif new_lvl == 2 and get_upgrade_level(GameCatalog.UpgradeId.COLOR_SORTER) == 0:
			granted_id = GameCatalog.UpgradeId.COLOR_SORTER
		elif new_lvl == 3 and get_upgrade_level(GameCatalog.UpgradeId.PIECE_FLIPPER) == 0:
			granted_id = GameCatalog.UpgradeId.PIECE_FLIPPER
		if not granted_id.is_empty():
			upgrade_levels[granted_id] = 1
			upgrade_purchased.emit(granted_id, 1)
	prestige_updated.emit()
	credits_changed.emit(credits)
	void_tables_changed.emit()
	return true


## Ejecuta el reinicio de Prestige: otorga Epifanía, reinicia la economía/tienda/I+D
## de la partida actual y aplica al instante las habilidades permanentes desbloqueadas.
func perform_reincarnation() -> int:
	if not can_reincarnate():
		return 0
	var gained: int = get_pending_epiphany()
	epiphany += gained
	total_epiphany_earned += gained
	reincarnation_count += 1

	# Hard reset de todo
	credits = BigNumber.zero()
	lifetime_credits = BigNumber.zero()
	active_tier_index = 0
	current_tier_index = 0
	unlocked_tier_max = 0
	placed_pieces_current = 0
	automation_paused = false
	if play_mode == PlayMode.MANUAL:
		play_mode = PlayMode.HYBRID
	frenzy_remaining = 0.0
	completed_research.clear()
	active_research_id = ""
	active_research_elapsed = 0.0
	_reset_cps_buckets()
	_bench_accum = 0.0

	for id in UPGRADE_DEFS.keys():
		upgrade_levels[id] = 0

	# Aplica buffs permanentes de arranque si existen
	var ent_lvl: int = get_skill_level(GameCatalog.SkillId.STARTING_ENTOURAGE)
	if ent_lvl >= 1:
		upgrade_levels[GameCatalog.UpgradeId.AUTO_CURSOR] = 1
	if ent_lvl >= 2:
		upgrade_levels[GameCatalog.UpgradeId.COLOR_SORTER] = 1
	if ent_lvl >= 3:
		upgrade_levels[GameCatalog.UpgradeId.PIECE_FLIPPER] = 1
	upgrade_levels[GameCatalog.UpgradeId.SORTING_PLATE] = get_skill_level(GameCatalog.SkillId.RETAINED_PLATES)
	shop_unlocked = true

	reincarnated.emit(reincarnation_count, gained)
	prestige_updated.emit()
	table_size_changed.emit(get_table_size_tier())
	void_tables_changed.emit()
	credits_changed.emit(credits)
	tier_changed.emit(0)
	play_mode_changed.emit(play_mode)
	frenzy_changed.emit(0.0)
	check_achievements()
	return gained


# --- Cosmetics ---

func buy_or_equip_table_theme(theme_id: String) -> bool:
	if not TABLE_THEMES.has(theme_id):
		return false
	if owned_table_themes.has(theme_id):
		active_table_theme = theme_id
		cosmetic_changed.emit()
		return true
	var cost := BigNumber.from_float(float(TABLE_THEMES[theme_id]["cost"]))
	if not credits.gte(cost):
		return false
	credits = credits.sub(cost)
	if credits.lt(BigNumber.zero()):
		credits = BigNumber.zero()
	owned_table_themes[theme_id] = true
	active_table_theme = theme_id
	credits_changed.emit(credits)
	cosmetic_changed.emit()
	return true


func set_cozy_fog_enabled(enabled: bool) -> void:
	if cozy_fog_enabled == enabled:
		return
	cozy_fog_enabled = enabled
	cosmetic_changed.emit()


func buy_or_equip_helper_palette(palette_id: String) -> bool:
	if not HELPER_PALETTES.has(palette_id):
		return false
	if owned_helper_palettes.has(palette_id):
		active_helper_palette = palette_id
		cosmetic_changed.emit()
		return true
	var cost := BigNumber.from_float(float(HELPER_PALETTES[palette_id]["cost"]))
	if not credits.gte(cost):
		return false
	credits = credits.sub(cost)
	if credits.lt(BigNumber.zero()):
		credits = BigNumber.zero()
	owned_helper_palettes[palette_id] = true
	active_helper_palette = palette_id
	credits_changed.emit(credits)
	cosmetic_changed.emit()
	return true


# --- Desafíos ---

func is_vow_selected(vow_id: String) -> bool:
	return selected_vows.has(vow_id)


func is_vow_active_and_intact(vow_id: String) -> bool:
	return active_puzzle_vows.has(vow_id)


func get_intact_vow_count() -> int:
	return active_puzzle_vows.size()


func get_active_vow_credit_multiplier() -> float:
	var mult: float = 1.0
	for vid in active_puzzle_vows.keys():
		if VOW_DEFS.has(vid):
			mult += float(VOW_DEFS[vid]["credit_bonus"])
	return mult


func toggle_vow(vow_id: String) -> void:
	if not VOW_DEFS.has(vow_id):
		return
	if selected_vows.has(vow_id):
		selected_vows.erase(vow_id)
		# Si desactivás el desafío no ganás el premio
		if active_puzzle_vows.has(vow_id):
			active_puzzle_vows.erase(vow_id)
	else:
		selected_vows[vow_id] = true
	vows_changed.emit()


## Fija las reglas de desafío elegidas al comenzar un rompecabezas nuevo;
## si está activa "A Mano Pura", pausa la automatización de la mesa principal.
func begin_puzzle_vows() -> void:
	active_puzzle_vows = selected_vows.duplicate()
	if active_puzzle_vows.has(GameCatalog.VowId.PURE_HAND):
		set_automation_paused(true)
	vows_changed.emit()


func get_masterpiece_seal_count() -> int:
	var count: int = 0
	for pid in solved_paintings.keys():
		var rec: Dictionary = solved_paintings[pid]
		if int(rec.get("masterpiece_seals", 0)) > 0:
			count += 1
	return count


func get_painting_seals(painting_id: String) -> int:
	if not solved_paintings.has(painting_id):
		return 0
	return int(solved_paintings[painting_id].get("masterpiece_seals", 0))


# --- Math de Multiverso ---

func get_face_down_ratio() -> float:
	if is_vow_active_and_intact(GameCatalog.VowId.SHADOW_SPREAD):
		return 1.0
	var lvl: int = get_skill_level(GameCatalog.SkillId.UPRIGHT_UNBOX)
	match lvl:
		0: return 0.50 #lo normal
		1: return 0.35
		2: return 0.20
		3: return 0.10
		_: return 0.0 #quizas podria cambiar esto para que AL menos haya algo


## Devuelve cuántos hitos discretos de Mano Fantasma (25 / 50 / 100) se alcanzaron y su multiplicador (2x / 4x / 8x).
func get_hand_milestone_multiplier() -> float:
	var hands: int = get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR)
	var mult: float = 1.0
	for m in HAND_MILESTONES:
		if hands >= m:
			mult *= 2.0
	return mult


## Devuelve el próximo hito de Mano Fantasma (25, 50 o 100), o 0 si ya completó todos.
func get_next_hand_milestone() -> int:
	var hands: int = get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR)
	for m in HAND_MILESTONES:
		if hands < m:
			return m
	return 0


## Devuelve el multiplicador extra por hitos de colección en la Galería (10 / 25 / 50 / 100 / 153 / 250 / 400 / 600 cuadros).
func get_gallery_collection_bonus_multiplier() -> float:
	var solved: int = solved_paintings.size()
	var reached: int = 0
	for m in COLLECTION_MILESTONES:
		if solved >= m:
			reached += 1
	return 1.0 + 0.15 * float(reached)


func get_gallery_credit_multiplier() -> float:
	# Bonus credits por resolver cuadros + hitos de colección (duplicable con Curaduría Fina)
	var per_painting: float = 0.02 + 0.10 * float(get_skill_level(GameCatalog.SkillId.GALLERY_MASTERY))
	if has_research(GameCatalog.ResearchId.GALLERY_CURATION):
		per_painting *= 2.0
	return (1.0 + per_painting * float(solved_paintings.size())) * get_gallery_collection_bonus_multiplier()


func get_achievement_count() -> int:
	return unlocked_achievements.size()


func is_achievement_unlocked(ach_id: String) -> bool:
	return unlocked_achievements.has(ach_id)


func get_achievement_credit_multiplier() -> float:
	return 1.0 + ACHIEVEMENT_CREDIT_BONUS_PER * float(unlocked_achievements.size())


func get_achievement_speed_multiplier() -> float:
	return 1.0 + ACHIEVEMENT_SPEED_BONUS_PER * float(unlocked_achievements.size())


func _unlock_achievement(ach_id: String) -> void:
	if unlocked_achievements.has(ach_id) or not ACHIEVEMENT_DEFS.has(ach_id):
		return
	unlocked_achievements[ach_id] = true
	achievement_unlocked.emit(ach_id)


## Evalúa todos los logros y desbloquea los nuevos (se llama en hitos sin costo por frame).
func check_achievements() -> void:
	if total_pieces_connected >= 1:
		_unlock_achievement(GameCatalog.AchievementId.FIRST_CLICK)
	if total_pieces_connected >= 100:
		_unlock_achievement(GameCatalog.AchievementId.PIECES_100)
	if total_pieces_connected >= 1000:
		_unlock_achievement(GameCatalog.AchievementId.PIECES_1000)
	if puzzles_solved >= 1:
		_unlock_achievement(GameCatalog.AchievementId.FIRST_PUZZLE)
	if puzzles_solved >= 5:
		_unlock_achievement(GameCatalog.AchievementId.PUZZLES_5)
	if puzzles_solved >= 20:
		_unlock_achievement(GameCatalog.AchievementId.PUZZLES_20)
	var hands: int = get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR)
	if hands >= 1:
		_unlock_achievement(GameCatalog.AchievementId.FIRST_HELPER)
	if hands >= 10:
		_unlock_achievement(GameCatalog.AchievementId.HANDS_10)
	if hands >= 50:
		_unlock_achievement(GameCatalog.AchievementId.HANDS_50)
	if is_teleport_mode_active():
		_unlock_achievement(GameCatalog.AchievementId.BLINK_ONLINE)
	if completed_research.size() >= 1:
		_unlock_achievement(GameCatalog.AchievementId.FIRST_UPGRADE)
	if completed_research.size() >= RESEARCH_ORDER.size():
		_unlock_achievement(GameCatalog.AchievementId.ALL_UPGRADES)
	if get_masterpiece_seal_count() >= 1:
		_unlock_achievement(GameCatalog.AchievementId.FIRST_CHALLENGE)
	if lifetime_credits.gte(BigNumber.from_parts(1.0, 6)):
		_unlock_achievement(GameCatalog.AchievementId.CREDITS_1M)
	if reincarnation_count >= 1:
		_unlock_achievement(GameCatalog.AchievementId.FIRST_ASCEND)
	if reincarnation_count >= 3:
		_unlock_achievement(GameCatalog.AchievementId.ASCEND_3)
	if get_upgrade_level(GameCatalog.UpgradeId.HALL_TABLE) >= 5:
		_unlock_achievement(GameCatalog.AchievementId.HALL_OWNER)
	if unlocked_tier_max >= TIERS.size() - 1:
		_unlock_achievement(GameCatalog.AchievementId.COSMIC_OPUS)
	if unlocked_tier_max >= 6:
		_unlock_achievement(GameCatalog.AchievementId.TIER_2500)
	if reincarnation_count >= 10:
		_unlock_achievement(GameCatalog.AchievementId.ASCEND_10)
	if solved_paintings.size() >= 250:
		_unlock_achievement(GameCatalog.AchievementId.PAINTINGS_250)
	if solved_paintings.size() >= 500:
		_unlock_achievement(GameCatalog.AchievementId.PAINTINGS_500)


func get_piece_credit_value() -> BigNumber:
	var tier: Dictionary = get_tier(active_tier_index)
	var base_val: float = 5.0 * float(tier["reward_mult"])
	var appraisal_mult: BigNumber = BigNumber.from_float(1.25).pow_int(get_upgrade_level(GameCatalog.UpgradeId.ART_APPRAISAL))
	var gallery_mult: float = get_gallery_credit_multiplier()
	var prestige_mult: float = 1.0 + 0.50 * float(reincarnation_count)
	var ach_mult: float = get_achievement_credit_multiplier()
	var hand_ms_mult: float = get_hand_milestone_multiplier()
	var frenzy_mult: float = 1.0
	if is_frenzy_active():
		frenzy_mult = FRENZY_CREDIT_MULT + 0.5 * float(get_upgrade_level(GameCatalog.UpgradeId.CURATOR_LOUPE))
	var synergy_mult: float = 1.0
	if has_research(GameCatalog.ResearchId.HYPER_SYNERGY):
		var hall_tables: int = mini(get_upgrade_level(GameCatalog.UpgradeId.HALL_TABLE), 100)
		synergy_mult = 1.0 + 0.12 * float(hall_tables)
	var momentum_lvl: int = get_skill_level(GameCatalog.SkillId.ASCENDED_MOMENTUM)
	var momentum_mult: float = pow(2.0, float(momentum_lvl)) if (momentum_lvl > 0 and active_tier_index <= 3) else 1.0
	return BigNumber.from_float(base_val * gallery_mult * prestige_mult * ach_mult * hand_ms_mult * frenzy_mult * synergy_mult * momentum_mult).mul(appraisal_mult).floor_bn()


func get_completion_bonus() -> BigNumber:
	var tier: Dictionary = get_tier(active_tier_index)
	var piece_val: BigNumber = get_piece_credit_value()
	var count_approx: float = float(int(tier["cols"]) * int(tier["rows"]))
	if int(tier["mode"]) == PuzzleMode.SWARM_MACRO:
		count_approx *= 4.0
	var vow_mult: float = get_active_vow_credit_multiplier()
	var loupe_mult: float = 1.0 + 0.15 * float(get_upgrade_level(GameCatalog.UpgradeId.CURATOR_LOUPE))
	return piece_val.mul_float(count_approx * 0.5 * vow_mult * loupe_mult).floor_bn()


## Accuracy de la mano fantasma
func get_cursor_base_accuracy() -> float:
	var acc: float = 0.22
	if has_research(GameCatalog.ResearchId.BORDER_INTUITION):
		acc += 0.10
	if has_research(GameCatalog.ResearchId.COLOR_CLUSTERING):
		acc += 0.08
	if has_research(GameCatalog.ResearchId.SHAPE_SILHOUETTES):
		acc += 0.12
	acc += 0.06 * float(get_upgrade_level(GameCatalog.UpgradeId.CURSOR_PRECISION))
	return clampf(acc, 0.15, 0.98)


func get_cursor_plate_accuracy_bonus() -> float:
	return 0.30 if has_research(GameCatalog.ResearchId.PRECISION_SORTING) else 0.25


func get_agent_speed_multiplier() -> float:
	var agility_lvl: int = get_upgrade_level(GameCatalog.UpgradeId.CURSOR_AGILITY)
	# Escalado suave: 1.14^lvl hasta Nv. 15 y crecimiento lineal controlado arriba de 15.
	var spd: float = pow(1.14, float(mini(agility_lvl, 15))) * (1.0 + 0.05 * float(maxi(agility_lvl - 15, 0)))
	if has_research(GameCatalog.ResearchId.OVERCLOCKED_BLINK):
		spd *= 1.5
	var momentum_lvl: int = get_skill_level(GameCatalog.SkillId.ASCENDED_MOMENTUM)
	if momentum_lvl > 0:
		spd *= (1.0 + 0.20 * float(momentum_lvl))
	# Las manos compradas por encima del tope visual de 24 siguen escalando velocidad real sin destruir el FPS.
	var extra_hands: int = maxi(get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR) - 24, 0)
	if extra_hands > 0:
		spd *= (1.0 + 0.04 * float(extra_hands))
	spd *= get_achievement_speed_multiplier()
	if is_frenzy_active():
		spd *= FRENZY_SPEED_MULT
	return spd


func get_sorter_speed_multiplier() -> float:
	var mult: float = get_agent_speed_multiplier()
	if has_research(GameCatalog.ResearchId.COLOR_CLUSTERING):
		mult *= 1.25
	if has_research(GameCatalog.ResearchId.PRECISION_SORTING):
		mult *= 1.25
	# Los sorters comprados por encima del tope visual de 12 escalan velocidad virtualmente.
	var extra_sorters: int = maxi(get_upgrade_level(GameCatalog.UpgradeId.COLOR_SORTER) - 12, 0)
	if extra_sorters > 0:
		mult *= (1.0 + 0.08 * float(extra_sorters))
	return mult


func get_flipper_batch_size() -> int:
	var base_batch: int = 3 if has_research(GameCatalog.ResearchId.BATCH_FLIPPING) else 1
	# Cada 4 Saltadores extra por encima del tope visual de 12 suma +1 pieza al lote de volteo.
	var extra_flippers: int = maxi(get_upgrade_level(GameCatalog.UpgradeId.PIECE_FLIPPER) - 12, 0)
	return base_batch + (extra_flippers / 4)


func get_island_merge_bonus_rate() -> float:
	return 0.30 if has_research(GameCatalog.ResearchId.MULTI_LINK_SYNERGY) else 0.15


func is_teleport_mode_active() -> bool:
	return get_upgrade_level(GameCatalog.UpgradeId.CURSOR_AGILITY) >= 6


func get_visible_hall_table_count() -> int:
	# muestra hasta 8 mesas alrededor de la mesa principal
	return mini(get_upgrade_level(GameCatalog.UpgradeId.HALL_TABLE), 8)


func get_visible_void_table_count() -> int:
	return get_visible_hall_table_count()


func get_virtual_hall_table_count() -> BigNumber:
	var owned: int = get_upgrade_level(GameCatalog.UpgradeId.HALL_TABLE)
	if owned <= 0:
		return BigNumber.zero()
	var stack_mult: BigNumber = BigNumber.from_float(3.0).pow_int(get_upgrade_level(GameCatalog.UpgradeId.GRAND_CHAPTERS))
	return BigNumber.from_float(float(owned)).mul(stack_mult)


func get_virtual_void_table_count() -> BigNumber:
	return get_virtual_hall_table_count()


## Devuelve los créditos pasivos por segundo de la Mesa de Aprendiz (Acto I/II).
func get_bench_credits_per_sec() -> BigNumber:
	var bench_lvl: int = get_upgrade_level(GameCatalog.UpgradeId.APP_BENCH)
	if bench_lvl <= 0:
		return BigNumber.zero()
	var tier_factor: float = 1.0 + 0.25 * float(active_tier_index)
	var base_rate: float = 18.0 * float(bench_lvl) * tier_factor
	var appraisal_mult: BigNumber = BigNumber.from_float(1.25).pow_int(get_upgrade_level(GameCatalog.UpgradeId.ART_APPRAISAL))
	var gallery_mult: float = get_gallery_credit_multiplier()
	var prestige_mult: float = 1.0 + 0.50 * float(reincarnation_count)
	var ach_mult: float = get_achievement_credit_multiplier()
	return BigNumber.from_float(base_rate * gallery_mult * prestige_mult * ach_mult).mul(appraisal_mult)


## Dame la plata
func get_hall_credits_per_sec() -> BigNumber:
	var v_tables: BigNumber = get_virtual_hall_table_count()
	if v_tables.is_zero():
		return BigNumber.zero()
	var gallery_factor: float = float(maxi(solved_paintings.size(), 1))
	var base_cr_per_table: float = 12.0 * (1.0 + 0.15 * gallery_factor) * (1.0 + 0.50 * float(reincarnation_count))
	var appraisal_mult: BigNumber = BigNumber.from_float(1.25).pow_int(get_upgrade_level(GameCatalog.UpgradeId.ART_APPRAISAL))
	var cond_mult: BigNumber = BigNumber.from_float(1.65).pow_int(get_upgrade_level(GameCatalog.UpgradeId.GUILD_PATRONAGE))
	var bp_mult: BigNumber = BigNumber.from_float(2.5).pow_int(get_skill_level(GameCatalog.SkillId.HALL_ARCHITECTURE))
	return v_tables.mul_float(base_cr_per_table).mul(appraisal_mult).mul(cond_mult).mul(bp_mult)


## Devuelve la suma de todo el ingreso pasivo por segundo (Mesa de Aprendiz + Puzzle Hall).
func get_total_passive_credits_per_sec() -> BigNumber:
	return get_bench_credits_per_sec().add(get_hall_credits_per_sec())


## Devuelve el tope máximo de segundos offline acumulados (8h base + Archivo Nocturno + Bóveda del Sueño).
func get_max_offline_seconds() -> int:
	var cap_sec: int = OFFLINE_BASE_CAP_SECONDS
	if has_research(GameCatalog.ResearchId.CHRONO_ARCHIVE):
		cap_sec += OFFLINE_CHRONO_BONUS_SECONDS
	cap_sec += OFFLINE_VAULT_STEP_SECONDS * get_skill_level(GameCatalog.SkillId.OFFLINE_VAULT)
	return cap_sec


## Devuelve la eficiencia del ingreso offline respecto al ingreso pasivo en vivo (25% base hasta 100%).
func get_offline_efficiency() -> float:
	var night_lvl: int = get_upgrade_level(GameCatalog.UpgradeId.NIGHT_SHIFT)
	var vault_lvl: int = get_skill_level(GameCatalog.SkillId.OFFLINE_VAULT)
	return clampf(0.25 + 0.08 * float(night_lvl) + 0.05 * float(vault_lvl), 0.25, 1.0)


## Calcula el resumen de ganancias offline sin mutar el estado (requiere >= 60s y Cr/s pasivo > 0).
func calculate_offline_earnings(elapsed_sec: int) -> Dictionary:
	var clamped_elapsed: int = maxi(elapsed_sec, 0)
	var capped_sec: int = mini(clamped_elapsed, get_max_offline_seconds())
	var eff: float = get_offline_efficiency()
	var passive_cps: BigNumber = get_total_passive_credits_per_sec()
	var earned: BigNumber = BigNumber.zero()
	if clamped_elapsed >= OFFLINE_MIN_SECONDS and not passive_cps.is_zero():
		earned = passive_cps.mul_float(float(capped_sec) * eff).floor_bn()
	return {
		"elapsed_sec": clamped_elapsed,
		"capped_sec": capped_sec,
		"credits": earned,
		"efficiency": eff,
	}


## Aplica las ganancias offline al balance y desbloquea el logro correspondiente si se acreditaron fondos.
func apply_offline_earnings(elapsed_sec: int) -> Dictionary:
	var summary: Dictionary = calculate_offline_earnings(elapsed_sec)
	var earned: BigNumber = summary["credits"]
	if not earned.is_zero():
		add_credits(earned, false)
		_unlock_achievement(GameCatalog.AchievementId.OFFLINE_RETURN)
	return summary


func _reset_cps_buckets() -> void:
	_cps_buckets.resize(CPS_WINDOW_SECS)
	_cps_bucket_times.resize(CPS_WINDOW_SECS)
	for i in range(CPS_WINDOW_SECS):
		_cps_buckets[i] = BigNumber.zero()
		_cps_bucket_times[i] = -1


## Devuelve el promedio móvil de créditos por segundo de los últimos segundos
## sumado al ingreso pasivo total (Mesa de Aprendiz + Atelier) escalado por `time_scale`.
func get_credits_per_sec() -> BigNumber:
	if _cps_buckets.size() < CPS_WINDOW_SECS:
		_reset_cps_buckets()
	var cur_sec: int = maxi(int(floor(_sim_clock)), 0)
	var auto_sum: BigNumber = BigNumber.zero()
	for i in range(CPS_WINDOW_SECS):
		var bucket_sec: int = _cps_bucket_times[i]
		var age: int = cur_sec - bucket_sec
		if bucket_sec >= 0 and age >= 0 and age < CPS_WINDOW_SECS:
			auto_sum = auto_sum.add(_cps_buckets[i])
	var auto_rate: BigNumber = auto_sum.div_float(float(CPS_WINDOW_SECS))
	var passive_rate: BigNumber = get_total_passive_credits_per_sec().mul_float(maxf(time_scale, 0.0))
	return auto_rate.add(passive_rate)


# --- Mutators ---

## Suma créditos al balance actual y al acumulado histórico; si provienen de
## automatización, alimenta los buckets de Cr/s y destraba la tienda al alcanzar la primera mejora.
func add_credits(amount: BigNumber, from_automation: bool = false) -> void:
	if amount.is_zero():
		return
	credits = credits.add(amount)
	lifetime_credits = lifetime_credits.add(amount)
	if from_automation:
		if _cps_buckets.size() < CPS_WINDOW_SECS:
			_reset_cps_buckets()
		var cur_sec: int = maxi(int(floor(_sim_clock)), 0)
		var idx: int = cur_sec % CPS_WINDOW_SECS
		if _cps_bucket_times[idx] != cur_sec:
			_cps_bucket_times[idx] = cur_sec
			_cps_buckets[idx] = BigNumber.zero()
		_cps_buckets[idx] = _cps_buckets[idx].add(amount)
	if not shop_unlocked:
		for id in UPGRADE_ORDER:
			if can_afford(id):
				shop_unlocked = true
				shop_unlocked_changed.emit(true)
				break
	credits_changed.emit(credits)
	if lifetime_credits.gte(BigNumber.from_parts(1.0, 6)) and not unlocked_achievements.has(GameCatalog.AchievementId.CREDITS_1M):
		check_achievements()


func record_piece_connection(count: int = 1) -> void:
	total_pieces_connected += maxi(count, 1)
	if (
		(total_pieces_connected >= 1 and not unlocked_achievements.has(GameCatalog.AchievementId.FIRST_CLICK))
		or (total_pieces_connected >= 100 and not unlocked_achievements.has(GameCatalog.AchievementId.PIECES_100))
		or (total_pieces_connected >= 1000 and not unlocked_achievements.has(GameCatalog.AchievementId.PIECES_1000))
	):
		check_achievements()


func set_time_scale(scale_val: float) -> void:
	time_scale = clampf(scale_val, 0.0, 4.0)
	time_scale_changed.emit(time_scale)


## Cambia el modo de juego (`MANUAL`, `HYBRID`, `FULL_IDLE`) y sincroniza la pausa de automatización.
func set_play_mode(mode: int) -> void:
	var clamped: int = clampi(mode, PlayMode.MANUAL, PlayMode.FULL_IDLE)
	var should_pause: bool = (clamped == PlayMode.MANUAL)
	if play_mode == clamped and automation_paused == should_pause:
		return
	play_mode = clamped
	set_automation_paused(should_pause)
	play_mode_changed.emit(play_mode)


func set_automation_paused(paused: bool) -> void:
	if automation_paused == paused:
		return
	automation_paused = paused
	if not paused and active_puzzle_vows.has(GameCatalog.VowId.PURE_HAND):
		# evitar manipular desafíos
		active_puzzle_vows.erase(GameCatalog.VowId.PURE_HAND)
		vows_changed.emit()
	if paused and play_mode != PlayMode.MANUAL:
		play_mode = PlayMode.MANUAL
		play_mode_changed.emit(play_mode)
	elif (not paused) and play_mode == PlayMode.MANUAL:
		play_mode = PlayMode.HYBRID
		play_mode_changed.emit(play_mode)
	automation_paused_changed.emit(automation_paused)


## Devuelve `true` cuando el modo Híbrido exige intervención humana en piezas clave / bolsas.
func is_hybrid_human_gate_active() -> bool:
	return play_mode == PlayMode.HYBRID


## Devuelve `true` mientras dure el Frenesí Dorado.
func is_frenzy_active() -> bool:
	return frenzy_remaining > 0.0


## Devuelve la duración vigente del Frenesí Dorado según la investigación Ritmo Dorado.
func get_frenzy_duration_sec() -> float:
	return 30.0 if has_research(GameCatalog.ResearchId.FRENZY_MASTERY) else FRENZY_DURATION_SEC


## Activa o extiende el Frenesí Dorado (20s base o 30s con Ritmo Dorado) y notifica a la UI.
func trigger_golden_frenzy(duration: float = -1.0) -> void:
	var eff_dur: float = get_frenzy_duration_sec() if duration < 0.0 else duration
	frenzy_remaining = maxf(frenzy_remaining, eff_dur)
	frenzy_changed.emit(frenzy_remaining)


func set_stop_at_one_left(enabled: bool) -> void:
	if stop_at_one_left == enabled:
		return
	stop_at_one_left = enabled
	stop_at_one_left_changed.emit(stop_at_one_left)


func set_painting_info(title: String, artist: String, source: String, painting_id: String = "") -> void:
	if not painting_id.is_empty():
		current_painting_id = painting_id
	current_painting_title = title
	current_painting_artist = artist
	current_painting_source = source
	painting_info_changed.emit(title, artist, source)


func is_painting_solved(painting_id: String) -> bool:
	return solved_paintings.has(painting_id)


func get_solved_painting_count() -> int:
	return solved_paintings.size()


func get_progress_percent() -> float:
	var total_f: float = total_pieces_current.to_float()
	if total_f <= 0.0:
		return 0.0
	return clampf((float(placed_pieces_current) / total_f) * 100.0, 0.0, 100.0)


func report_progress(connected: int, total_links: BigNumber) -> void:
	placed_pieces_current = connected
	total_pieces_current = total_links
	puzzle_progress_changed.emit(connected, total_links)


## Registra un rompecabezas terminado, destraba el hito de 1000 piezas para Prestige,
## guarda los sellos de desafío en la galería y acredita el bono final.
func mark_puzzle_completed() -> BigNumber:
	puzzles_solved += 1
	var tier: Dictionary = get_tier(active_tier_index)
	var pcs: int = int(tier["cols"]) * int(tier["rows"])
	var tier_bn: BigNumber = get_tier_piece_count(active_tier_index)
	if tier_bn.gte(BigNumber.from_float(1000.0)):
		if not has_conquered_1000:
			has_conquered_1000 = true
			prestige_updated.emit()

	if not current_painting_id.is_empty():
		var prev: Dictionary = solved_paintings.get(current_painting_id, {"solve_count": 0, "best_pieces": 0, "masterpiece_seals": 0})
		var best_display: int = maxi(int(prev.get("best_pieces", 0)), pcs if int(tier["mode"]) == PuzzleMode.HANDS_ON else 10000)
		var seals: int = maxi(int(prev.get("masterpiece_seals", 0)), get_intact_vow_count())
		solved_paintings[current_painting_id] = {
			"solve_count": int(prev.get("solve_count", 0)) + 1,
			"best_pieces": best_display,
			"masterpiece_seals": seals,
		}
		gallery_updated.emit(solved_paintings.size())

	var bonus: BigNumber = get_completion_bonus()
	add_credits(bonus)
	puzzle_completed.emit(active_tier_index, bonus)
	check_achievements()
	return bonus


func select_tier(idx: int) -> void:
	current_tier_index = clampi(idx, 0, unlocked_tier_max)
	tier_changed.emit(current_tier_index)
