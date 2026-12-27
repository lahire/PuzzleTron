## Overlay interactivo de tutorial para el primer puzzle.
## Muestra tarjetas no bloqueantes paso a paso que reaccionan a acciones reales del jugador
## en el tablero (arrastrar, rotar, dar vuelta, usar la caja/bandeja y desbloquear la tienda).
## Se construye 100% por código para integrarse con la estética de mesa del HUD sin escenas rígidas.
class_name TutorialOverlay
extends Control

enum Step {
	DRAG_PIECE = 0,
	ROTATE_PIECE = 1,
	FLIP_PIECE = 2,
	BOX_AND_TRAY = 3,
	WAITING_FOR_SHOP = 4,
	AUTOMATION_OPEN = 5,
	WAITING_FOR_HELPER = 6,
	PLAY_MODES = 7,
	DONE = 8,
}

const STEP_COPY: Dictionary = {
	Step.DRAG_PIECE: {
		"title": "Step 1/4 — Pick Up a Piece",
		"body": "Click and drag any puzzle piece across the felt table to move it. Connect matching pieces anywhere on the table!",
		"next_label": "",
	},
	Step.ROTATE_PIECE: {
		"title": "Step 2/4 — Rotate Pieces",
		"body": "Hover over or drag any piece and press R to rotate it 45° (you can also use Q, E, or the scroll wheel while dragging).",
		"next_label": "",
	},
	Step.FLIP_PIECE: {
		"title": "Step 3/4 — Flip Face-Down Pieces",
		"body": "Double-click 3 dark face-down pieces to flip them over. Hold Tab (or click 'Highlight Back' below) to spot them.",
		"next_label": "",
	},
	Step.BOX_AND_TRAY: {
		"title": "Step 4/4 — Box Lid & Sorting Tray",
		"body": "The empty box base below the cover is a sorting tray for loose pieces — not the puzzle board! Drop pieces there to organize them, or double-click the box cover to inspect the full painting.",
		"next_label": "Next",
	},
	Step.AUTOMATION_OPEN: {
		"title": "The Path of Automation",
		"body": "You've earned enough Credits to open the Shop! Hire your first helper (like a Mano Fantasma) to unlock Play Modes.",
		"next_label": "Got it",
	},
	Step.PLAY_MODES: {
		"title": "Play Modes — Control Your Helpers",
		"body": "Use the Auto | Hybrid | Manual buttons in the bottom bar anytime:\n• Auto (Default): Helpers solve everything automatically.\n• Hybrid: Helpers build the puzzle and leave the glowing gold final piece (or finished sections on 300+ puzzles) for you — snap it for 10× Credits + 20s of 4× Frenzy!\n• Manual: Pause helpers and solve completely by hand.",
		"next_label": "End",
	},
}

const FLIPS_REQUIRED: int = 3

var current_step: int = Step.DONE
var _flips_done: int = 0
var _play_mode_tried: bool = false

var _card: PanelContainer
var _title_lbl: Label
var _body_lbl: Label
var _progress_lbl: Label
var _next_btn: Button
var _skip_btn: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_card()
	GameState.shop_unlocked_changed.connect(_on_shop_unlocked_changed)
	GameState.upgrade_purchased.connect(_on_upgrade_purchased)
	GameState.play_mode_changed.connect(_on_play_mode_changed)
	sync_with_game_state()


## Construye la tarjeta flotante anclada arriba a la izquierda (debajo de la barra de créditos)
## para no tapar el centro de la mesa ni los controles inferiores.
func _build_card() -> void:
	_card = PanelContainer.new()
	_card.anchor_left = 0.0
	_card.anchor_right = 0.0
	_card.anchor_top = 0.0
	_card.anchor_bottom = 0.0
	_card.offset_left = 18.0
	_card.offset_top = 74.0
	_card.offset_right = 358.0
	_card.offset_bottom = 74.0
	# Fijamos el ancho mínimo en el panel y en el Label con autowrap para que Godot no calcule una altura gigante de 1 palabra por línea.
	_card.custom_minimum_size = Vector2(340.0, 0.0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP

	_card.add_theme_stylebox_override("panel", UiTheme.make_panel_style("panel_wood_frame.png", 12.0, 14.0))
	add_child(_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_card.add_child(vbox)

	_title_lbl = Label.new()
	_title_lbl.add_theme_font_size_override("font_size", 15)
	_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.84, 0.42))
	vbox.add_child(_title_lbl)

	_body_lbl = Label.new()
	_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body_lbl.custom_minimum_size = Vector2(312.0, 0.0)
	_body_lbl.add_theme_font_size_override("font_size", 13)
	_body_lbl.add_theme_color_override("font_color", Color(0.88, 0.92, 0.93))
	vbox.add_child(_body_lbl)

	_progress_lbl = Label.new()
	_progress_lbl.visible = false
	_progress_lbl.add_theme_font_size_override("font_size", 13)
	_progress_lbl.add_theme_color_override("font_color", Color(0.56, 0.92, 0.80))
	vbox.add_child(_progress_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	vbox.add_child(btn_row)

	_skip_btn = Button.new()
	_skip_btn.text = "Skip Tutorial"
	_skip_btn.focus_mode = Control.FOCUS_NONE
	_style_btn(_skip_btn, Color(0.14, 0.17, 0.20), Color(0.55, 0.58, 0.60))
	_skip_btn.pressed.connect(skip_tutorial)
	btn_row.add_child(_skip_btn)

	_next_btn = Button.new()
	_next_btn.text = "Next"
	_next_btn.focus_mode = Control.FOCUS_NONE
	_style_btn(_next_btn, Color(0.18, 0.40, 0.34), Color(0.86, 0.70, 0.30))
	_next_btn.pressed.connect(_on_next_pressed)
	btn_row.add_child(_next_btn)


func _style_btn(btn: Button, bg: Color, border: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	btn.add_theme_stylebox_override("normal", sb)
	var hover := sb.duplicate()
	hover.bg_color = bg.lightened(0.14)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_font_size_override("font_size", 12)
	btn.add_theme_color_override("font_color", Color(0.95, 0.96, 0.96))


## Sincroniza el tutorial con `GameState.tutorial_completed` (útil al iniciar partida nueva o tras Reset Save).
func sync_with_game_state() -> void:
	_flips_done = 0
	_play_mode_tried = false
	if GameState.tutorial_completed:
		_set_step(Step.DONE)
	elif _has_any_helper():
		_set_step(Step.PLAY_MODES)
	elif GameState.shop_unlocked:
		_set_step(Step.AUTOMATION_OPEN)
	else:
		_set_step(Step.DRAG_PIECE)


## Devuelve true cuando el jugador ya compró al menos un asistente que habilita el selector de modos del dock.
func _has_any_helper() -> bool:
	return (
		GameState.get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR)
		+ GameState.get_upgrade_level(GameCatalog.UpgradeId.COLOR_SORTER)
		+ GameState.get_upgrade_level(GameCatalog.UpgradeId.PIECE_FLIPPER)
		+ GameState.get_upgrade_level(GameCatalog.UpgradeId.HALL_TABLE)
	) > 0


## Avisa que el jugador arrastró una pieza en la mesa.
func notify_piece_dragged() -> void:
	if current_step == Step.DRAG_PIECE:
		_set_step(Step.ROTATE_PIECE)


## Avisa que el jugador rotó una pieza (R, Q/E o ruedita).
func notify_piece_rotated() -> void:
	if current_step == Step.ROTATE_PIECE:
		_set_step(Step.FLIP_PIECE)


## Avisa que el jugador dio vuelta una pieza con doble click; requiere `FLIPS_REQUIRED` piezas para avanzar.
func notify_piece_flipped() -> void:
	if current_step != Step.FLIP_PIECE:
		return
	_flips_done += 1
	if _flips_done >= FLIPS_REQUIRED:
		_set_step(Step.BOX_AND_TRAY)
	else:
		_refresh_progress_label()


## Avisa que el jugador usó la base de la caja como bandeja o inspeccionó la tapa de referencia.
func notify_box_or_tray_used() -> void:
	if current_step == Step.BOX_AND_TRAY:
		_advance_past_box_step()


func _on_shop_unlocked_changed(unlocked: bool) -> void:
	if not unlocked or GameState.tutorial_completed:
		return
	if current_step == Step.WAITING_FOR_SHOP:
		if _has_any_helper():
			_set_step(Step.PLAY_MODES)
		else:
			_set_step(Step.AUTOMATION_OPEN)


## Al contratar el primer asistente, aparece el selector de modos en el dock y mostramos la tarjeta que los explica.
func _on_upgrade_purchased(_upgrade_id: String, _new_level: int) -> void:
	if GameState.tutorial_completed or not _has_any_helper():
		return
	if current_step in [Step.WAITING_FOR_HELPER, Step.AUTOMATION_OPEN, Step.WAITING_FOR_SHOP]:
		_set_step(Step.PLAY_MODES)


## Confirma visualmente cuando el jugador prueba cambiar entre Manual, Hybrid y Full Idle.
func _on_play_mode_changed(_new_mode: int) -> void:
	if current_step != Step.PLAY_MODES:
		return
	_play_mode_tried = true
	_refresh_progress_label()


func _on_next_pressed() -> void:
	if current_step == Step.BOX_AND_TRAY:
		_advance_past_box_step()
	elif current_step == Step.AUTOMATION_OPEN:
		if _has_any_helper():
			_set_step(Step.PLAY_MODES)
		else:
			_set_step(Step.WAITING_FOR_HELPER)
	elif current_step == Step.PLAY_MODES:
		complete_and_close()


func _advance_past_box_step() -> void:
	if _has_any_helper():
		_set_step(Step.PLAY_MODES)
	elif GameState.shop_unlocked:
		_set_step(Step.AUTOMATION_OPEN)
	else:
		_set_step(Step.WAITING_FOR_SHOP)


## Saltea el tutorial por completo y guarda el flag para que no vuelva a aparecer.
func skip_tutorial() -> void:
	complete_and_close()


## Cierra la tarjeta final y marca el tutorial como completado en `GameState`.
func complete_and_close() -> void:
	_set_step(Step.DONE)
	GameState.complete_tutorial()


func is_card_visible() -> bool:
	return _card != null and _card.visible


func _set_step(step: int) -> void:
	current_step = step
	if _card == null:
		return
	if step == Step.DONE or step == Step.WAITING_FOR_SHOP or step == Step.WAITING_FOR_HELPER:
		_card.visible = false
		return

	var info: Dictionary = STEP_COPY.get(step, {})
	_title_lbl.text = str(info.get("title", ""))
	_body_lbl.text = str(info.get("body", ""))
	if step == Step.FLIP_PIECE:
		_flips_done = 0
	elif step == Step.PLAY_MODES:
		_play_mode_tried = false
	_refresh_progress_label()
	var next_label: String = str(info.get("next_label", ""))
	_next_btn.visible = not next_label.is_empty()
	if _next_btn.visible:
		_next_btn.text = next_label
	_skip_btn.visible = (step != Step.PLAY_MODES)
	_card.visible = true
	_card.reset_size.call_deferred()


func _refresh_progress_label() -> void:
	if _progress_lbl == null:
		return
	if current_step == Step.FLIP_PIECE:
		_progress_lbl.text = "%d/%d pieces flipped" % [_flips_done, FLIPS_REQUIRED]
		_progress_lbl.visible = true
	elif current_step == Step.PLAY_MODES:
		_progress_lbl.text = "✓ Mode switched! Click End when ready." if _play_mode_tried else "Try clicking Auto, Hybrid, or Manual below"
		_progress_lbl.visible = true
	else:
		_progress_lbl.visible = false
