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

enum PuzzleMode {
	HANDS_ON,    # Juego manual
	SWARM_MACRO, # Cookie Cliker
}

# --- Economy  ---
var credits: BigNumber = BigNumber.zero()
var lifetime_credits: BigNumber = BigNumber.zero()
var shop_unlocked: bool = false
var puzzles_solved: int = 0
var active_tier_index: int = 0   # Tier del puzzle
var current_tier_index: int = 0  # Tier del próximo puzzle
var unlocked_tier_max: int = 0
var time_scale: float = 1.0
var automation_paused: bool = false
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

# --- el Meta persiste entre resets ---
var solved_paintings: Dictionary = {} # painting_id -> { "solve_count": int, "best_pieces": int }
var has_conquered_1000: bool = false
var reincarnation_count: int = 0
var epiphany: int = 0
var total_epiphany_earned: int = 0
var prestige_skills: Dictionary = {} # skill_id -> int level

var owned_table_themes: Dictionary = {"cultist_teal": true}
var active_table_theme: String = "cultist_teal"
var owned_helper_palettes: Dictionary = {"spectral": true}
var active_helper_palette: String = "spectral"

## Progression curve. Act I (50 -> 1,000) + Act II Multiverso (10K -> 1e20)
const TIERS: Array[Dictionary] = [
	{
		"name": "Niños 50",
		"cols": 10,
		"rows": 5,
		"piece_count": 50.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 1.0,
		"unlock_cost": 0.0,
		"unlock_exp": 0,
	},
	{
		"name": "Jóvenes 100",
		"cols": 10,
		"rows": 10,
		"piece_count": 100.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 1.8,
		"unlock_cost": 600.0,
		"unlock_exp": 0,
	},
	{
		"name": "Basic 300",
		"cols": 20,
		"rows": 15,
		"piece_count": 300.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 3.8,
		"unlock_cost": 4500.0,
		"unlock_exp": 0,
	},
	{
		"name": "Principiante 500",
		"cols": 25,
		"rows": 20,
		"piece_count": 500.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 8.0,
		"unlock_cost": 35000.0,
		"unlock_exp": 0,
	},
	{
		"name": "Avanzado 750",
		"cols": 30,
		"rows": 25,
		"piece_count": 750.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 18.0,
		"unlock_cost": 250000.0,
		"unlock_exp": 0,
	},
	{
		"name": "Experto 1000",
		"cols": 40,
		"rows": 25,
		"piece_count": 1000.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 45.0,
		"unlock_cost": 2000000.0,
		"unlock_exp": 0,
	},
	# --- Act II: Multiverso ---

	{
		"name": "Super 10K",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 4,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 180.0,
		"unlock_cost": 1.2,
		"unlock_exp": 7,
	},
	{
		"name": "ONE MILLON DO, digo piezas 1M",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 6,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 1600.0,
		"unlock_cost": 4.0,
		"unlock_exp": 8,
	},
	{
		"name": "Numeros con e principiante 1e12",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 12,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 60000.0,
		"unlock_cost": 1.0,
		"unlock_exp": 11,
	},
	{
		"name": "Uno por diez a la veinte 1e20",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 20,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 1.0e7,
		"unlock_cost": 1.0,
		"unlock_exp": 15,
	},
]

const UPGRADE_DEFS: Dictionary = {
	"auto_cursor": {
		"title": "Mano Fantasma",
		"desc": "Una mano fantasma moviendo piezas",
		"base_cost": 10.0,
		"growth": 1.48,
		"max_level": 10000,
		"accent": Color(0.263, 0.778, 0.784, 1.0),
		"void_only": false,
	},
	"color_sorter": {
		"title": "Ojo fantasma",
		"desc": "Un ojo que intenta ordenar las piezas por color",
		"base_cost": 15.0,
		"growth": 1.55,
		"max_level": 12,
		"accent": Color(0.76, 0.44, 0.78),
		"void_only": false,
	},
	"piece_flipper": {
		"title": "Saltador",
		"desc": "Da vuelta piezas",
		"base_cost": 20.0,
		"growth": 1.48,
		"max_level": 12,
		"accent": Color(0.95, 0.72, 0.26),
		"void_only": false,
	},
	"sorting_plate": {
		"title": "Plato",
		"desc": "Un plato para colocar piezas. Piezas en el plato le dan a las mano fantasma +25% accuracy & +35% speed.",
		"base_cost": 25.0,
		"growth": 1.68,
		"max_level": 6,
		"accent": Color(0.84, 0.68, 0.34),
		"void_only": false,
	},
	"cursor_precision": {
		"title": "Mano Firme",
		"desc": "+6% mas precisión para las mano fantasma",
		"base_cost": 30.0,
		"growth": 1.58,
		"max_level": 10,
		"accent": Color(0.42, 0.68, 0.92),
		"void_only": false,
	},
	"cursor_agility": {
		"title": "Muñeca Firme",
		"desc": "+22% Más velocidad.",
		"base_cost": 35.0,
		"growth": 1.55,
		"max_level": 15,
		"accent": Color(0.92, 0.56, 0.34),
		"void_only": false,
	},
	"art_appraisal": {
		"title": "Billetera Fantasma",
		"desc": "Más plata por cada puzzle completado",
		"base_cost": 50.0,
		"growth": 1.82,
		"max_level": 35,
		"accent": Color(0.94, 0.80, 0.36),
		"void_only": false,
	},
	# --- Upgrades visibles despues del second reset ---
	"void_table": {
		"title": "Una mesa",
		"desc": "Agrega una mesa fantasma en el universo para resolver otros puzzles. Genera créditos pasivamente",
		"base_cost": 2500.0,
		"growth": 1.62,
		"max_level": 50,
		"accent": Color(0.78, 0.62, 0.34),
		"void_only": true,
	},
	"void_conductor": {
		"title": "Patronaje",
		"desc": "Aumenta la generación de créditos generados por las mesas fantasma.",
		"base_cost": 12000.0,
		"growth": 1.85,
		"max_level": 30,
		"accent": Color(0.42, 0.80, 0.82),
		"void_only": true,
	},
	"dimensional_stack": {
		"title": "Una...¿mesa?",
		"desc": "Rompe reglas de la física y agrega mesas en lugares imposibles. Ya no hay universo que contenga las piezas. Hay que colocar todo en su lugar",
		"base_cost": 100000.0,
		"growth": 2.40,
		"max_level": 24,
		"accent": Color(0.86, 0.56, 0.94),
		"void_only": true,
	},
}

#Array para el menú
const UPGRADE_ORDER: Array[String] = [
	"auto_cursor",
	"color_sorter",
	"piece_flipper",
	"sorting_plate",
	"cursor_precision",
	"cursor_agility",
	"art_appraisal",
	"void_table",
	"void_conductor",
	"dimensional_stack",
]

## Researchs
const RESEARCH_DEFS: Dictionary = {
	"border_intuition": {
		"title": "Detección de bordes",
		"desc": "Las manos fantasma pueden reconocer bordes",
		"cost": 40.0,
		"duration": 15.0,
		"requires": [],
	},
	"table_ext_1": {
		"title": "Mesa grande",
		"desc": "Hacemos la mesa mas grande",
		"cost": 90.0,
		"duration": 20.0,
		"requires": [],
	},
	"color_clustering": {
		"title": "Clustering de colores",
		"desc": "Los ojos fantasma pueden ordenar clusters por colores.",
		"cost": 140.0,
		"duration": 25.0,
		"requires": ["border_intuition"],
	},
	"precision_sorting": {
		"title": "Mejora en sorting",
		"desc": "Mejor forma de ordernar (y priorizar bordes) (+25% sorter speed, +5% plate accuracy).",
		"cost": 320.0,
		"duration": 30.0,
		"requires": ["color_clustering"],
	},
	"batch_flipping": {
		"title": "Dar vuelta en masa",
		"desc": "Se dan vuelta piezas de a varias",
		"cost": 550.0,
		"duration": 35.0,
		"requires": [],
	},
	"shape_silhouettes": {
		"title": "Ver formas",
		"desc": "La matrix te revela como separar patrones en las piezas (se ordenan mas rapido)",
		"cost": 850.0,
		"duration": 42.0,
		"requires": ["color_clustering"],
	},
	"table_ext_2": {
		"title": "Tablón",
		"desc": "Ya no entrás en una mesita. Welcome to the big leagues",
		"cost": 1500.0,
		"duration": 48.0,
		"requires": ["table_ext_1"],
	},
	"multi_link_synergy": {
		"title": "Acuero entre privados",
		"desc": "Cuando juntás multiples piezas al mismo tiempo, conseguís más fondos",
		"cost": 2000.0,
		"duration": 50.0,
		"requires": ["shape_silhouettes"],
	},
	"overclocked_blink": {
		"title": "<telerports behind you>",
		"desc": "Más velocidad para la automatización. Ni idea que tan rapido puede ir.",
		"cost": 3500.0,
		"duration": 58.0,
		"requires": ["shape_silhouettes"],
	},
}

const RESEARCH_ORDER: Array[String] = [
	"border_intuition",
	"table_ext_1",
	"color_clustering",
	"precision_sorting",
	"batch_flipping",
	"shape_silhouettes",
	"table_ext_2",
	"multi_link_synergy",
	"overclocked_blink",
]

## Mejoras de prestigio
const SKILL_DEFS: Dictionary = {
	"starting_entourage": {
		"title": "Quickstart",
		"desc": "Arrancar la partida con cosas",
		"base_cost": 2,
		"growth": 2.0,
		"max_level": 3,
	},
	"upright_unbox": {
		"title": "Directo de fábrica",
		"desc": "Reduce la cantidad de piezas boca abajo",
		"base_cost": 2,
		"growth": 2.0,
		"max_level": 4,
	},
	"gallery_mastery": {
		"title": "galería de arte",
		"desc": "+10% más plata por cuadro",
		"base_cost": 3,
		"growth": 2.0,
		"max_level": 5,
	},
	"scholarly_focus": {
		"title": "CONICET",
		"desc": "Mas velocidad de investigación",
		"base_cost": 2,
		"growth": 2.0,
		"max_level": 4,
	},
	"retained_plates": {
		"title": "Roba tapper",
		"desc": "arracanr el juego con trays",
		"base_cost": 3,
		"growth": 2.0,
		"max_level": 3,
	},
	"void_blueprints": {
		"title": "Sacarle plata al infinito",
		"desc": "Las mesas del multiverso generan mas plata",
		"base_cost": 4,
		"growth": 2.2,
		"max_level": 5,
	},
}

const SKILL_ORDER: Array[String] = [
	"starting_entourage",
	"upright_unbox",
	"gallery_mastery",
	"scholarly_focus",
	"retained_plates",
	"void_blueprints",
]

#Desafíos
const VOW_DEFS: Dictionary = {
	"blind_canvas": {
		"title": "Sin referencia",
		"desc": "No hay referencia ni imagen. Buena suerte",
		"credit_bonus": 0.50,
	},
	"pure_hand": {
		"title": "Homo Ludens",
		"desc": "Derrota el concepto de automatización y hace que hagas todo vos mismo. El multiverso sigue generando pasivamnte",
		"credit_bonus": 0.75,
	},
	"shadow_spread": {
		"title": "dado vuelta estas vos",
		"desc": "Todas las piezas aparecen boca abajo",
		"credit_bonus": 0.40,
	},
}

const VOW_ORDER: Array[String] = [
	"blind_canvas",
	"pure_hand",
	"shadow_spread",
]

## Cosmetics
const TABLE_THEMES: Dictionary = {
	"cultist_teal": {
		"title": "Lorem Impsum",
		"cost": 0.0,
		"center": Color(0.085, 0.165, 0.175),
		"edge": Color(0.025, 0.052, 0.062),
		"trim": Color(0.32, 0.27, 0.18),
	},
	"crimson_velvet": {
		"title": "dolor sit amet",
		"cost": 250.0,
		"center": Color(0.24, 0.065, 0.085),
		"edge": Color(0.08, 0.020, 0.030),
		"trim": Color(0.56, 0.44, 0.22),
	},
	"emerald_baize": {
		"title": "consectetur adipiscing elit",
		"cost": 400.0,
		"center": Color(0.065, 0.21, 0.125),
		"edge": Color(0.020, 0.075, 0.045),
		"trim": Color(0.48, 0.39, 0.20),
	},
	"midnight_obsidian": {
		"title": "Mauris lacinia sapien",
		"cost": 750.0,
		"center": Color(0.075, 0.085, 0.135),
		"edge": Color(0.022, 0.025, 0.045),
		"trim": Color(0.38, 0.46, 0.62),
	},
	"royal_amethyst": {
		"title": "Royal Amethyst",
		"cost": 1200.0,
		"center": Color(0.165, 0.085, 0.225),
		"edge": Color(0.055, 0.025, 0.085),
		"trim": Color(0.62, 0.50, 0.30),
	},
	"warm_walnut": {
		"title": "consectetur massa venenatis auctor",
		"cost": 2000.0,
		"center": Color(0.195, 0.135, 0.092),
		"edge": Color(0.072, 0.048, 0.032),
		"trim": Color(0.68, 0.56, 0.30),
	},
	"coso_loco": {
		"title": "DEBUG Coso LOco",
		"cost": 200.0,
		"center": Color(0.563, 0.153, 0.379, 1.0),
		"edge": Color(1.0, 1.0, 1.0, 1.0),
		"trim": Color(0.325, 0.632, 0.455, 1.0),
	},
}

const TABLE_THEME_ORDER: Array[String] = [
	"cultist_teal",
	"crimson_velvet",
	"emerald_baize",
	"midnight_obsidian",
	"royal_amethyst",
	"warm_walnut",
	"coso_loco",
]

const HELPER_PALETTES: Dictionary = {
	"spectral": {
		"title": "Vestibulum vel dui",
		"cost": 0.0,
		"tint": Color(1.0, 1.0, 1.0),
		"override": false,
	},
	"gilded": {
		"title": "Gilded Brass",
		"cost": 300.0,
		"tint": Color(0.98, 0.82, 0.36),
		"override": true,
	},
}

const HELPER_PALETTE_ORDER: Array[String] = [
	"spectral",
	"gilded",
]


func _ready() -> void:
	_reset_cps_buckets()
	reset_state()


func _process(delta: float) -> void:
	_sim_clock += delta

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
		if finished_id == "table_ext_1" or finished_id == "table_ext_2":
			table_size_changed.emit(get_table_size_tier())
	else:
		research_progress_changed.emit(active_research_id, active_research_elapsed, dur)


func reset_state() -> void:
	credits = BigNumber.zero()
	lifetime_credits = BigNumber.zero()
	shop_unlocked = false
	puzzles_solved = 0
	active_tier_index = 0
	current_tier_index = 0
	unlocked_tier_max = 0
	time_scale = 1.0
	automation_paused = false
	stop_at_one_left = false
	placed_pieces_current = 0
	current_painting_id = ""
	solved_paintings.clear()
	selected_vows.clear()
	active_puzzle_vows.clear()
	_reset_cps_buckets()

	completed_research.clear()
	active_research_id = ""
	active_research_elapsed = 0.0

	has_conquered_1000 = false
	reincarnation_count = 0
	epiphany = 0
	total_epiphany_earned = 0
	prestige_skills.clear()
	for sid in SKILL_DEFS.keys():
		prestige_skills[sid] = 0

	owned_table_themes = {"cultist_teal": true}
	active_table_theme = "cultist_teal"
	owned_helper_palettes = {"spectral": true}
	active_helper_palette = "spectral"

	for id in UPGRADE_DEFS.keys():
		upgrade_levels[id] = 0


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
	return true


# --- El Shop ---

func get_upgrade_level(id: String) -> int:
	return int(upgrade_levels.get(id, 0))


func get_upgrade_cost(id: String) -> BigNumber:
	var def: Dictionary = UPGRADE_DEFS[id]
	var lvl: int = get_upgrade_level(id)
	var base: BigNumber = BigNumber.from_float(float(def["base_cost"]))
	var growth: BigNumber = BigNumber.from_float(float(def["growth"])).pow_int(lvl)
	var cost: BigNumber = base.mul(growth)
	if id == "void_table":
		var discount: float = pow(0.85, float(get_skill_level("void_blueprints")))
		cost = cost.mul_float(discount)
	return cost.floor_bn()


func is_upgrade_visible(id: String) -> bool:
	var def: Dictionary = UPGRADE_DEFS.get(id, {})
	if bool(def.get("void_only", false)) and not is_void_era_unlocked():
		return false
	return true


func is_upgrade_maxed(id: String) -> bool:
	var def: Dictionary = UPGRADE_DEFS[id]
	var max_lvl: int = int(def.get("max_level", 999))
	return get_upgrade_level(id) >= max_lvl


func can_afford(id: String) -> bool:
	if not is_upgrade_visible(id) or is_upgrade_maxed(id):
		return false
	return credits.gte(get_upgrade_cost(id))


func buy_upgrade(id: String) -> bool:
	if not UPGRADE_DEFS.has(id) or not can_afford(id):
		return false
	var cost: BigNumber = get_upgrade_cost(id)
	credits = credits.sub(cost)
	if credits.lt(BigNumber.zero()):
		credits = BigNumber.zero()
	upgrade_levels[id] = get_upgrade_level(id) + 1
	credits_changed.emit(credits)
	upgrade_purchased.emit(id, upgrade_levels[id])
	if id == "void_table" or id == "void_conductor" or id == "dimensional_stack":
		void_tables_changed.emit()
	return true


# --- CONICET ---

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


func can_start_research(id: String) -> bool:
	if not active_research_id.is_empty():
		return false
	if has_research(id) or not is_research_unlocked(id):
		return false
	var cost := BigNumber.from_float(float(RESEARCH_DEFS[id]["cost"]))
	return credits.gte(cost)


func start_research(id: String) -> bool:
	if not can_start_research(id):
		return false
	var cost := BigNumber.from_float(float(RESEARCH_DEFS[id]["cost"]))
	credits = credits.sub(cost)
	if credits.lt(BigNumber.zero()):
		credits = BigNumber.zero()
	active_research_id = id
	active_research_elapsed = 0.0
	credits_changed.emit(credits)
	research_started.emit(id)
	return true


func get_research_speed_multiplier() -> float:
	return 1.0 + 0.5 * float(get_skill_level("scholarly_focus"))


func get_active_research_duration() -> float:
	if active_research_id.is_empty() or not RESEARCH_DEFS.has(active_research_id):
		return 1.0
	return float(RESEARCH_DEFS[active_research_id]["duration"]) / get_research_speed_multiplier()


func get_table_size_tier() -> int:
	if has_research("table_ext_2"):
		return 2
	if has_research("table_ext_1"):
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

func can_reincarnate() -> bool:
	return has_conquered_1000 and get_pending_epiphany() > 0


func get_pending_epiphany() -> int:
	if not has_conquered_1000:
		return 0
	var log_cr: float = 0.0
	if not lifetime_credits.is_zero():
		log_cr = float(lifetime_credits.exponent) + log(maxf(absf(lifetime_credits.mantissa), 1.0)) / log(10.0)
	var base_ep: float = maxf(4.0, pow(maxf(0.0, log_cr - 3.5), 1.75))
	var gallery_mult: float = 1.0 + 0.15 * float(solved_paintings.size()) + 0.25 * float(get_masterpiece_seal_count())
	var raw_total: int = int(floor(base_ep * gallery_mult))
	return maxi(raw_total, 5)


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
	prestige_skills[id] = get_skill_level(id) + 1
	prestige_updated.emit()
	credits_changed.emit(credits)
	void_tables_changed.emit()
	return true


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
	completed_research.clear()
	active_research_id = ""
	active_research_elapsed = 0.0

	for id in UPGRADE_DEFS.keys():
		upgrade_levels[id] = 0

	# Aplica buffs permanentes de arranque si existen
	var ent_lvl: int = get_skill_level("starting_entourage")
	if ent_lvl >= 1:
		upgrade_levels["auto_cursor"] = 1
	if ent_lvl >= 2:
		upgrade_levels["color_sorter"] = 1
	if ent_lvl >= 3:
		upgrade_levels["piece_flipper"] = 1
	upgrade_levels["sorting_plate"] = get_skill_level("retained_plates")
	shop_unlocked = true

	reincarnated.emit(reincarnation_count, gained)
	prestige_updated.emit()
	table_size_changed.emit(get_table_size_tier())
	void_tables_changed.emit()
	credits_changed.emit(credits)
	tier_changed.emit(0)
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


func begin_puzzle_vows() -> void:
	active_puzzle_vows = selected_vows.duplicate()
	if active_puzzle_vows.has("pure_hand"):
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
	if is_vow_active_and_intact("shadow_spread"):
		return 1.0
	var lvl: int = get_skill_level("upright_unbox")
	match lvl:
		0: return 0.50 #lo normal
		1: return 0.35
		2: return 0.20
		3: return 0.10
		_: return 0.0 #quizas podria cambiar esto para que AL menos haya algo


func get_gallery_credit_multiplier() -> float:
	# Bonus credits por resolver cosas
	var per_painting: float = 0.02 + 0.10 * float(get_skill_level("gallery_mastery"))
	return 1.0 + per_painting * float(solved_paintings.size())


func get_piece_credit_value() -> BigNumber:
	var tier: Dictionary = get_tier(active_tier_index)
	var base_val: float = 5.0 * float(tier["reward_mult"])
	var appraisal_mult: BigNumber = BigNumber.from_float(1.45).pow_int(get_upgrade_level("art_appraisal"))
	var gallery_mult: float = get_gallery_credit_multiplier()
	var prestige_mult: float = 1.0 + 0.50 * float(reincarnation_count)
	return BigNumber.from_float(base_val * gallery_mult * prestige_mult).mul(appraisal_mult).floor_bn()


func get_completion_bonus() -> BigNumber:
	var tier: Dictionary = get_tier(active_tier_index)
	var piece_val: BigNumber = get_piece_credit_value()
	var count_approx: float = float(int(tier["cols"]) * int(tier["rows"]))
	if int(tier["mode"]) == PuzzleMode.SWARM_MACRO:
		count_approx *= 4.0
	var vow_mult: float = get_active_vow_credit_multiplier()
	return piece_val.mul_float(count_approx * 0.5 * vow_mult).floor_bn()


## Accuracy de la mano fantasma
func get_cursor_base_accuracy() -> float:
	var acc: float = 0.22
	if has_research("border_intuition"):
		acc += 0.10
	if has_research("color_clustering"):
		acc += 0.08
	if has_research("shape_silhouettes"):
		acc += 0.12
	acc += 0.06 * float(get_upgrade_level("cursor_precision"))
	return clampf(acc, 0.15, 0.98)


func get_cursor_plate_accuracy_bonus() -> float:
	return 0.30 if has_research("precision_sorting") else 0.25


func get_agent_speed_multiplier() -> float:
	var spd: float = pow(1.22, float(get_upgrade_level("cursor_agility")))
	if has_research("overclocked_blink"):
		spd *= 1.5
	return spd


func get_sorter_speed_multiplier() -> float:
	var mult: float = get_agent_speed_multiplier()
	if has_research("color_clustering"):
		mult *= 1.25
	if has_research("precision_sorting"):
		mult *= 1.25
	return mult


func get_flipper_batch_size() -> int:
	return 3 if has_research("batch_flipping") else 1


func get_island_merge_bonus_rate() -> float:
	return 0.30 if has_research("multi_link_synergy") else 0.15


func is_teleport_mode_active() -> bool:
	var total_agents: int = (
		get_upgrade_level("auto_cursor")
		+ get_upgrade_level("color_sorter")
		+ get_upgrade_level("piece_flipper")
	)
	return get_upgrade_level("cursor_agility") >= 4 or total_agents >= 10


func get_visible_hall_table_count() -> int:
	# muestra hasta 8 mesas alrededor de la mesa principal
	return mini(get_upgrade_level("void_table"), 8)


func get_visible_void_table_count() -> int:
	return get_visible_hall_table_count()


func get_virtual_hall_table_count() -> BigNumber:
	var owned: int = get_upgrade_level("void_table")
	if owned <= 0:
		return BigNumber.zero()
	var stack_mult: BigNumber = BigNumber.from_float(10.0).pow_int(get_upgrade_level("dimensional_stack"))
	return BigNumber.from_float(float(owned)).mul(stack_mult)


func get_virtual_void_table_count() -> BigNumber:
	return get_virtual_hall_table_count()


## Dame la plata
func get_hall_credits_per_sec() -> BigNumber:
	var v_tables: BigNumber = get_virtual_hall_table_count()
	if v_tables.is_zero():
		return BigNumber.zero()
	var gallery_factor: float = float(maxi(solved_paintings.size(), 1))
	var base_cr_per_table: float = 12.0 * (1.0 + 0.15 * gallery_factor) * (1.0 + 0.50 * float(reincarnation_count))
	var appraisal_mult: BigNumber = BigNumber.from_float(1.45).pow_int(get_upgrade_level("art_appraisal"))
	var cond_mult: BigNumber = BigNumber.from_float(2.2).pow_int(get_upgrade_level("void_conductor"))
	var bp_mult: BigNumber = BigNumber.from_float(2.5).pow_int(get_skill_level("void_blueprints"))
	return v_tables.mul_float(base_cr_per_table).mul(appraisal_mult).mul(cond_mult).mul(bp_mult)


func _reset_cps_buckets() -> void:
	_cps_buckets.resize(CPS_WINDOW_SECS)
	_cps_bucket_times.resize(CPS_WINDOW_SECS)
	for i in range(CPS_WINDOW_SECS):
		_cps_buckets[i] = BigNumber.zero()
		_cps_bucket_times[i] = -1


## Calcula credits por segundo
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
	var hall_rate: BigNumber = get_hall_credits_per_sec().mul_float(maxf(time_scale, 0.0))
	return auto_rate.add(hall_rate)


# --- Mutators ---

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


func set_time_scale(scale_val: float) -> void:
	time_scale = clampf(scale_val, 0.0, 4.0)
	time_scale_changed.emit(time_scale)


func set_automation_paused(paused: bool) -> void:
	if automation_paused == paused:
		return
	automation_paused = paused
	if not paused and active_puzzle_vows.has("pure_hand"):
		# evitar manipular desafíos
		active_puzzle_vows.erase("pure_hand")
		vows_changed.emit()
	automation_paused_changed.emit(automation_paused)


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
	return bonus


func select_tier(idx: int) -> void:
	current_tier_index = clampi(idx, 0, unlocked_tier_max)
	tier_changed.emit(current_tier_index)
