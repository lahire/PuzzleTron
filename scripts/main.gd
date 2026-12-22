extends Node3D

##Main 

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


func _ready() -> void:
	# Restore save game, if present
	if SaveManager.auto_save_enabled:
		SaveManager.load_game()

	puzzle_board.set_camera(table_camera)
	hud.set_camera(table_camera)
	hud.set_catalog_total(painting_library.get_catalog_count())
	gallery_modal.set_library(painting_library)
	agent_manager.setup(puzzle_board)
	hall_manager.setup(painting_library, table_camera)

	puzzle_board.connection_made_at.connect(_on_connection_made)
	puzzle_board.box_reference_toggled.connect(func(): hud.toggle_reference_overlay())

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

	# Sincroniza el mundo
	puzzle_board.apply_table_theme()
	puzzle_board.apply_table_size()
	puzzle_board.sync_sorting_plates(
		GameState.get_upgrade_level("sorting_plate"))
	agent_manager.sync_agents()
	hall_manager.sync_hall_tables()
	shop_sidebar.refresh_all()

	_start_next_painting()


func _start_next_painting() -> void:
	var entry: Dictionary = painting_library.get_next_painting()
	_launch_painting_entry(entry)


func _on_replay_from_gallery(painting_id: String) -> void:
	# Si haces replay de un puzzle desde la galería asumir modo manual
	GameState.set_automation_paused(true)
	var entry: Dictionary = painting_library.get_painting_by_id(painting_id)
	_launch_painting_entry(entry)


func _launch_painting_entry(entry: Dictionary) -> void:
	_auto_advance_pending = false
	hud.hide_completion_toast()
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


func _build_board_for_current_tier(img: Image) -> void:
	# Renderiza el puzzle en la mesa
	GameState.active_tier_index = GameState.current_tier_index
	GameState.begin_puzzle_vows()
	var tier: Dictionary = GameState.get_tier(GameState.active_tier_index)
	agent_manager.reset_all_agents_for_new_board()
	puzzle_board.sync_sorting_plates(GameState.get_upgrade_level("sorting_plate"))

	puzzle_board.start_new_puzzle(img, int(tier["cols"]), int(tier["rows"]))
	hud.set_reference_artwork(
		puzzle_board.current_texture,
		GameState.current_painting_title,
		GameState.get_tier_piece_count_text(GameState.active_tier_index)
	)
	if GameState.is_vow_active_and_intact("blind_canvas"):
		hud.hide_reference_overlay()
	hud._refresh_counters()


func _on_vows_changed() -> void:
	if puzzle_board != null and puzzle_board.puzzle_box != null:
		puzzle_board.puzzle_box.set_blind_vow(GameState.is_vow_active_and_intact("blind_canvas"))


func _on_connection_made(world_pos: Vector3, reward: BigNumber, by_player: bool) -> void:
	# Solo muestra popups cuando hay iteracción humana
	if by_player:
		hud.spawn_credit_popup(world_pos, reward, true)


func _on_upgrade_purchased(upgrade_id: String, new_level: int) -> void:
	if upgrade_id == "sorting_plate":
		puzzle_board.sync_sorting_plates(new_level)
	elif upgrade_id == "auto_cursor" or upgrade_id == "color_sorter" or upgrade_id == "piece_flipper":
		agent_manager.sync_agents()


func _on_tier_unlocked(_new_max_tier: int) -> void:
	# Queue para el proximo puzzle TODO: necesario?
	pass


func _on_puzzle_completed(_tier_index: int, _bonus: BigNumber) -> void:
	if _auto_advance_pending:
		return
	_auto_advance_pending = true
	var timer := get_tree().create_timer(AUTO_ADVANCE_DELAY_SEC)
	timer.timeout.connect(_on_auto_advance_timeout)


func _on_auto_advance_timeout() -> void:
	if not _auto_advance_pending:
		return
	_start_next_painting()


func _on_reincarnated(_new_count: int, _epiphany_gained: int) -> void:
	_auto_advance_pending = false
	puzzle_board.apply_table_size()
	puzzle_board.sync_sorting_plates(GameState.get_upgrade_level("sorting_plate"))
	agent_manager.sync_agents()
	hall_manager.sync_hall_tables()
	table_camera.reset_view()
	_start_next_painting()


func _on_reset_save_requested() -> void:
	SaveManager.delete_save()
	GameState.reset_state()
	puzzle_board.apply_table_theme()
	puzzle_board.apply_table_size()
	puzzle_board.sync_sorting_plates(0)
	agent_manager.sync_agents()
	hall_manager.sync_hall_tables()
	shop_sidebar.refresh_all()
	hud._refresh_counters()
	hud._refresh_automation_buttons()
	table_camera.reset_view()
	_start_next_painting()


func _on_request_select_tier(tier_idx: int) -> void:
	# Esperamos el proximo puzzle
	GameState.select_tier(tier_idx)
