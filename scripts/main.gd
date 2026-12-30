extends Node3D

## Escena raíz del juego (`Main`): coordina el tablero, la cámara, el salón, los agentes,
## la biblioteca de pinturas, el HUD, la tienda y la galería sin meter lógica de reglas en la UI.

const AUTO_ADVANCE_DELAY_SEC: float = 1.0

@onready var table_camera: TableCamera = $TableCamera
@onready var puzzle_board: PuzzleBoard = $PuzzleBoard
@onready var hall_manager: HallManager = $HallManager
@onready var agent_manager: AgentManager = $AgentManager
@onready var painting_library: PaintingLibrary = $PaintingLibrary
@onready var hud: HUD = $CanvasLayer/HUD
@onready var shop_sidebar: ShopSidebar = $CanvasLayer/ShopSidebar
@onready var gallery_modal: GalleryModal = $CanvasLayer/GalleryModal

var _auto_advance_pending: bool = false
var void_fog: VoidFog


## Inicializa las dependencias en orden, conecta las señales de `GameState`/UI y sincroniza el mundo antes de lanzar el primer cuadro.
func _ready() -> void:
	# Conectamos antes de `load_game()` para no perder los eventos iniciales de reset legado ni ganancias offline al arrancar.
	SaveManager.legacy_save_reset_occurred.connect(func(): hud.show_economy_reset_modal())
	SaveManager.offline_progress_awarded.connect(func(summary: Dictionary): hud.show_offline_progress_modal(summary))

	# Carga la partida guardada si existe (OJO: tiene que ir antes de sincronizar la escena para no pisar el save con valores default).
	if SaveManager.auto_save_enabled:
		SaveManager.load_game()

	puzzle_board.set_camera(table_camera)
	hud.set_camera(table_camera)
	hud.set_catalog_total(painting_library.get_catalog_count())
	gallery_modal.set_library(painting_library)
	agent_manager.setup(puzzle_board)
	hall_manager.setup(painting_library, table_camera)

	void_fog = VoidFog.new()
	void_fog.name = "VoidFog"
	add_child(void_fog)

	# Conectamos las señales entre sistemas y UI; cada módulo dispara eventos sin conocer al resto.
	puzzle_board.connection_made_at.connect(_on_connection_made)
	puzzle_board.box_reference_toggled.connect(func():
		hud.toggle_reference_overlay()
		if hud.tutorial_overlay != null:
			hud.tutorial_overlay.notify_box_or_tray_used()
	)
	puzzle_board.player_dragged_piece.connect(func():
		if hud.tutorial_overlay != null:
			hud.tutorial_overlay.notify_piece_dragged()
	)
	puzzle_board.player_rotated_piece.connect(func():
		if hud.tutorial_overlay != null:
			hud.tutorial_overlay.notify_piece_rotated()
	)
	puzzle_board.player_flipped_piece.connect(func():
		if hud.tutorial_overlay != null:
			hud.tutorial_overlay.notify_piece_flipped()
	)
	puzzle_board.player_dropped_piece_in_plate.connect(func():
		if hud.tutorial_overlay != null:
			hud.tutorial_overlay.notify_box_or_tray_used()
	)
	puzzle_board.human_milestone_ready.connect(func(msg: String):
		hud.set_ticker_message(msg)
		hud.show_human_turn_banner(msg)
	)

	GameState.upgrade_purchased.connect(_on_upgrade_purchased)
	GameState.tier_unlocked.connect(_on_tier_unlocked)
	GameState.puzzle_completed.connect(_on_puzzle_completed)
	GameState.reincarnated.connect(_on_reincarnated)
	GameState.vows_changed.connect(_on_vows_changed)

	hud.request_new_painting.connect(_start_next_painting)
	hud.request_select_tier.connect(_on_request_select_tier)
	hud.request_reset_camera.connect(
		func(): table_camera.reset_view())
	hud.request_shuffle_unsorted.connect(
		func(): puzzle_board.shuffle_unsorted_pieces())
	hud.request_highlight_facedown.connect(
		func(active: bool): puzzle_board.set_highlight_facedown(active))
	hud.request_open_gallery.connect(
		func(): gallery_modal.open_gallery())
	gallery_modal.replay_painting_requested.connect(_on_replay_from_gallery)
	shop_sidebar.request_reset_save.connect(_on_reset_save_requested)

	# Sincroniza el estado visual de la mesa, los agentes, el salón y la tienda con lo que cargó GameState.
	puzzle_board.apply_table_theme()
	puzzle_board.apply_table_size()
	puzzle_board.sync_sorting_plates(
		GameState.get_upgrade_level("sorting_plate"))
	agent_manager.sync_agents()
	hall_manager.sync_hall_tables()
	if void_fog != null:
		void_fog.refresh_fog_state()
	shop_sidebar.refresh_all()
	if hud.tutorial_overlay != null:
		hud.tutorial_overlay.sync_with_game_state()

	# Si el save tenía un cuadro en curso, retomamos ese mismo cuadro en vez de sortear otro distinto al recargar.
	if not GameState.current_painting_id.is_empty():
		var saved_entry: Dictionary = painting_library.get_painting_by_id(GameState.current_painting_id)
		if not saved_entry.is_empty():
			_launch_painting_entry(saved_entry)
			return
	_start_next_painting()


func _start_next_painting() -> void:
	var entry: Dictionary = painting_library.get_next_painting()
	_launch_painting_entry(entry)


func _on_replay_from_gallery(painting_id: String) -> void:
	# Si elegís rejugar un cuadro desde la galería, pausamos la automatización para jugarlo a mano.
	GameState.set_automation_paused(true)
	var entry: Dictionary = painting_library.get_painting_by_id(painting_id)
	_launch_painting_entry(entry)


## Limpia el toast anterior, actualiza la metadata de la obra en `GameState` y dispara la construcción del tablero.
func _launch_painting_entry(entry: Dictionary) -> void:
	_auto_advance_pending = false
	hud.hide_completion_toast()
	hud.hide_human_turn_banner()
	var count_str: String = ""
	if painting_library.get_catalog_count() > 0:
		count_str = " (%d in archive)" % painting_library.get_catalog_count()
	GameState.set_painting_info(
		str(entry["title"]),
		str(entry["artist"]),
		str(entry["source"]) + count_str,
		str(entry.get("id", ""))
	)
	_build_board_for_current_tier(entry["image"])


## Arma el tablero para el tier elegido, resetea los agentes y aplica los votos activos (como `blind_canvas`).
func _build_board_for_current_tier(img: Image) -> void:
	# Importante: reiniciamos votos y agentes ANTES de start_new_puzzle para que nadie quede agarrando una pieza vieja que está por borrarse.
	GameState.active_tier_index = GameState.current_tier_index
	GameState.begin_puzzle_vows()
	var tier: Dictionary = GameState.get_tier(GameState.active_tier_index)
	agent_manager.reset_all_agents_for_new_board()
	puzzle_board.sync_sorting_plates(GameState.get_upgrade_level("sorting_plate"))

	puzzle_board.start_new_puzzle(img, int(tier["cols"]), int(tier["rows"]))
	var attr_parts: Array[String] = []
	if not GameState.current_painting_artist.is_empty():
		attr_parts.append(GameState.current_painting_artist)
	if not GameState.current_painting_source.is_empty():
		attr_parts.append(GameState.current_painting_source)
	hud.set_reference_artwork(
		puzzle_board.current_texture,
		GameState.current_painting_title,
		GameState.get_tier_piece_count_text(GameState.active_tier_index),
		" · ".join(attr_parts)
	)
	if GameState.is_vow_active_and_intact("blind_canvas"):
		hud.hide_reference_overlay()
	hud._refresh_counters()


func _on_vows_changed() -> void:
	if puzzle_board != null and puzzle_board.puzzle_box != null:
		puzzle_board.puzzle_box.set_blind_vow(GameState.is_vow_active_and_intact("blind_canvas"))


func _on_connection_made(world_pos: Vector3, reward: BigNumber, by_player: bool) -> void:
	GameState.record_piece_connection(1)
	# Solo mostramos el popup flotante cuando conecta el jugador; si no, los agentes taparían la pantalla de numeritos.
	if by_player:
		hud.spawn_credit_popup(world_pos, reward, true)


## Sincroniza elementos físicos de la escena cuando sube de nivel una mejora con representación 3D en la mesa.
func _on_upgrade_purchased(upgrade_id: String, new_level: int) -> void:
	if upgrade_id == "sorting_plate":
		puzzle_board.sync_sorting_plates(new_level)
	elif upgrade_id == "auto_cursor" or upgrade_id == "color_sorter" or upgrade_id == "piece_flipper":
		agent_manager.sync_agents()


func _on_tier_unlocked(_new_max_tier: int) -> void:
	# Queda en cola para el próximo puzzle; no cortamos el tablero actual a la mitad (TODO: ver si hace falta avisar acá).
	pass


## Programa el paso automático al siguiente cuadro tras completar el puzzle.
func _on_puzzle_completed(_tier_index: int, _bonus: BigNumber) -> void:
	# Flag de guarda para no apilar timers si la señal llegara a dispararse más de una vez.
	if _auto_advance_pending:
		return
	_auto_advance_pending = true
	var timer := get_tree().create_timer(AUTO_ADVANCE_DELAY_SEC)
	timer.timeout.connect(_on_auto_advance_timeout)


func _on_auto_advance_timeout() -> void:
	if not _auto_advance_pending:
		return
	_start_next_painting()


## Reajusta tamaño de mesa, agentes y salón tras una Reencarnación y arranca un cuadro nuevo.
func _on_reincarnated(_new_count: int, _epiphany_gained: int) -> void:
	# Cancelamos cualquier auto-avance pendiente para que un timer viejo no pise la partida recién reencarnada.
	_auto_advance_pending = false
	puzzle_board.apply_table_size()
	puzzle_board.sync_sorting_plates(GameState.get_upgrade_level("sorting_plate"))
	agent_manager.sync_agents()
	hall_manager.sync_hall_tables()
	table_camera.reset_view()
	table_camera.trigger_rumble(0.45, 0.45)
	_start_next_painting()


## Borra el guardado y devuelve toda la escena, tienda, contadores y cámara a estado inicial de cero.
func _on_reset_save_requested() -> void:
	SaveManager.delete_save()
	GameState.reset_state()
	puzzle_board.apply_table_theme()
	puzzle_board.apply_table_size()
	puzzle_board.sync_sorting_plates(0)
	agent_manager.sync_agents()
	hall_manager.sync_hall_tables()
	if void_fog != null:
		void_fog.refresh_fog_state()
	shop_sidebar.refresh_all()
	hud._refresh_counters()
	hud._refresh_automation_buttons()
	if hud.tutorial_overlay != null:
		hud.tutorial_overlay.sync_with_game_state()
	table_camera.reset_view()
	_start_next_painting()


func _on_request_select_tier(tier_idx: int) -> void:
	# No reconstruimos el tablero en el acto: dejamos el tier elegido para el próximo puzzle.
	GameState.select_tier(tier_idx)
