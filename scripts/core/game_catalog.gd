class_name GameCatalog
extends RefCounted

## Catálogo central de datos del juego (tiers, mejoras, investigaciones, prestigio,
## desafíos y cosméticos).
##
## La idea de tener todo acá es que el juego lee estas definiciones de forma dinámica:
## si agregás una mejora nueva a `UPGRADE_DEFS` y la sumás a `UPGRADE_ORDER`, una
## investigación a `RESEARCH_DEFS`/`RESEARCH_ORDER` o un tema a `TABLE_THEMES` y
## `TABLE_THEME_ORDER`, la tienda, el guardado y la interfaz se actualizan solos sin
## tener que tocar código por todos lados.

enum PuzzleMode {
	HANDS_ON,    # Juego manual sobre la mesa principal
	SWARM_MACRO, # Escala masiva / modo macro
}


## Identificadores tipados de mejoras de la tienda (usar estas constantes en lugar de strings sueltos).
class UpgradeId:
	const AUTO_CURSOR: String = "auto_cursor"
	const COLOR_SORTER: String = "color_sorter"
	const PIECE_FLIPPER: String = "piece_flipper"
	const SORTING_PLATE: String = "sorting_plate"
	const CURSOR_PRECISION: String = "cursor_precision"
	const CURSOR_AGILITY: String = "cursor_agility"
	const ART_APPRAISAL: String = "art_appraisal"
	const APP_BENCH: String = "app_bench"
	const CURATOR_LOUPE: String = "curator_loupe"
	const HALL_TABLE: String = "void_table"
	const NIGHT_SHIFT: String = "night_shift"
	const GUILD_PATRONAGE: String = "void_conductor"
	const GRAND_CHAPTERS: String = "dimensional_stack"


## Identificadores tipados del árbol de investigación.
class ResearchId:
	const BORDER_INTUITION: String = "border_intuition"
	const COLOR_CLUSTERING: String = "color_clustering"
	const SHAPE_SILHOUETTES: String = "shape_silhouettes"
	const PRECISION_SORTING: String = "precision_sorting"
	const TABLE_EXT_1: String = "table_ext_1"
	const TABLE_EXT_2: String = "table_ext_2"
	const BATCH_FLIPPING: String = "batch_flipping"
	const MULTI_LINK_SYNERGY: String = "multi_link_synergy"
	const OVERCLOCKED_BLINK: String = "overclocked_blink"
	const FRENZY_MASTERY: String = "frenzy_mastery"
	const GALLERY_CURATION: String = "gallery_curation"
	const CHRONO_ARCHIVE: String = "chrono_archive"
	const HYPER_SYNERGY: String = "hyper_synergy"


## Identificadores tipados de habilidades permanentes de Prestige.
class SkillId:
	const STARTING_ENTOURAGE: String = "starting_entourage"
	const RETAINED_PLATES: String = "retained_plates"
	const UPRIGHT_UNBOX: String = "upright_unbox"
	const SCHOLARLY_FOCUS: String = "scholarly_focus"
	const GALLERY_MASTERY: String = "gallery_mastery"
	const HALL_ARCHITECTURE: String = "void_blueprints"
	const OFFLINE_VAULT: String = "offline_vault"
	const ASCENDED_MOMENTUM: String = "ascended_momentum"


## Identificadores tipados de reglas de desafío opcionales.
class VowId:
	const BLIND_CANVAS: String = "blind_canvas"
	const PURE_HAND: String = "pure_hand"
	const SHADOW_SPREAD: String = "shadow_spread"


## Identificadores tipados de temas visuales para el paño de la mesa.
class ThemeId:
	const CULTIST_TEAL: String = "cultist_teal"
	const CRIMSON_VELVET: String = "crimson_velvet"
	const EMERALD_BAIZE: String = "emerald_baize"
	const MIDNIGHT_OBSIDIAN: String = "midnight_obsidian"
	const ROYAL_AMETHYST: String = "royal_amethyst"
	const WARM_WALNUT: String = "warm_walnut"
	const OBSIDIAN_GOLD: String = "obsidian_gold"
	const COSO_LOCO: String = "coso_loco"


## Identificadores tipados de paletas visuales para los asistentes de la mesa.
class PaletteId:
	const SPECTRAL: String = "spectral"
	const GILDED: String = "gilded"
	const ASTRAL_CYAN: String = "astral_cyan"
	const EMBER_GOLD: String = "ember_gold"


## Identificadores tipados de logros (estilo Cookie Clicker).
class AchievementId:
	const FIRST_CLICK: String = "first_click"
	const PIECES_100: String = "pieces_100"
	const PIECES_1000: String = "pieces_1000"
	const FIRST_PUZZLE: String = "first_puzzle"
	const PUZZLES_5: String = "puzzles_5"
	const PUZZLES_20: String = "puzzles_20"
	const FIRST_HELPER: String = "first_helper"
	const HANDS_10: String = "hands_10"
	const HANDS_50: String = "hands_50"
	const BLINK_ONLINE: String = "blink_online"
	const FIRST_UPGRADE: String = "first_upgrade"
	const ALL_UPGRADES: String = "all_upgrades"
	const FIRST_CHALLENGE: String = "first_challenge"
	const CREDITS_1M: String = "credits_1m"
	const FIRST_ASCEND: String = "first_ascend"
	const ASCEND_3: String = "ascend_3"
	const HALL_OWNER: String = "hall_owner"
	const COSMIC_OPUS: String = "cosmic_opus"
	const PAINTINGS_250: String = "paintings_250"
	const PAINTINGS_500: String = "paintings_500"
	const OFFLINE_RETURN: String = "offline_return"
	const ASCEND_10: String = "ascend_10"
	const TIER_2500: String = "tier_2500"


## Curva de progresión maratón (Economy 2.0): Acto I (50 -> 1,000) y Acto II (2.5K -> 1e20, 14 tiers en total).
const TIERS: Array[Dictionary] = [
	{
		"name": "Mini 50",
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
		"name": "Sobremesa 100",
		"cols": 10,
		"rows": 10,
		"piece_count": 100.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 1.6,
		"unlock_cost": 2500.0,
		"unlock_exp": 0,
	},
	{
		"name": "XL-Grip 300",
		"cols": 20,
		"rows": 15,
		"piece_count": 300.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 3.2,
		"unlock_cost": 35000.0,
		"unlock_exp": 0,
	},
	{
		"name": "Finde 500",
		"cols": 25,
		"rows": 20,
		"piece_count": 500.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 6.8,
		"unlock_cost": 450000.0,
		"unlock_exp": 0,
	},
	{
		"name": "Club 750",
		"cols": 30,
		"rows": 25,
		"piece_count": 750.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 15.0,
		"unlock_cost": 6000000.0,
		"unlock_exp": 0,
	},
	{
		"name": "Clásico 1000",
		"cols": 40,
		"rows": 25,
		"piece_count": 1000.0,
		"piece_exp": 0,
		"mode": PuzzleMode.HANDS_ON,
		"reward_mult": 35.0,
		"unlock_cost": 85000000.0,
		"unlock_exp": 0,
	},
	# --- Act II: Escala macro tras el primer Ascenso (8 tiers progresivos) ---
	{
		"name": "Doble 2.5K",
		"cols": 10,
		"rows": 10,
		"piece_count": 2.5,
		"piece_exp": 3,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 110.0,
		"unlock_cost": 1.5,
		"unlock_exp": 9,
	},
	{
		"name": "Panorámico 10K",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 4,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 420.0,
		"unlock_cost": 4.0,
		"unlock_exp": 10,
	},
	{
		"name": "Mural 100K",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 5,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 1800.0,
		"unlock_cost": 2.5,
		"unlock_exp": 12,
	},
	{
		"name": "Galpón 1M",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 6,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 9000.0,
		"unlock_cost": 3.0,
		"unlock_exp": 14,
	},
	{
		"name": "Ciudad 1B",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 9,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 65000.0,
		"unlock_cost": 5.0,
		"unlock_exp": 16,
	},
	{
		"name": "Planeta 1T",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 12,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 5.0e5,
		"unlock_cost": 1.0,
		"unlock_exp": 19,
	},
	{
		"name": "Galaxia 1e16",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 16,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 4.5e6,
		"unlock_cost": 2.5,
		"unlock_exp": 21,
	},
	{
		"name": "Universo 1e20",
		"cols": 10,
		"rows": 10,
		"piece_count": 1.0,
		"piece_exp": 20,
		"mode": PuzzleMode.SWARM_MACRO,
		"reward_mult": 5.0e7,
		"unlock_cost": 1.0,
		"unlock_exp": 24,
	},
]


## Definiciones de mejoras de la tienda.
## Para sumar una mejora nueva, agregá su clave en `UpgradeId`, definila acá y sumala a `UPGRADE_ORDER`:
## la UI de la tienda, los costos y el sistema de guardado la toman automáticamente.
const UPGRADE_DEFS: Dictionary = {
	UpgradeId.AUTO_CURSOR: {
		"title": "Mano Fantasma",
		"desc": "Una mano automática que agarra y conecta piezas por vos. Sin límite de compra.",
		"base_cost": 15.0,
		"growth": 1.58,
		"max_level": 0,
		"accent": Color(0.263, 0.778, 0.784, 1.0),
		"void_only": false,
	},
	UpgradeId.COLOR_SORTER: {
		"title": "Ojo Fantasma",
		"desc": "Un asistente que agrupa y ordena las piezas sueltas por color.",
		"base_cost": 25.0,
		"growth": 1.64,
		"max_level": 0,
		"accent": Color(0.76, 0.44, 0.78),
		"void_only": false,
	},
	UpgradeId.PIECE_FLIPPER: {
		"title": "Saltador",
		"desc": "Da vuelta automáticamente las piezas que salen boca abajo.",
		"base_cost": 35.0,
		"growth": 1.58,
		"max_level": 0,
		"accent": Color(0.95, 0.72, 0.26),
		"void_only": false,
	},
	UpgradeId.SORTING_PLATE: {
		"title": "Plato",
		"desc": "Bandeja para organizar piezas. Acelera a las manos automáticas cuando toman piezas de tus platos.",
		"base_cost": 60.0,
		"growth": 2.15,
		"max_level": 6,
		"accent": Color(0.84, 0.68, 0.34),
		"void_only": false,
	},
	UpgradeId.CURSOR_PRECISION: {
		"title": "Mano Firme",
		"desc": "Tus manos automáticas se equivocan menos y encastran más seguido.",
		"base_cost": 80.0,
		"growth": 1.85,
		"max_level": 10,
		"accent": Color(0.42, 0.68, 0.92),
		"void_only": false,
	},
	UpgradeId.CURSOR_AGILITY: {
		"title": "Muñeca Firme",
		"desc": "+14% de velocidad para todos los asistentes (escalado suave desde Nv. 15). En Nv. 6 activa el modo Blink.",
		"base_cost": 120.0,
		"growth": 1.95,
		"max_level": 0,
		"accent": Color(0.92, 0.56, 0.34),
		"void_only": false,
	},
	UpgradeId.ART_APPRAISAL: {
		"title": "Billetera Fantasma",
		"desc": "Multiplica x1.25 por nivel los créditos que ganás por cada pieza y cada rompecabezas completado.",
		"base_cost": 200.0,
		"growth": 2.25,
		"max_level": 0,
		"accent": Color(0.94, 0.80, 0.36),
		"void_only": false,
	},
	UpgradeId.APP_BENCH: {
		"title": "Mesa de Aprendiz",
		"desc": "Una mesa auxiliar de prácticas que genera créditos pasivos por segundo (y alimenta tu progreso offline).",
		"base_cost": 1500.0,
		"growth": 1.72,
		"max_level": 0,
		"accent": Color(0.56, 0.84, 0.46),
		"void_only": false,
	},
	UpgradeId.CURATOR_LOUPE: {
		"title": "Lupa de Curador",
		"desc": "+0.5x al multiplicador del Frenesí Dorado y +15% al bono de completar cuadros por nivel.",
		"base_cost": 25000.0,
		"growth": 2.35,
		"max_level": 10,
		"accent": Color(0.98, 0.72, 0.28),
		"void_only": false,
	},
	# --- Mejoras de Puzzle Hall (visibles después del primer Ascenso) ---
	UpgradeId.HALL_TABLE: {
		"title": "Mesa del Salón",
		"desc": "Agrega una mesa adicional en tu salón para armar otros cuadros en paralelo y generar créditos pasivamente.",
		"base_cost": 100000.0,
		"growth": 1.82,
		"max_level": 0,
		"accent": Color(0.78, 0.62, 0.34),
		"void_only": true,
	},
	UpgradeId.NIGHT_SHIFT: {
		"title": "Turno Nocturno",
		"desc": "+8% de eficiencia en el progreso offline por nivel (hasta 100% de tu ingreso pasivo en vivo).",
		"base_cost": 50000.0,
		"growth": 2.40,
		"max_level": 10,
		"accent": Color(0.46, 0.56, 0.94),
		"void_only": true,
	},
	UpgradeId.GUILD_PATRONAGE: {
		"title": "Mecenazgo del Gremio",
		"desc": "Multiplica x1.65 por nivel los créditos pasivos que generan todas tus mesas del Salón.",
		"base_cost": 1500000.0,
		"growth": 2.15,
		"max_level": 0,
		"accent": Color(0.42, 0.80, 0.82),
		"void_only": true,
	},
	UpgradeId.GRAND_CHAPTERS: {
		"title": "Salas en Serie",
		"desc": "Multiplica x3 la cantidad efectiva de mesas en tu Salón para escalar el ingreso pasivo sin desbordarse.",
		"base_cost": 50000000.0,
		"growth": 3.10,
		"max_level": 0,
		"accent": Color(0.86, 0.56, 0.94),
		"void_only": true,
	},
}

## Orden de aparición de las mejoras en el menú de tienda.
const UPGRADE_ORDER: Array[String] = [
	UpgradeId.AUTO_CURSOR,
	UpgradeId.COLOR_SORTER,
	UpgradeId.PIECE_FLIPPER,
	UpgradeId.SORTING_PLATE,
	UpgradeId.CURSOR_PRECISION,
	UpgradeId.CURSOR_AGILITY,
	UpgradeId.ART_APPRAISAL,
	UpgradeId.APP_BENCH,
	UpgradeId.CURATOR_LOUPE,
	UpgradeId.HALL_TABLE,
	UpgradeId.NIGHT_SHIFT,
	UpgradeId.GUILD_PATRONAGE,
	UpgradeId.GRAND_CHAPTERS,
]


## Definiciones del árbol de investigación (desbloqueo instantáneo con costo escalonado Economy 2.0).
## Sumar una entrada acá y en `RESEARCH_ORDER` la integra automáticamente en el panel,
## sus requisitos previos y el guardado en JSON.
const RESEARCH_DEFS: Dictionary = {
	ResearchId.BORDER_INTUITION: {
		"title": "Detección de bordes",
		"desc": "Las manos fantasma pueden reconocer bordes",
		"cost": 150.0,
		"duration": 15.0,
		"requires": [],
	},
	ResearchId.TABLE_EXT_1: {
		"title": "Mesa grande",
		"desc": "Hacemos la mesa mas grande",
		"cost": 650.0,
		"duration": 20.0,
		"requires": [],
	},
	ResearchId.COLOR_CLUSTERING: {
		"title": "Clustering de colores",
		"desc": "Los ojos fantasma pueden ordenar clusters por colores.",
		"cost": 2200.0,
		"duration": 25.0,
		"requires": [ResearchId.BORDER_INTUITION],
	},
	ResearchId.PRECISION_SORTING: {
		"title": "Mejora en sorting",
		"desc": "Los ojos fantasma ordenan más rápido y priorizan bordes.",
		"cost": 9000.0,
		"duration": 30.0,
		"requires": [ResearchId.COLOR_CLUSTERING],
	},
	ResearchId.BATCH_FLIPPING: {
		"title": "Dar vuelta en masa",
		"desc": "Se dan vuelta piezas de a varias",
		"cost": 28000.0,
		"duration": 35.0,
		"requires": [],
	},
	ResearchId.SHAPE_SILHOUETTES: {
		"title": "Ver formas",
		"desc": "La matrix te revela como separar patrones en las piezas (se ordenan mas rapido)",
		"cost": 85000.0,
		"duration": 42.0,
		"requires": [ResearchId.COLOR_CLUSTERING],
	},
	ResearchId.FRENZY_MASTERY: {
		"title": "Ritmo Dorado",
		"desc": "Extiende la duración del Frenesí Dorado de 20s a 30s.",
		"cost": 250000.0,
		"duration": 45.0,
		"requires": [],
	},
	ResearchId.TABLE_EXT_2: {
		"title": "Tablón",
		"desc": "Ya no entrás en una mesita. Welcome to the big leagues",
		"cost": 750000.0,
		"duration": 48.0,
		"requires": [ResearchId.TABLE_EXT_1],
	},
	ResearchId.GALLERY_CURATION: {
		"title": "Curaduría Fina",
		"desc": "Duplica el bono de créditos por cada cuadro distinto completado en tu galería.",
		"cost": 2500000.0,
		"duration": 50.0,
		"requires": [],
	},
	ResearchId.MULTI_LINK_SYNERGY: {
		"title": "Acuerdo entre privados",
		"desc": "Cuando juntás multiples piezas al mismo tiempo, conseguís más fondos",
		"cost": 4500000.0,
		"duration": 50.0,
		"requires": [ResearchId.SHAPE_SILHOUETTES],
	},
	ResearchId.OVERCLOCKED_BLINK: {
		"title": "<teleports behind you>",
		"desc": "Más velocidad para la automatización. Ni idea que tan rapido puede ir.",
		"cost": 12000000.0,
		"duration": 58.0,
		"requires": [ResearchId.SHAPE_SILHOUETTES],
	},
	ResearchId.CHRONO_ARCHIVE: {
		"title": "Archivo Nocturno",
		"desc": "Amplía en +4 horas el límite máximo de progreso offline tanto en Acto I como en Acto II.",
		"cost": 25000000.0,
		"duration": 60.0,
		"requires": [],
	},
	ResearchId.HYPER_SYNERGY: {
		"title": "Sinergia Cósmica",
		"desc": "Cada Mesa del Salón suma +12% al valor en créditos de las piezas de la mesa principal (hasta 100 mesas).",
		"cost": 5.0e11,
		"duration": 90.0,
		"requires": [ResearchId.MULTI_LINK_SYNERGY],
	},
}

## Orden de las investigaciones en la pestaña de I+D.
const RESEARCH_ORDER: Array[String] = [
	ResearchId.BORDER_INTUITION,
	ResearchId.TABLE_EXT_1,
	ResearchId.COLOR_CLUSTERING,
	ResearchId.PRECISION_SORTING,
	ResearchId.BATCH_FLIPPING,
	ResearchId.SHAPE_SILHOUETTES,
	ResearchId.FRENZY_MASTERY,
	ResearchId.TABLE_EXT_2,
	ResearchId.GALLERY_CURATION,
	ResearchId.MULTI_LINK_SYNERGY,
	ResearchId.OVERCLOCKED_BLINK,
	ResearchId.CHRONO_ARCHIVE,
	ResearchId.HYPER_SYNERGY,
]


## Habilidades permanentes de Prestige (se conservan tras cada reinicio).
const SKILL_DEFS: Dictionary = {
	SkillId.STARTING_ENTOURAGE: {
		"title": "Inicio Asistido",
		"desc": "Para tu próximo Ascenso: arrancás con ayudantes gratis (Lv1: Mano, Lv2: Ojo, Lv3: Saltador). Si ahora no tenés ese ayudante, también te lo entrega al instante.",
		"base_cost": 2,
		"growth": 2.0,
		"max_level": 3,
	},
	SkillId.UPRIGHT_UNBOX: {
		"title": "Directo de fábrica",
		"desc": "Reduce permanentemente la cantidad de piezas que aparecen boca abajo al abrir un rompecabezas.",
		"base_cost": 2,
		"growth": 2.0,
		"max_level": 4,
	},
	SkillId.GALLERY_MASTERY: {
		"title": "Galería de arte",
		"desc": "+10% más de créditos por cada cuadro distinto completado en tu galería.",
		"base_cost": 3,
		"growth": 2.0,
		"max_level": 5,
	},
	SkillId.SCHOLARLY_FOCUS: {
		"title": "Beca de Mejoras",
		"desc": "Abarata todas las mejoras instantáneas de técnicas (-15% de costo por nivel).",
		"base_cost": 2,
		"growth": 2.0,
		"max_level": 4,
	},
	SkillId.RETAINED_PLATES: {
		"title": "Platos Heredados",
		"desc": "Para tu próximo Ascenso: empezás con platos de clasificación ya colocados en la mesa.",
		"base_cost": 3,
		"growth": 2.0,
		"max_level": 3,
	},
	SkillId.HALL_ARCHITECTURE: {
		"title": "Planos del Atelier",
		"desc": "Abarata las mesas del Atelier (-15% por nivel) y multiplica x2.5 su ingreso pasivo.",
		"base_cost": 4,
		"growth": 2.2,
		"max_level": 5,
	},
	SkillId.OFFLINE_VAULT: {
		"title": "Bóveda del Sueño",
		"desc": "Suma +4 horas al tope de progreso offline por nivel (de 8h hasta 32h) y +5% de eficiencia offline.",
		"base_cost": 3,
		"growth": 2.0,
		"max_level": 6,
	},
	SkillId.ASCENDED_MOMENTUM: {
		"title": "Impulso de Ascenso",
		"desc": "+20% velocidad de asistentes por nivel y x2 créditos en los primeros 4 tamaños (Mini 50 -> Finde 500) tras cada Ascenso.",
		"base_cost": 4,
		"growth": 2.2,
		"max_level": 5,
	},
}

## Orden de aparición en el árbol de Prestige.
const SKILL_ORDER: Array[String] = [
	SkillId.STARTING_ENTOURAGE,
	SkillId.UPRIGHT_UNBOX,
	SkillId.GALLERY_MASTERY,
	SkillId.SCHOLARLY_FOCUS,
	SkillId.RETAINED_PLATES,
	SkillId.HALL_ARCHITECTURE,
	SkillId.OFFLINE_VAULT,
	SkillId.ASCENDED_MOMENTUM,
]


## Reglas de desafío opcionales para multiplicar recompensas y sellar cuadros en la galería.
const VOW_DEFS: Dictionary = {
	VowId.BLIND_CANVAS: {
		"title": "Sin Referencia",
		"desc": "Regla de desafío: oculta la imagen de referencia de la caja y la vista previa.",
		"credit_bonus": 0.50,
	},
	VowId.PURE_HAND: {
		"title": "A Mano Pura",
		"desc": "Regla de desafío: armás la mesa principal sin ayuda automática (las mesas del Atelier siguen generando pasivamente).",
		"credit_bonus": 0.75,
	},
	VowId.SHADOW_SPREAD: {
		"title": "Piezas Boca Abajo",
		"desc": "Regla de desafío: todas las piezas del rompecabezas aparecen boca abajo desde el inicio.",
		"credit_bonus": 0.40,
	},
}

## Orden de las reglas de desafío en la interfaz.
const VOW_ORDER: Array[String] = [
	VowId.BLIND_CANVAS,
	VowId.PURE_HAND,
	VowId.SHADOW_SPREAD,
]


## Temas permanentes para el paño de la mesa.
## Si agregás un tema nuevo a `TABLE_THEMES` y a `TABLE_THEME_ORDER`, aparece solo en
## la pestaña de estilos, aplica su shader al tablero 3D y se guarda automáticamente.
const TABLE_THEMES: Dictionary = {
	ThemeId.CULTIST_TEAL: {
		"title": "Teal Clásico",
		"cost": 0.0,
		"center": Color(0.085, 0.165, 0.175),
		"edge": Color(0.025, 0.052, 0.062),
		"trim": Color(0.32, 0.27, 0.18),
	},
	ThemeId.CRIMSON_VELVET: {
		"title": "Terciopelo Carmesí",
		"cost": 250.0,
		"center": Color(0.24, 0.065, 0.085),
		"edge": Color(0.08, 0.020, 0.030),
		"trim": Color(0.56, 0.44, 0.22),
	},
	ThemeId.EMERALD_BAIZE: {
		"title": "Paño Esmeralda",
		"cost": 400.0,
		"center": Color(0.065, 0.21, 0.125),
		"edge": Color(0.020, 0.075, 0.045),
		"trim": Color(0.48, 0.39, 0.20),
	},
	ThemeId.MIDNIGHT_OBSIDIAN: {
		"title": "Obsidiana Nocturna",
		"cost": 750.0,
		"center": Color(0.075, 0.085, 0.135),
		"edge": Color(0.022, 0.025, 0.045),
		"trim": Color(0.38, 0.46, 0.62),
	},
	ThemeId.ROYAL_AMETHYST: {
		"title": "Amatista Real",
		"cost": 1200.0,
		"center": Color(0.165, 0.085, 0.225),
		"edge": Color(0.055, 0.025, 0.085),
		"trim": Color(0.62, 0.50, 0.30),
	},
	ThemeId.WARM_WALNUT: {
		"title": "Nogal Cálido",
		"cost": 2000.0,
		"center": Color(0.195, 0.135, 0.092),
		"edge": Color(0.072, 0.048, 0.032),
		"trim": Color(0.68, 0.56, 0.30),
	},
	ThemeId.OBSIDIAN_GOLD: {
		"title": "Obsidiana y Oro",
		"cost": 3500.0,
		"center": Color(0.065, 0.065, 0.082),
		"edge": Color(0.018, 0.018, 0.024),
		"trim": Color(0.78, 0.62, 0.24),
	},
	ThemeId.COSO_LOCO: {
		"title": "DEBUG Coso Loco",
		"cost": 200.0,
		"center": Color(0.563, 0.153, 0.379, 1.0),
		"edge": Color(1.0, 1.0, 1.0, 1.0),
		"trim": Color(0.325, 0.632, 0.455, 1.0),
	},
}

## Orden de los temas de mesa en la tienda de estilos.
const TABLE_THEME_ORDER: Array[String] = [
	ThemeId.CULTIST_TEAL,
	ThemeId.CRIMSON_VELVET,
	ThemeId.EMERALD_BAIZE,
	ThemeId.MIDNIGHT_OBSIDIAN,
	ThemeId.ROYAL_AMETHYST,
	ThemeId.WARM_WALNUT,
	ThemeId.OBSIDIAN_GOLD,
	ThemeId.COSO_LOCO,
]


## Paletas cosméticas para el aura de las manos y asistentes.
## Agregar una paleta acá y en `HELPER_PALETTE_ORDER` la habilita en todo el juego sin código extra.
const HELPER_PALETTES: Dictionary = {
	PaletteId.SPECTRAL: {
		"title": "Espectral (Original)",
		"cost": 0.0,
		"tint": Color(1.0, 1.0, 1.0),
		"override": false,
	},
	PaletteId.GILDED: {
		"title": "Bronce Dorado",
		"cost": 300.0,
		"tint": Color(0.98, 0.82, 0.36),
		"override": true,
	},
	PaletteId.ASTRAL_CYAN: {
		"title": "Cian Astral",
		"cost": 650.0,
		"tint": Color(0.28, 0.88, 0.96),
		"override": true,
	},
	PaletteId.EMBER_GOLD: {
		"title": "Ámbar Ígneo",
		"cost": 1200.0,
		"tint": Color(0.98, 0.56, 0.22),
		"override": true,
	},
}

## Orden de las paletas de asistentes en la tienda de estilos.
const HELPER_PALETTE_ORDER: Array[String] = [
	PaletteId.SPECTRAL,
	PaletteId.GILDED,
	PaletteId.ASTRAL_CYAN,
	PaletteId.EMBER_GOLD,
]


## Catálogo de logros (estilo Cookie Clicker): cada logro desbloqueado otorga un pequeño buff pasivo global permanente
## (+3% Créditos por pieza y +1.5% velocidad de asistentes) que persiste entre Ascensos.
const ACHIEVEMENT_DEFS: Dictionary = {
	AchievementId.FIRST_CLICK: {
		"title": "First Snap",
		"desc": "Connect your very first pair of puzzle pieces.",
		"quote": "Every masterpiece starts with two cardboard tabs.",
		"badge": "1+",
	},
	AchievementId.PIECES_100: {
		"title": "Getting the Hang of It",
		"desc": "Connect 100 total puzzle pieces.",
		"quote": "Your neck already hurts a little.",
		"badge": "100",
	},
	AchievementId.PIECES_1000: {
		"title": "Cardboard Sommelier",
		"desc": "Connect 1,000 total puzzle pieces.",
		"quote": "You can smell a corner piece from across the room.",
		"badge": "1K",
	},
	AchievementId.FIRST_PUZZLE: {
		"title": "Framed & Hung",
		"desc": "Complete your first painting.",
		"quote": "Time to glue it? No, sweep it off and open another box.",
		"badge": "I",
	},
	AchievementId.PUZZLES_5: {
		"title": "Gallery Regular",
		"desc": "Complete 5 paintings.",
		"quote": "Your living room table is no longer for dinner.",
		"badge": "V",
	},
	AchievementId.PUZZLES_20: {
		"title": "Museum Curator",
		"desc": "Complete 20 paintings.",
		"quote": "Wikimedia Commons just sent you a thank-you card.",
		"badge": "XX",
	},
	AchievementId.FIRST_HELPER: {
		"title": "Lend a Hand",
		"desc": "Hire your first Mano Fantasma.",
		"quote": "Slightly clumsy, completely tireless.",
		"badge": "H1",
	},
	AchievementId.HANDS_10: {
		"title": "Helping Swarm",
		"desc": "Own 10 Mano Fantasmas at once.",
		"quote": "Too many cooks? Not on a jigsaw table.",
		"badge": "H10",
	},
	AchievementId.HANDS_50: {
		"title": "Infinite Fingers",
		"desc": "Own 50 Mano Fantasmas at once.",
		"quote": "The table hums with spectral efficiency.",
		"badge": "H50",
	},
	AchievementId.BLINK_ONLINE: {
		"title": "Nothing Personnel",
		"desc": "Activate Blink teleport mode (Muñeca Firme Lv. 6).",
		"quote": "Walking across felt is so last century.",
		"badge": "BLK",
	},
	AchievementId.FIRST_UPGRADE: {
		"title": "Sharp Technique",
		"desc": "Unlock your first milestone upgrade.",
		"quote": "Work smarter, snap faster.",
		"badge": "UP",
	},
	AchievementId.ALL_UPGRADES: {
		"title": "Grandmaster Technique",
		"desc": "Unlock every milestone upgrade in a single run.",
		"quote": "You see the Matrix of interlocking tabs.",
		"badge": "MAX",
	},
	AchievementId.FIRST_CHALLENGE: {
		"title": "Show-Off",
		"desc": "Finish a painting with at least one Challenge active.",
		"quote": "No box cover? No problem.",
		"badge": "★",
	},
	AchievementId.CREDITS_1M: {
		"title": "Cardboard Millionaire",
		"desc": "Earn 1M total Credits in a single run.",
		"quote": "Turns out public-domain art pays very well.",
		"badge": "$1M",
	},
	AchievementId.FIRST_ASCEND: {
		"title": "Welcome to the Puzzleverse",
		"desc": "Ascend for the first time.",
		"quote": "Everything is a puzzle if you zoom out far enough.",
		"badge": "ASC",
	},
	AchievementId.ASCEND_3: {
		"title": "Serial Ascender",
		"desc": "Ascend 3 times.",
		"quote": "The void below the table is starting to look cozy.",
		"badge": "A3",
	},
	AchievementId.HALL_OWNER: {
		"title": "Table Tycoon",
		"desc": "Own 5 Hall Tables at once.",
		"quote": "A whole warehouse of parallel masterpieces.",
		"badge": "H5",
	},
	AchievementId.COSMIC_OPUS: {
		"title": "1e20 Pieces Later",
		"desc": "Unlock the Universo 1e20 edition.",
		"quote": "Humanly impossible, mathematically inevitable.",
		"badge": "e20",
	},
	AchievementId.PAINTINGS_250: {
		"title": "Grand Gallery",
		"desc": "Complete 250 distinct paintings in your Gallery.",
		"quote": "You might need a second wing for the museum.",
		"badge": "250",
	},
	AchievementId.PAINTINGS_500: {
		"title": "Curator of Ages",
		"desc": "Complete 500 distinct paintings in your Gallery.",
		"quote": "Art history bows before your sorting trays.",
		"badge": "500",
	},
	AchievementId.OFFLINE_RETURN: {
		"title": "While You Slept",
		"desc": "Collect offline progress credits after returning to the table.",
		"quote": "The helpers never punch out.",
		"badge": "ZZZ",
	},
	AchievementId.ASCEND_10: {
		"title": "Puzzleverse Veteran",
		"desc": "Ascend 10 times.",
		"quote": "Cardboard transcends spacetime.",
		"badge": "A10",
	},
	AchievementId.TIER_2500: {
		"title": "Macro Architect",
		"desc": "Unlock the Doble 2.5K grand-scale edition.",
		"quote": "Welcome to Act II — now the real marathon begins.",
		"badge": "2.5K",
	},
}

const ACHIEVEMENT_ORDER: Array[String] = [
	AchievementId.FIRST_CLICK,
	AchievementId.PIECES_100,
	AchievementId.PIECES_1000,
	AchievementId.FIRST_PUZZLE,
	AchievementId.PUZZLES_5,
	AchievementId.PUZZLES_20,
	AchievementId.PAINTINGS_250,
	AchievementId.PAINTINGS_500,
	AchievementId.FIRST_HELPER,
	AchievementId.HANDS_10,
	AchievementId.HANDS_50,
	AchievementId.BLINK_ONLINE,
	AchievementId.FIRST_UPGRADE,
	AchievementId.ALL_UPGRADES,
	AchievementId.FIRST_CHALLENGE,
	AchievementId.OFFLINE_RETURN,
	AchievementId.CREDITS_1M,
	AchievementId.FIRST_ASCEND,
	AchievementId.ASCEND_3,
	AchievementId.ASCEND_10,
	AchievementId.HALL_OWNER,
	AchievementId.TIER_2500,
	AchievementId.COSMIC_OPUS,
]


## Frases ambientales de 1 línea para el ticker superior del HUD (centralizadas acá para traducirlas fácil).
const TICKER_LINES_EARLY: Array[String] = [
	"You dump 50 cardboard pieces onto the felt. Half of them are upside down.",
	"You swear you just saw that sky piece a second ago.",
	"Corner pieces first. Civilization has rules.",
	"The empty box base makes a surprisingly decent sorting tray.",
]

const TICKER_LINES_MID: Array[String] = [
	"Your helpers are starting to argue over corner pieces...",
	"Mano Fantasma #4 has discovered the joy of sorting by vibes.",
	"Wikimedia Commons just sent you a thank-you card.",
	"Your dining table is permanently repurposed for fine art.",
	"Blink mode engaged. Walking across felt is so last century.",
]

const TICKER_LINES_COSMIC: Array[String] = [
	"The void beneath the table hums with interlocking cardboard tabs.",
	"Scientists confirm: everything is a jigsaw puzzle if you zoom out far enough.",
	"Parallel tables in the Puzzleverse report record-breaking snap velocity.",
	"1e20 pieces later, someone finally found the last edge piece.",
]
