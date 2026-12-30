## HUD principal de Puzzletron, armado de forma procedural en código con estética de mesa tipo Cultist Simulator:
## - CENTRO SUPERIOR: lectura principal de Créditos, Cr/s suavizado, % completado, insignia de Epifanía y botón de Galería.
## - DOCK INFERIOR: título/artista del cuadro, acciones rápidas y controles de automatización, selector de tier y velocidad (Pause/1x/2x).
## - EXTRAS: visor flotante arrastrable de la obra de referencia (oculto bajo el voto Blind Canvas) y toast de finalización.
## Toda la interfaz se construye por código para evitar escenas `.tscn` rígidas y compartir helpers de estilo.
class_name HUD
extends Control

signal request_new_painting()
signal request_select_tier(tier_idx: int)
signal request_reset_camera()
signal request_shuffle_unsorted()
signal request_highlight_facedown(active: bool)
signal request_open_gallery()

var _credits_lbl: Label
var _cps_lbl: Label
var _frenzy_lbl: Label
var _frenzy_pulse_t: float = 0.0
var _progress_lbl: Label
var _epiphany_sep: VSeparator
var _epiphany_top_lbl: Label
var _gallery_btn: Button

var _painting_title_lbl: Label
var _tier_lbl: Label
var _prev_tier_btn: Button
var _next_tier_btn: Button
var _highlight_btn: Button
var _auto_row: HBoxContainer
var _mode_manual_btn: Button
var _mode_hybrid_btn: Button
var _mode_idle_btn: Button
var _stop_auto_btn: Button
var _stop_one_left_btn: Button
var _btn_pause: Button
var _btn_normal: Button
var _btn_fast: Button

var _toast_panel: PanelContainer
var _toast_label: Label
var _turn_banner: PanelContainer
var _turn_banner_lbl: Label
var _turn_pulse_t: float = 0.0
var _ach_toast_box: VBoxContainer
var _ticker_lbl: Label
var _ticker_timer: float = 0.0
var _ticker_idx: int = 0
var _portal_flash: ColorRect

const TICKER_INTERVAL_SEC: float = 11.0

var _ref_overlay: PanelContainer
var _ref_header: Control
var _ref_title_lbl: Label
var _ref_count_lbl: Label
var _ref_close_btn: Button
var _ref_texture_rect: TextureRect
var _ref_attr_lbl: Label
var _ref_dragging: bool = false
var _ref_drag_offset: Vector2 = Vector2.ZERO

var _offline_modal: Control
var _offline_time_lbl: Label
var _offline_eff_lbl: Label
var _offline_cap_lbl: Label
var _offline_credits_lbl: Label
var _reset_modal: Control
var _menu_modal: Control
var _credits_modal: Control
var _menu_btn: Button
var _credits_btn: Button

const COUNTER_THROTTLE_SEC: float = 0.10

var _popup_layer: Control
var tutorial_overlay: TutorialOverlay
var _camera: Camera3D
var _total_catalog_count: int = 0
var _cps_refresh_accum: float = 0.0
var _counters_dirty: bool = false
var _counters_accum: float = 0.0


## Construye las barras, capa de popups y overlays por código, conecta las señales de `GameState` y sincroniza el estado inicial.
func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# El HUD raíz deja pasar el mouse (`MOUSE_FILTER_IGNORE`) para no tapar el arrastre sobre la mesa 3D;
	# solo bloquean entrada los paneles concretos que tienen botones o cabecera arrastrable.
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_popup_layer = Control.new()
	_popup_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_popup_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_popup_layer)

	_build_top_credits_bar()
	_build_flavor_ticker()
	_build_human_turn_banner()
	_build_bottom_dock()
	_build_completion_toast()
	_build_achievement_toast_stack()
	_build_portal_flash()
	_build_reference_overlay()
	_build_offline_progress_modal()
	_build_economy_reset_modal()
	_build_esc_menu_modal()
	_build_credits_modal()

	tutorial_overlay = TutorialOverlay.new()
	tutorial_overlay.name = "TutorialOverlay"
	add_child(tutorial_overlay)

	# Las señales de alta frecuencia (créditos y progreso por pieza) solo marcan `_counters_dirty`
	# para agrupar los refrescos en `_process` y no recalcular texto en cada encastre.
	GameState.credits_changed.connect(func(_c): _counters_dirty = true)
	GameState.upgrade_purchased.connect(func(_id, _l):
		_refresh_counters()
		_refresh_automation_buttons()
	)
	GameState.puzzle_progress_changed.connect(func(_p, _t): _counters_dirty = true)
	GameState.time_scale_changed.connect(_on_time_scale_changed)
	GameState.automation_paused_changed.connect(func(_p): _refresh_automation_buttons())
	GameState.play_mode_changed.connect(func(m):
		_refresh_automation_buttons()
		if m != GameState.PlayMode.HYBRID:
			hide_human_turn_banner()
	)
	GameState.stop_at_one_left_changed.connect(func(_e): _refresh_automation_buttons())
	GameState.frenzy_changed.connect(func(_r): _refresh_frenzy_label())
	GameState.tier_changed.connect(func(_i): _refresh_counters())
	GameState.tier_unlocked.connect(func(_m): _refresh_counters())
	GameState.gallery_updated.connect(func(_n): _refresh_counters())
	GameState.prestige_updated.connect(func(): _refresh_counters())
	GameState.vows_changed.connect(_on_vows_changed)
	GameState.reincarnated.connect(func(_c, _e):
		_refresh_counters()
		_refresh_automation_buttons()
		hide_human_turn_banner()
		trigger_portal_flash()
		set_ticker_message("You stepped into the Puzzleverse! Everything feels sharper...")
	)
	GameState.painting_info_changed.connect(_on_painting_info_changed)
	GameState.puzzle_completed.connect(_on_puzzle_completed)
	GameState.achievement_unlocked.connect(_on_achievement_unlocked)

	_refresh_counters()
	_refresh_automation_buttons()
	_refresh_frenzy_label()
	_on_time_scale_changed(GameState.time_scale)


## Aplica throttling al refresco de contadores (`COUNTER_THROTTLE_SEC`), al Cr/s / Frenzy (cada 0.25s) y pulsa el badge dorado mientras Frenzy está activo.
func _process(delta: float) -> void:
	if _counters_dirty:
		_counters_accum += delta
		if _counters_accum >= COUNTER_THROTTLE_SEC:
			_counters_accum = 0.0
			_counters_dirty = false
			_refresh_counters()
	_cps_refresh_accum += delta
	if _cps_refresh_accum >= 0.25:
		_cps_refresh_accum = 0.0
		_refresh_cps_label()
		_refresh_frenzy_label()
	if _frenzy_lbl != null and _frenzy_lbl.visible:
		_frenzy_pulse_t += delta
		var wave: float = 0.5 + 0.5 * sin(_frenzy_pulse_t * 6.0)
		_frenzy_lbl.modulate = Color(1.0, 0.86 + 0.14 * wave, 0.45 + 0.45 * wave, 0.80 + 0.20 * wave)
	if _turn_banner != null and _turn_banner.visible:
		_turn_pulse_t += delta
		var twave: float = 0.5 + 0.5 * sin(_turn_pulse_t * 4.5)
		_turn_banner.modulate = Color(1.0, 0.94 + 0.06 * twave, 0.82 + 0.18 * twave, 1.0)
	if _ticker_lbl != null:
		_ticker_timer += delta
		if _ticker_timer >= TICKER_INTERVAL_SEC:
			_ticker_timer = 0.0
			_cycle_flavor_ticker()


func set_camera(cam: Camera3D) -> void:
	_camera = cam


func set_catalog_total(total: int) -> void:
	_total_catalog_count = total
	_refresh_counters()


## Proyecta una posición 3D de la mesa a 2D en pantalla y lanza un `+X Cr` animado, solo para encastres manuales (`by_player`).
func spawn_credit_popup(world_pos: Vector3, reward: BigNumber, by_player: bool) -> void:
	# Estilo Cookie Clicker: SOLO spawneamos popups flotantes cuando el JUGADOR HUMANO encastra una pieza.
	# Si los helpers automáticos crearan un Label + Tween por cada pieza en endgame saturarían el árbol y el FPS;
	# su ingreso se muestra de forma limpia en el contador `Cr/s` de la barra superior.
	if not by_player or _camera == null:
		return
	var screen_pos: Vector2 = _camera.unproject_position(world_pos + Vector3(0.0, 0.25, 0.0))
	var lbl := Label.new()
	lbl.text = "+%s Cr" % reward.format(1)
	lbl.position = screen_pos - Vector2(28.0, 12.0)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", 17)
	lbl.add_theme_color_override("font_color", Color(0.98, 0.86, 0.42))
	lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.05, 0.9))
	lbl.add_theme_constant_override("outline_size", 4)
	_popup_layer.add_child(lbl)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "position:y", lbl.position.y - 44.0, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.85).set_delay(0.2)
	tw.chain().tween_callback(lbl.queue_free)


func hide_completion_toast() -> void:
	if _toast_panel != null:
		_toast_panel.visible = false


## Oculta el visor de referencia si se activó el voto `blind_canvas` y refresca los contadores.
func _on_vows_changed() -> void:
	if GameState.is_vow_active_and_intact("blind_canvas") and is_reference_overlay_visible():
		hide_reference_overlay()
	_refresh_counters()


## Atajos globales del HUD: `ESC` cierra overlays/modales en orden de prioridad o abre el menú principal, y `Space` alterna pausa / 1x.
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			# Prioridad estricta de cierre: visor de referencia -> Créditos -> Menú Esc -> modales de arranque -> abrir Menú Esc.
			if is_reference_overlay_visible():
				hide_reference_overlay()
			elif is_credits_modal_visible():
				close_credits_modal()
			elif is_menu_modal_visible():
				close_esc_menu()
			elif is_offline_modal_visible() or is_reset_modal_visible():
				if _offline_modal != null:
					_offline_modal.visible = false
				if _reset_modal != null:
					_reset_modal.visible = false
			else:
				open_esc_menu()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_SPACE:
			GameState.set_time_scale(0.0 if GameState.time_scale > 0.0 else 1.0)
			get_viewport().set_input_as_handled()


## Construye la barra superior centrada con créditos, Cr/s, progreso del cuadro, Epifanía (si aplica) y acceso a la Galería.
func _build_top_credits_bar() -> void:
	var center := CenterContainer.new()
	center.anchor_left = 0.0
	center.anchor_right = 1.0
	center.anchor_top = 0.0
	center.anchor_bottom = 0.0
	center.offset_top = 10.0
	center.offset_bottom = 62.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	var top_style: StyleBox = UiTheme.make_panel_style("panel_wood_frame.png", 10.0, 8.0)
	top_style.content_margin_left = 18.0
	top_style.content_margin_right = 14.0
	top_style.content_margin_top = 6.0
	top_style.content_margin_bottom = 6.0
	panel.add_theme_stylebox_override("panel", top_style)
	center.add_child(panel)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	panel.add_child(hb)

	_credits_lbl = Label.new()
	_credits_lbl.text = "0 Cr"
	_credits_lbl.add_theme_font_size_override("font_size", 22)
	_credits_lbl.add_theme_color_override("font_color", Color(0.99, 0.86, 0.38))
	_credits_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.04, 0.95))
	_credits_lbl.add_theme_constant_override("outline_size", 3)
	hb.add_child(_credits_lbl)

	_cps_lbl = Label.new()
	_cps_lbl.text = ""
	_cps_lbl.visible = false
	_cps_lbl.add_theme_font_size_override("font_size", 13)
	_cps_lbl.add_theme_color_override("font_color", Color(0.68, 0.92, 0.72))
	hb.add_child(_cps_lbl)

	_frenzy_lbl = Label.new()
	_frenzy_lbl.text = ""
	_frenzy_lbl.visible = false
	_frenzy_lbl.add_theme_font_size_override("font_size", 14)
	_frenzy_lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	_frenzy_lbl.add_theme_color_override("font_outline_color", Color(0.18, 0.10, 0.02, 0.95))
	_frenzy_lbl.add_theme_constant_override("outline_size", 3)
	hb.add_child(_frenzy_lbl)

	hb.add_child(VSeparator.new())

	_progress_lbl = Label.new()
	_progress_lbl.text = "0.0% Complete"
	_progress_lbl.add_theme_font_size_override("font_size", 15)
	_progress_lbl.add_theme_color_override("font_color", Color(0.44, 0.88, 0.82))
	hb.add_child(_progress_lbl)

	_epiphany_sep = VSeparator.new()
	_epiphany_sep.visible = false
	hb.add_child(_epiphany_sep)

	_epiphany_top_lbl = Label.new()
	_epiphany_top_lbl.visible = false
	_epiphany_top_lbl.add_theme_font_size_override("font_size", 14)
	_epiphany_top_lbl.add_theme_color_override("font_color", Color(0.84, 0.66, 1.0))
	hb.add_child(_epiphany_top_lbl)

	hb.add_child(VSeparator.new())

	_gallery_btn = _make_pill("Gallery (0)", Color(0.16, 0.22, 0.26), 12)
	_gallery_btn.pressed.connect(func(): request_open_gallery.emit())
	hb.add_child(_gallery_btn)

	_menu_btn = _make_pill("Menu (Esc)", Color(0.18, 0.20, 0.24), 12)
	_menu_btn.pressed.connect(open_esc_menu)
	hb.add_child(_menu_btn)

	_credits_btn = _make_pill("Credits", Color(0.20, 0.18, 0.24), 12)
	_credits_btn.pressed.connect(open_credits_modal)
	hb.add_child(_credits_btn)


## Construye el dock inferior de dos filas: acciones de tablero y automatización arriba; selector de tier, controles y velocidad abajo.
func _build_bottom_dock() -> void:
	var bar := PanelContainer.new()
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_top = -82.0
	bar.offset_bottom = 0.0

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.034, 0.050, 0.060, 0.96)
	sb.border_color = Color(0.32, 0.28, 0.20, 0.9)
	sb.border_width_top = 2
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 6
	bar.add_theme_stylebox_override("panel", sb)
	add_child(bar)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	bar.add_child(vb)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	vb.add_child(top_row)

	_painting_title_lbl = Label.new()
	_painting_title_lbl.text = "Loading Painting..."
	_painting_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_painting_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_painting_title_lbl.add_theme_font_size_override("font_size", 12)
	_painting_title_lbl.add_theme_color_override("font_color", Color(0.90, 0.86, 0.74))
	top_row.add_child(_painting_title_lbl)

	var new_btn := _make_pill("New Painting", Color(0.11, 0.19, 0.22), 11)
	new_btn.pressed.connect(func(): request_new_painting.emit())
	top_row.add_child(new_btn)

	var shuffle_btn := _make_pill("Shuffle", Color(0.14, 0.22, 0.20), 11)
	shuffle_btn.pressed.connect(func(): request_shuffle_unsorted.emit())
	top_row.add_child(shuffle_btn)

	_highlight_btn = _make_pill("Highlight Back (Tab)", Color(0.32, 0.10, 0.12), 11)
	_highlight_btn.button_down.connect(func(): request_highlight_facedown.emit(true))
	_highlight_btn.button_up.connect(func(): request_highlight_facedown.emit(false))
	top_row.add_child(_highlight_btn)

	var cam_btn := _make_pill("Reset View (R)", Color(0.12, 0.16, 0.19), 11)
	cam_btn.pressed.connect(func(): request_reset_camera.emit())
	top_row.add_child(cam_btn)

	_auto_row = HBoxContainer.new()
	_auto_row.add_theme_constant_override("separation", 6)
	_auto_row.visible = false
	top_row.add_child(_auto_row)

	var mode_seg := HBoxContainer.new()
	mode_seg.add_theme_constant_override("separation", 2)
	_auto_row.add_child(mode_seg)

	_mode_idle_btn = _make_pill("Auto", Color(0.14, 0.17, 0.20), 11)
	_mode_idle_btn.tooltip_text = "Helpers solve everything automatically."
	_mode_idle_btn.pressed.connect(func(): GameState.set_play_mode(GameState.PlayMode.FULL_IDLE))
	mode_seg.add_child(_mode_idle_btn)

	_mode_hybrid_btn = _make_pill("Hybrid", Color(0.14, 0.17, 0.20), 11)
	_mode_hybrid_btn.tooltip_text = "Helpers build the puzzle and leave the glowing gold piece or finished sections for you (10x + 4x Frenzy)."
	_mode_hybrid_btn.pressed.connect(func(): GameState.set_play_mode(GameState.PlayMode.HYBRID))
	mode_seg.add_child(_mode_hybrid_btn)

	_mode_manual_btn = _make_pill("Manual", Color(0.14, 0.17, 0.20), 11)
	_mode_manual_btn.tooltip_text = "Pause all helpers and solve by hand."
	_mode_manual_btn.pressed.connect(func(): GameState.set_play_mode(GameState.PlayMode.MANUAL))
	mode_seg.add_child(_mode_manual_btn)
	# Alias de compatibilidad para código o tests existentes que referencian `_stop_auto_btn`.
	_stop_auto_btn = _mode_manual_btn

	# Ocultamos el viejo toggle redundante "Stop at 1 Left" porque Hybrid ya cumple ese rol con recompensa 10x + Frenzy.
	_stop_one_left_btn = _make_pill("Stop at 1 Left: OFF", Color(0.14, 0.17, 0.20), 11)
	_stop_one_left_btn.visible = false
	_stop_one_left_btn.pressed.connect(func(): GameState.set_stop_at_one_left(not GameState.stop_at_one_left))
	_auto_row.add_child(_stop_one_left_btn)

	var bot_row := HBoxContainer.new()
	bot_row.add_theme_constant_override("separation", 10)
	vb.add_child(bot_row)

	var tier_box := HBoxContainer.new()
	tier_box.add_theme_constant_override("separation", 4)
	bot_row.add_child(tier_box)

	_prev_tier_btn = _make_pill("◀", Color(0.11, 0.16, 0.19), 11)
	_prev_tier_btn.pressed.connect(func(): request_select_tier.emit(GameState.current_tier_index - 1))
	tier_box.add_child(_prev_tier_btn)

	_tier_lbl = Label.new()
	_tier_lbl.add_theme_font_size_override("font_size", 12)
	_tier_lbl.add_theme_color_override("font_color", Color(0.86, 0.84, 0.74))
	_tier_lbl.custom_minimum_size = Vector2(210, 0)
	_tier_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tier_box.add_child(_tier_lbl)

	_next_tier_btn = _make_pill("▶", Color(0.11, 0.16, 0.19), 11)
	_next_tier_btn.pressed.connect(func(): request_select_tier.emit(GameState.current_tier_index + 1))
	tier_box.add_child(_next_tier_btn)

	var controls_hint := Label.new()
	controls_hint.text = "Double-Click piece: Flip  |  Wheel (dragging) or Q/E: Rotate  |  Double-Click box: Preview  |  RMB/WASD: Pan"
	controls_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	controls_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	controls_hint.add_theme_font_size_override("font_size", 10)
	controls_hint.add_theme_color_override("font_color", Color(0.56, 0.66, 0.68))
	bot_row.add_child(controls_hint)

	var speed_box := HBoxContainer.new()
	speed_box.add_theme_constant_override("separation", 5)
	bot_row.add_child(speed_box)

	_btn_pause = _make_pill("Pause (Space)", Color(0.14, 0.17, 0.20), 11)
	_btn_pause.pressed.connect(func(): GameState.set_time_scale(0.0))
	speed_box.add_child(_btn_pause)

	_btn_normal = _make_pill("1x", Color(0.14, 0.24, 0.26), 11)
	_btn_normal.pressed.connect(func(): GameState.set_time_scale(1.0))
	speed_box.add_child(_btn_normal)

	_btn_fast = _make_pill("2x", Color(0.14, 0.17, 0.20), 11)
	_btn_fast.pressed.connect(func(): GameState.set_time_scale(2.0))
	speed_box.add_child(_btn_fast)


## Construye el cartel superior de victoria (no bloquea el mouse para seguir viendo o moviendo cosas en la mesa).
func _build_completion_toast() -> void:
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.offset_left = -260.0
	_toast_panel.offset_right = 260.0
	_toast_panel.offset_top = 92.0
	_toast_panel.offset_bottom = 148.0
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.08, 0.095, 0.96)
	sb.border_color = Color(0.92, 0.76, 0.34, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(5)
	sb.set_content_margin_all(10)
	_toast_panel.add_theme_stylebox_override("panel", sb)
	add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 15)
	_toast_label.add_theme_color_override("font_color", Color(0.96, 0.86, 0.44))
	_toast_panel.add_child(_toast_label)


## Crea la pila de notificaciones no bloqueantes (estilo Cookie Clicker) para logros desbloqueados.
func _build_achievement_toast_stack() -> void:
	_ach_toast_box = VBoxContainer.new()
	_ach_toast_box.anchor_left = 0.5
	_ach_toast_box.anchor_right = 0.5
	_ach_toast_box.anchor_top = 1.0
	_ach_toast_box.anchor_bottom = 1.0
	_ach_toast_box.offset_left = -190.0
	_ach_toast_box.offset_right = 190.0
	_ach_toast_box.offset_top = -270.0
	_ach_toast_box.offset_bottom = -96.0
	_ach_toast_box.alignment = BoxContainer.ALIGNMENT_END
	_ach_toast_box.add_theme_constant_override("separation", 6)
	_ach_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_ach_toast_box)


## Muestra una tarjeta temporal de logro en el borde inferior central sin frenar el tablero.
func _on_achievement_unlocked(ach_id: String) -> void:
	if _ach_toast_box == null or not GameState.ACHIEVEMENT_DEFS.has(ach_id):
		return
	var def: Dictionary = GameState.ACHIEVEMENT_DEFS[ach_id]
	var card := PanelContainer.new()
	# Dejamos pasar los clics por el fondo de la tarjeta para no tapar la mesa 3D; solo el botón `×` captura clics.
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", UiTheme.make_panel_style("card_gold_bg.png", 8.0, 10.0))

	var hb := HBoxContainer.new()
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", 8)
	card.add_child(hb)

	var trophy_icon := TextureRect.new()
	trophy_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trophy_icon.texture = UiTheme.get_texture("icon_trophy.png")
	trophy_icon.visible = trophy_icon.texture != null
	trophy_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	trophy_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	trophy_icon.custom_minimum_size = Vector2(32, 32)
	hb.add_child(trophy_icon)

	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2)
	hb.add_child(vb)

	var title := Label.new()
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.text = "★ Achievement Unlocked: %s" % str(def["title"])
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.99, 0.88, 0.44))
	vb.add_child(title)

	var sub := Label.new()
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub.text = "%s  (+3%% Cr · +1.5%% Spd)" % str(def["desc"])
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", Color(0.84, 0.90, 0.88))
	vb.add_child(sub)

	var close_btn := Button.new()
	close_btn.text = "×"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(24, 24)
	close_btn.pressed.connect(func():
		if is_instance_valid(card):
			card.queue_free()
	)
	hb.add_child(close_btn)

	_ach_toast_box.add_child(card)
	set_ticker_message("★ Achievement unlocked: %s!" % str(def["title"]))
	# RED FLAG de Godot: `queue_free()` NO saca el hijo del árbol hasta el final del frame,
	# así que hay que hacer `remove_child()` antes o `get_child_count()` quedaría en loop infinito.
	while _ach_toast_box.get_child_count() > 3:
		var oldest: Node = _ach_toast_box.get_child(0)
		_ach_toast_box.remove_child(oldest)
		oldest.queue_free()

	card.modulate.a = 0.0
	# Creamos el tween ligado a `card` (no al HUD) para que muera limpio si el usuario cierra la tarjeta antes.
	var tw := card.create_tween()
	tw.tween_property(card, "modulate:a", 1.0, 0.22)
	tw.tween_interval(4.5)
	tw.tween_property(card, "modulate:a", 0.0, 0.45)
	tw.tween_callback(card.queue_free)


## Construye una franja fina de 1 línea debajo de los créditos (estilo Cookie Clicker / Paperclips)
## que rota frases de ambiente según tu progreso sin tapar la mesa.
func _build_flavor_ticker() -> void:
	var center := CenterContainer.new()
	center.anchor_left = 0.0
	center.anchor_right = 1.0
	center.anchor_top = 0.0
	center.anchor_bottom = 0.0
	center.offset_top = 64.0
	center.offset_bottom = 86.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var pill := PanelContainer.new()
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.052, 0.062, 0.78)
	sb.border_color = Color(0.42, 0.36, 0.22, 0.55)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pill.add_theme_stylebox_override("panel", sb)
	center.add_child(pill)

	_ticker_lbl = Label.new()
	_ticker_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ticker_lbl.text = GameCatalog.TICKER_LINES_EARLY[0]
	_ticker_lbl.add_theme_font_size_override("font_size", 11)
	_ticker_lbl.add_theme_color_override("font_color", Color(0.78, 0.84, 0.80, 0.92))
	pill.add_child(_ticker_lbl)


## Construye un aviso dorado visible cuando Hybrid queda esperando al jugador (para que nunca parezca trabado).
func _build_human_turn_banner() -> void:
	var center := CenterContainer.new()
	center.anchor_left = 0.0
	center.anchor_right = 1.0
	center.anchor_top = 0.0
	center.anchor_bottom = 0.0
	center.offset_top = 90.0
	center.offset_bottom = 130.0
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_turn_banner = PanelContainer.new()
	_turn_banner.visible = false
	_turn_banner.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.12, 0.03, 0.95)
	sb.border_color = Color(1.0, 0.84, 0.26, 0.98)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 14
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	_turn_banner.add_theme_stylebox_override("panel", sb)
	center.add_child(_turn_banner)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	_turn_banner.add_child(hb)

	_turn_banner_lbl = Label.new()
	_turn_banner_lbl.text = ""
	_turn_banner_lbl.add_theme_font_size_override("font_size", 13)
	_turn_banner_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.56))
	hb.add_child(_turn_banner_lbl)

	var auto_btn := _make_pill("Auto Finish", Color(0.24, 0.20, 0.36), 11)
	auto_btn.pressed.connect(func(): GameState.set_play_mode(GameState.PlayMode.FULL_IDLE))
	hb.add_child(auto_btn)


func show_human_turn_banner(msg: String) -> void:
	if _turn_banner == null or _turn_banner_lbl == null:
		return
	_turn_banner_lbl.text = "★ " + msg
	_turn_banner.visible = true
	_turn_pulse_t = 0.0


func hide_human_turn_banner() -> void:
	if _turn_banner != null:
		_turn_banner.visible = false


func set_ticker_message(msg: String) -> void:
	if _ticker_lbl == null:
		return
	_ticker_timer = 0.0
	_ticker_lbl.text = msg


func _cycle_flavor_ticker() -> void:
	if _ticker_lbl == null:
		return
	var pool: Array[String] = GameCatalog.TICKER_LINES_EARLY
	if GameState.is_void_era_unlocked():
		pool = GameCatalog.TICKER_LINES_COSMIC
	elif GameState.get_upgrade_level(GameCatalog.UpgradeId.AUTO_CURSOR) > 0 or GameState.puzzles_solved > 0:
		pool = GameCatalog.TICKER_LINES_MID
	_ticker_idx = (_ticker_idx + 1) % pool.size()
	_ticker_lbl.text = pool[_ticker_idx]


## Crea una capa de destello violeta/dorado de pantalla completa para la transición al entrar al Puzzleverse.
func _build_portal_flash() -> void:
	_portal_flash = ColorRect.new()
	_portal_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portal_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portal_flash.color = Color(0.72, 0.44, 0.98, 0.0)
	_portal_flash.visible = false
	_portal_flash.z_index = 40
	add_child(_portal_flash)


## Dispara un destello de portal breve y suave al Ascender (acompañado del rumble en TableCamera).
func trigger_portal_flash() -> void:
	if _portal_flash == null:
		return
	_portal_flash.visible = true
	_portal_flash.color = Color(0.76, 0.48, 0.98, 0.58)
	var tw := _portal_flash.create_tween()
	tw.tween_property(_portal_flash, "color:a", 0.0, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		if is_instance_valid(_portal_flash):
			_portal_flash.visible = false
	)


## Construye el visor flotante y arrastrable con la imagen completa de referencia (se abre al hacer doble clic en la tapa de la caja).
func _build_reference_overlay() -> void:
	_ref_overlay = PanelContainer.new()
	_ref_overlay.name = "ReferenceOverlay"
	_ref_overlay.visible = false
	_ref_overlay.z_index = 20
	_ref_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_ref_overlay.position = Vector2(360.0, 92.0)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.045, 0.068, 0.080, 0.96)
	sb.border_color = Color(0.68, 0.56, 0.30, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	_ref_overlay.add_theme_stylebox_override("panel", sb)
	add_child(_ref_overlay)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	vb.mouse_filter = Control.MOUSE_FILTER_PASS
	_ref_overlay.add_child(vb)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	header.mouse_filter = Control.MOUSE_FILTER_STOP
	header.gui_input.connect(_on_ref_header_gui_input)
	_ref_header = header
	vb.add_child(header)

	_ref_title_lbl = Label.new()
	_ref_title_lbl.text = "Reference Artwork"
	_ref_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ref_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_ref_title_lbl.add_theme_font_size_override("font_size", 14)
	_ref_title_lbl.add_theme_color_override("font_color", Color(0.95, 0.90, 0.76))
	header.add_child(_ref_title_lbl)

	_ref_count_lbl = Label.new()
	_ref_count_lbl.text = "50 PCS"
	_ref_count_lbl.add_theme_font_size_override("font_size", 12)
	_ref_count_lbl.add_theme_color_override("font_color", Color(0.88, 0.76, 0.42))
	header.add_child(_ref_count_lbl)

	_ref_close_btn = _make_pill("✕", Color(0.28, 0.14, 0.14), 11)
	_ref_close_btn.pressed.connect(hide_reference_overlay)
	header.add_child(_ref_close_btn)

	_ref_texture_rect = TextureRect.new()
	_ref_texture_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ref_texture_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_ref_texture_rect.custom_minimum_size = Vector2(460.0, 340.0)
	_ref_texture_rect.mouse_filter = Control.MOUSE_FILTER_PASS
	vb.add_child(_ref_texture_rect)

	_ref_attr_lbl = Label.new()
	_ref_attr_lbl.text = ""
	_ref_attr_lbl.visible = false
	_ref_attr_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ref_attr_lbl.add_theme_font_size_override("font_size", 11)
	_ref_attr_lbl.add_theme_color_override("font_color", Color(0.72, 0.78, 0.74, 0.92))
	vb.add_child(_ref_attr_lbl)


## Carga la textura, título, cantidad de piezas y atribución en el visor flotante, ajustando su tamaño al aspect ratio del cuadro.
func set_reference_artwork(tex: Texture2D, title: String, count_text: String, attribution: String = "") -> void:
	if _ref_texture_rect == null:
		return
	_ref_texture_rect.texture = tex
	_ref_title_lbl.text = title if not title.is_empty() else "Reference Artwork"
	_ref_count_lbl.text = "%s Piezas" % count_text
	if _ref_attr_lbl != null:
		var clean_attr: String = attribution.strip_edges()
		_ref_attr_lbl.text = clean_attr
		_ref_attr_lbl.visible = not clean_attr.is_empty()
	if tex != null and tex.get_height() > 0:
		var aspect: float = clampf(float(tex.get_width()) / float(tex.get_height()), 0.75, 1.90)
		var max_w: float = 480.0
		var max_h: float = 360.0
		var w: float = max_w
		var h: float = w / aspect
		if h > max_h:
			h = max_h
			w = h * aspect
		_ref_texture_rect.custom_minimum_size = Vector2(w, h)
	# Resetea el tamaño del PanelContainer para que se encoja o estire exacto al nuevo TextureRect.
	_ref_overlay.size = Vector2.ZERO


## Construye la base compartida de un modal centrado con fondo oscuro bloqueante y marco de madera.
func _create_wood_modal_shell(modal_name: String, min_width: float = 440.0, modal_z_index: int = 60) -> Dictionary:
	var root := Control.new()
	root.name = modal_name
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.visible = false
	root.z_index = modal_z_index
	# MOUSE_FILTER_STOP impide que clics sobre el fondo oscuro alcancen la mesa 3D mientras el modal está abierto.
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.015, 0.022, 0.028, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(min_width, 0.0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", UiTheme.make_panel_style("panel_wood_frame.png", 14.0, 16.0))
	center.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	return {"root": root, "vbox": vb}


## Construye el modal de bienvenida para acreditar ganancias acumuladas mientras el jugador estuvo desconectado.
func _build_offline_progress_modal() -> void:
	var shell: Dictionary = _create_wood_modal_shell("OfflineProgressModal", 440.0)
	_offline_modal = shell["root"]
	var vb: VBoxContainer = shell["vbox"]

	var title_lbl := Label.new()
	title_lbl.text = "Welcome Back!"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", Color(0.99, 0.86, 0.38))
	vb.add_child(title_lbl)

	vb.add_child(UiTheme.make_wood_divider())

	_offline_time_lbl = Label.new()
	_offline_time_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_offline_time_lbl.add_theme_font_size_override("font_size", 14)
	_offline_time_lbl.add_theme_color_override("font_color", Color(0.88, 0.90, 0.86))
	vb.add_child(_offline_time_lbl)

	_offline_eff_lbl = Label.new()
	_offline_eff_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_offline_eff_lbl.add_theme_font_size_override("font_size", 13)
	_offline_eff_lbl.add_theme_color_override("font_color", Color(0.72, 0.86, 0.82))
	vb.add_child(_offline_eff_lbl)

	_offline_cap_lbl = Label.new()
	_offline_cap_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_offline_cap_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_offline_cap_lbl.add_theme_font_size_override("font_size", 12)
	_offline_cap_lbl.add_theme_color_override("font_color", Color(0.96, 0.78, 0.42))
	vb.add_child(_offline_cap_lbl)

	_offline_credits_lbl = Label.new()
	_offline_credits_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_offline_credits_lbl.add_theme_font_size_override("font_size", 24)
	_offline_credits_lbl.add_theme_color_override("font_color", Color(0.99, 0.88, 0.42))
	_offline_credits_lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.04, 0.95))
	_offline_credits_lbl.add_theme_constant_override("outline_size", 3)
	vb.add_child(_offline_credits_lbl)

	var btn_row := CenterContainer.new()
	vb.add_child(btn_row)

	var collect_btn := _make_pill("Collect & Resume", Color(0.18, 0.38, 0.30), 14)
	_set_pill_color(collect_btn, Color(0.18, 0.38, 0.30), true)
	collect_btn.custom_minimum_size = Vector2(200.0, 36.0)
	collect_btn.pressed.connect(func():
		if _offline_modal != null:
			_offline_modal.visible = false
	)
	btn_row.add_child(collect_btn)


## Construye el modal informativo de reseteo limpio para jugadores que migran desde saves legados v1/v2 a Economy 2.0 (v3).
func _build_economy_reset_modal() -> void:
	var shell: Dictionary = _create_wood_modal_shell("EconomyResetModal", 480.0)
	_reset_modal = shell["root"]
	var vb: VBoxContainer = shell["vbox"]

	var title_lbl := Label.new()
	title_lbl.text = "Welcome to Economy 2.0!"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", Color(0.99, 0.86, 0.38))
	vb.add_child(title_lbl)

	vb.add_child(UiTheme.make_wood_divider())

	var body_lbl := Label.new()
	body_lbl.text = (
		"Your previous save was from an older version, so your table has been given a clean-slate reset for Economy 2.0:\n\n"
		+ "• Deeper Marathon Progression — rebalanced tier curves, upgrades, and long-term milestones.\n"
		+ "• Offline Progress — earn passive Credits while you are away from the table.\n"
		+ "• 650+ Public Domain Gallery — an expanded archive of masterworks ready to discover and collect."
	)
	body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_lbl.add_theme_font_size_override("font_size", 13)
	body_lbl.add_theme_color_override("font_color", Color(0.88, 0.90, 0.86))
	vb.add_child(body_lbl)

	var btn_row := CenterContainer.new()
	vb.add_child(btn_row)

	var start_btn := _make_pill("Start Fresh", Color(0.20, 0.36, 0.42), 14)
	_set_pill_color(start_btn, Color(0.20, 0.36, 0.42), true)
	start_btn.custom_minimum_size = Vector2(180.0, 36.0)
	start_btn.pressed.connect(func():
		if _reset_modal != null:
			_reset_modal.visible = false
	)
	btn_row.add_child(start_btn)


## Formatea segundos a una duración compacta legible (`1d 3h`, `2h 14m`, `45m`, o `30s`).
func _format_duration_short(total_seconds: int) -> String:
	var sec: int = maxi(total_seconds, 0)
	var days: int = sec / 86400
	var hours: int = (sec % 86400) / 3600
	var mins: int = (sec % 3600) / 60
	if days > 0:
		return "%dd %dh" % [days, hours] if hours > 0 else "%dd" % days
	if hours > 0:
		return "%dh %dm" % [hours, mins] if mins > 0 else "%dh" % hours
	if mins > 0:
		return "%dm" % mins
	return "%ds" % sec


## Rellena los datos del resumen offline y muestra el modal "Welcome Back".
func show_offline_progress_modal(summary: Dictionary) -> void:
	if _offline_modal == null:
		return
	var elapsed_sec: int = int(summary.get("elapsed_sec", 0))
	var capped_sec: int = int(summary.get("capped_sec", elapsed_sec))
	var eff: float = float(summary.get("efficiency", 0.25))
	var raw_credits: Variant = summary.get("credits", BigNumber.zero())
	var earned: BigNumber = raw_credits if raw_credits is BigNumber else BigNumber.zero()

	_offline_time_lbl.text = "Time away: %s" % _format_duration_short(elapsed_sec)
	_offline_eff_lbl.text = "Offline efficiency: %d%%" % roundi(eff * 100.0)
	if capped_sec < elapsed_sec:
		_offline_cap_lbl.text = "Storage cap reached (%s max counted)" % _format_duration_short(capped_sec)
		_offline_cap_lbl.add_theme_color_override("font_color", Color(0.96, 0.76, 0.38))
	else:
		_offline_cap_lbl.text = "Full time counted (storage cap not reached)"
		_offline_cap_lbl.add_theme_color_override("font_color", Color(0.64, 0.84, 0.76))
	_offline_credits_lbl.text = "+%s Cr" % earned.format(1)
	_offline_modal.visible = true


## Muestra el modal único de bienvenida a Economy 2.0 tras reiniciar un guardado legado.
func show_economy_reset_modal() -> void:
	if _reset_modal != null:
		_reset_modal.visible = true


func is_offline_modal_visible() -> bool:
	return _offline_modal != null and _offline_modal.visible


func is_reset_modal_visible() -> bool:
	return _reset_modal != null and _reset_modal.visible


## Construye el menú principal accesible con `ESC` o desde la barra superior (`z_index = 62`).
func _build_esc_menu_modal() -> void:
	var shell: Dictionary = _create_wood_modal_shell("EscMenuModal", 380.0, 62)
	_menu_modal = shell["root"]
	var vb: VBoxContainer = shell["vbox"]

	var title_lbl := Label.new()
	title_lbl.text = "PuzzleTron Menu"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", Color(0.99, 0.86, 0.38))
	vb.add_child(title_lbl)

	vb.add_child(UiTheme.make_wood_divider())

	_add_esc_menu_button(vb, "Resume", Color(0.18, 0.38, 0.30), true, close_esc_menu)
	_add_esc_menu_button(vb, "Open Gallery", Color(0.16, 0.24, 0.30), false, func():
		close_esc_menu()
		request_open_gallery.emit()
	)
	_add_esc_menu_button(vb, "New Painting", Color(0.14, 0.22, 0.26), false, func():
		close_esc_menu()
		request_new_painting.emit()
	)
	_add_esc_menu_button(vb, "Shuffle Unsorted Pieces", Color(0.14, 0.24, 0.22), false, func():
		close_esc_menu()
		request_shuffle_unsorted.emit()
	)
	_add_esc_menu_button(vb, "Reset Camera View", Color(0.14, 0.19, 0.24), false, func():
		close_esc_menu()
		request_reset_camera.emit()
	)
	_add_esc_menu_button(vb, "Credits & Art Sources", Color(0.24, 0.20, 0.30), false, func():
		close_esc_menu()
		open_credits_modal()
	)


## Helper interno para construir cada botón del menú `ESC` con tamaño, estilo y señal uniformes.
func _add_esc_menu_button(parent: VBoxContainer, label: String, color: Color, active: bool, callback: Callable) -> void:
	var btn := _make_pill(label, color, 14)
	_set_pill_color(btn, color, active)
	btn.custom_minimum_size = Vector2(280.0, 36.0)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.pressed.connect(callback)
	parent.add_child(btn)


## Construye el modal de Créditos, Fuentes de Arte y enlaces de apoyo a cultura libre y software abierto (`z_index = 64`).
func _build_credits_modal() -> void:
	var shell: Dictionary = _create_wood_modal_shell("CreditsModal", 560.0, 64)
	_credits_modal = shell["root"]
	var vb: VBoxContainer = shell["vbox"]

	var title_lbl := Label.new()
	title_lbl.text = "Credits & Art Sources"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 20)
	title_lbl.add_theme_color_override("font_color", Color(0.99, 0.86, 0.38))
	vb.add_child(title_lbl)

	vb.add_child(UiTheme.make_wood_divider())

	# ScrollContainer asegura que todo el contenido y los botones externos quepan bien en resoluciones bajas (720p).
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(520.0, 360.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	var body_vb := VBoxContainer.new()
	body_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_vb.add_theme_constant_override("separation", 10)
	scroll.add_child(body_vb)

	_add_credits_section(
		body_vb,
		"Public Domain Artwork Sources",
		"All paintings are sourced from Wikimedia Commons (Public Domain & CC0), featuring museum collections including The Metropolitan Museum of Art, Art Institute of Chicago, Rijksmuseum, Musée du Louvre, and National Gallery London.\n\nIndividual artwork titles, artists, dates, licenses, and direct source links are shown in the Gallery and on the Box Reference overlay."
	)

	body_vb.add_child(UiTheme.make_wood_divider())

	_add_credits_section(
		body_vb,
		"Support Free Culture & Open Source",
		"If you enjoy exploring these historic works and solving puzzles in PuzzleTron, consider supporting or contributing to the open-knowledge and open-source communities that make them possible:"
	)

	var links_vb := VBoxContainer.new()
	links_vb.add_theme_constant_override("separation", 6)
	body_vb.add_child(links_vb)

	var ext_links: Array[Dictionary] = [
		{"label": "Support Wikimedia (Donate) ↗", "url": "https://donate.wikimedia.org/", "color": Color(0.16, 0.30, 0.38)},
		{"label": "Contribute to Wikimedia Commons ↗", "url": "https://commons.wikimedia.org/wiki/Commons:Contributing", "color": Color(0.16, 0.30, 0.34)},
		{"label": "Support Godot Engine ↗", "url": "https://fund.godotengine.org/", "color": Color(0.18, 0.28, 0.40)},
	]
	for link_def in ext_links:
		var url: String = str(link_def["url"])
		var lbtn := _make_pill(str(link_def["label"]), link_def["color"], 13)
		lbtn.custom_minimum_size = Vector2(320.0, 32.0)
		lbtn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		lbtn.tooltip_text = url
		lbtn.pressed.connect(func():
			if url.begins_with("https://"):
				OS.shell_open(url)
		)
		links_vb.add_child(lbtn)

	body_vb.add_child(UiTheme.make_wood_divider())

	_add_credits_section(
		body_vb,
		"Tech & Inspiration",
		"Built with Godot Engine 4 (MIT License).\nJigsaw Bézier curves inspired by Draradech's jigsaw generator.\nPuzzleTron is free software licensed under GNU GPL v3."
	)

	var close_row := CenterContainer.new()
	vb.add_child(close_row)

	var close_btn := _make_pill("Close", Color(0.28, 0.16, 0.16), 14)
	_set_pill_color(close_btn, Color(0.28, 0.16, 0.16), true)
	close_btn.custom_minimum_size = Vector2(160.0, 34.0)
	close_btn.pressed.connect(close_credits_modal)
	close_row.add_child(close_btn)


## Helper interno para añadir una sección titulada dentro del modal de Créditos sin repetir estilos.
func _add_credits_section(parent: VBoxContainer, heading: String, body: String) -> void:
	var h_lbl := Label.new()
	h_lbl.text = heading
	h_lbl.add_theme_font_size_override("font_size", 15)
	h_lbl.add_theme_color_override("font_color", Color(0.96, 0.84, 0.46))
	parent.add_child(h_lbl)

	var b_lbl := Label.new()
	b_lbl.text = body
	b_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b_lbl.add_theme_font_size_override("font_size", 12)
	b_lbl.add_theme_color_override("font_color", Color(0.86, 0.90, 0.88))
	parent.add_child(b_lbl)


func open_esc_menu() -> void:
	if _menu_modal != null:
		_menu_modal.visible = true


func close_esc_menu() -> void:
	if _menu_modal != null:
		_menu_modal.visible = false


func is_menu_modal_visible() -> bool:
	return _menu_modal != null and _menu_modal.visible


func open_credits_modal() -> void:
	if _credits_modal != null:
		_credits_modal.visible = true


func close_credits_modal() -> void:
	if _credits_modal != null:
		_credits_modal.visible = false


func is_credits_modal_visible() -> bool:
	return _credits_modal != null and _credits_modal.visible


## Muestra el visor de referencia (salvo bajo el voto `blind_canvas`) asegurando que quede dentro de la pantalla.
func show_reference_overlay() -> void:
	if GameState.is_vow_active_and_intact("blind_canvas"):
		return
	if _ref_overlay != null:
		_ref_overlay.visible = true
		_clamp_ref_overlay_to_viewport()


func hide_reference_overlay() -> void:
	if _ref_overlay != null:
		_ref_overlay.visible = false
	_ref_dragging = false


func toggle_reference_overlay() -> void:
	if is_reference_overlay_visible():
		hide_reference_overlay()
	else:
		show_reference_overlay()


func is_reference_overlay_visible() -> bool:
	return _ref_overlay != null and _ref_overlay.visible


## Permite arrastrar el visor de referencia desde su barra superior sin filtrar clics a la cámara ni a las piezas debajo.
func _on_ref_header_gui_input(event: InputEvent) -> void:
	if _ref_overlay == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_ref_dragging = true
				_ref_drag_offset = _ref_overlay.position - get_viewport().get_mouse_position()
			else:
				_ref_dragging = false
			_ref_overlay.accept_event()
	elif event is InputEventMouseMotion and _ref_dragging:
		_ref_overlay.position = get_viewport().get_mouse_position() + _ref_drag_offset
		_clamp_ref_overlay_to_viewport()
		_ref_overlay.accept_event()


## Limita la posición del visor flotante para que no se pierda fuera de la ventana ni tape el dock inferior.
func _clamp_ref_overlay_to_viewport() -> void:
	if _ref_overlay == null:
		return
	var vp_size: Vector2 = get_viewport_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return
	var panel_sz: Vector2 = _ref_overlay.get_combined_minimum_size()
	if _ref_overlay.size.x > panel_sz.x:
		panel_sz.x = _ref_overlay.size.x
	if _ref_overlay.size.y > panel_sz.y:
		panel_sz.y = _ref_overlay.size.y
	var max_x: float = maxf(vp_size.x - panel_sz.x - 8.0, 8.0)
	var max_y: float = maxf(vp_size.y - panel_sz.y - 90.0, 8.0)
	_ref_overlay.position.x = clampf(_ref_overlay.position.x, 8.0, max_x)
	_ref_overlay.position.y = clampf(_ref_overlay.position.y, 8.0, max_y)


func _make_pill(txt: String, bg_col: Color, font_px: int = 12) -> Button:
	var b := Button.new()
	b.text = txt
	# FOCUS_NONE evita que apretar Space para pausar vuelva a disparar el último botón del HUD clickeado.
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", font_px)
	_set_pill_color(b, bg_col, false)
	return b


## Estiliza un botón tipo pill (`normal`, `hover`, `pressed`) destacando el borde dorado cuando representa un estado activo.
func _set_pill_color(b: Button, bg_col: Color, active: bool) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = bg_col
	n.border_color = Color(0.88, 0.78, 0.44) if active else Color(0.36, 0.34, 0.26, 0.85)
	n.set_border_width_all(2 if active else 1)
	n.set_corner_radius_all(3)
	n.content_margin_left = 8
	n.content_margin_right = 8
	n.content_margin_top = 3
	n.content_margin_bottom = 3
	var h := n.duplicate()
	h.bg_color = bg_col.lightened(0.14)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_color_override("font_color", Color(0.98, 0.96, 0.88) if active else Color(0.86, 0.88, 0.84))


func _on_painting_info_changed(title: String, artist: String, _source: String) -> void:
	if artist.is_empty():
		_painting_title_lbl.text = title
	else:
		_painting_title_lbl.text = "%s — %s" % [title, artist]


func _on_time_scale_changed(scale_val: float) -> void:
	_set_pill_color(_btn_pause, Color(0.42, 0.22, 0.18) if scale_val <= 0.01 else Color(0.12, 0.16, 0.19), scale_val <= 0.01)
	_set_pill_color(_btn_normal, Color(0.16, 0.38, 0.38) if absf(scale_val - 1.0) < 0.1 else Color(0.12, 0.16, 0.19), absf(scale_val - 1.0) < 0.1)
	_set_pill_color(_btn_fast, Color(0.42, 0.34, 0.16) if scale_val > 1.5 else Color(0.12, 0.16, 0.19), scale_val > 1.5)


## Muestra el selector de modo (`Manual | Hybrid | Full Idle`) y "Stop at 1 Left" solo cuando ya compraste al menos una mejora de automatización.
func _refresh_automation_buttons() -> void:
	var has_auto: bool = (
		GameState.get_upgrade_level("auto_cursor")
		+ GameState.get_upgrade_level("color_sorter")
		+ GameState.get_upgrade_level("piece_flipper")
		+ GameState.get_upgrade_level("void_table")
	) > 0
	if _auto_row != null:
		_auto_row.visible = has_auto
	var mode: int = GameState.play_mode
	var inactive_col := Color(0.12, 0.17, 0.20)
	if _mode_manual_btn != null:
		var is_manual: bool = (mode == GameState.PlayMode.MANUAL)
		_set_pill_color(_mode_manual_btn, Color(0.50, 0.16, 0.18) if is_manual else inactive_col, is_manual)
	if _mode_hybrid_btn != null:
		var is_hybrid: bool = (mode == GameState.PlayMode.HYBRID)
		_set_pill_color(_mode_hybrid_btn, Color(0.42, 0.34, 0.14) if is_hybrid else inactive_col, is_hybrid)
	if _mode_idle_btn != null:
		var is_idle: bool = (mode == GameState.PlayMode.FULL_IDLE)
		_set_pill_color(_mode_idle_btn, Color(0.30, 0.20, 0.46) if is_idle else inactive_col, is_idle)
	if _stop_one_left_btn != null:
		var one_left: bool = GameState.stop_at_one_left
		_stop_one_left_btn.text = "Stop at 1 Left: ON" if one_left else "Stop at 1 Left: OFF"
		_set_pill_color(_stop_one_left_btn, Color(0.18, 0.38, 0.30) if one_left else inactive_col, one_left)


## Actualiza la insignia dorada de Frenzy en la barra superior según si el multiplicador x4 sigue activo.
func _refresh_frenzy_label() -> void:
	if _frenzy_lbl == null:
		return
	if GameState.is_frenzy_active():
		var secs: int = maxi(1, ceili(GameState.frenzy_remaining))
		_frenzy_lbl.text = "⚡ FRENZY x4 (%ds)" % secs
		_frenzy_lbl.visible = true
	else:
		_frenzy_lbl.visible = false
		_frenzy_lbl.modulate = Color.WHITE
		_frenzy_pulse_t = 0.0


## Actualiza contadores y muestra el cartel de cuadro completado, destacando si se selló un Master-Piece bajo votos activos.
func _on_puzzle_completed(_tier_index: int, bonus: BigNumber) -> void:
	hide_human_turn_banner()
	_refresh_counters()
	var vow_cnt: int = GameState.get_intact_vow_count()
	if vow_cnt > 0:
		var stars: String = "★".repeat(clampi(vow_cnt, 1, 3))
		_toast_label.text = "%s Challenge Complete! +%s Credits" % [stars, bonus.format(1)]
	else:
		_toast_label.text = "Puzzle Complete! +%s Credits  —  Unlocked in Gallery!" % bonus.format(1)
	_toast_panel.visible = true


## Refresca el indicador de `Cr/s` y lo oculta cuando todavía es despreciable para no ensuciar la barra superior.
func _refresh_cps_label() -> void:
	if _cps_lbl == null:
		return
	var cps: BigNumber = GameState.get_credits_per_sec()
	if cps.is_zero() or cps.to_float() < 0.05:
		_cps_lbl.visible = false
	else:
		_cps_lbl.visible = true
		_cps_lbl.text = "(+%s/s)" % cps.format(1)


## Sincroniza todas las lecturas numéricas del HUD (tier actual vs. próximo, créditos, progreso, Epifanía y contador de galería).
func _refresh_counters() -> void:
	_counters_dirty = false
	_counters_accum = 0.0
	var t: Dictionary = GameState.get_tier(GameState.current_tier_index)
	var is_macro: bool = int(t["mode"]) == GameState.PuzzleMode.SWARM_MACRO
	var size_tag: String = (
		GameState.get_tier_piece_count(GameState.current_tier_index).format(1) + " pcs"
		if is_macro
		else ("%dx%d" % [int(t["cols"]), int(t["rows"])])
	)
	if GameState.current_tier_index != GameState.active_tier_index:
		_tier_lbl.text = "Next: %s (%s)" % [str(t["name"]), size_tag]
	else:
		_tier_lbl.text = "%s (%s · Solved %d)" % [str(t["name"]), size_tag, GameState.puzzles_solved]

	_prev_tier_btn.disabled = (GameState.current_tier_index <= 0)
	_next_tier_btn.disabled = (GameState.current_tier_index >= GameState.unlocked_tier_max)
	_credits_lbl.text = "%s Cr" % GameState.credits.format(1)
	_refresh_cps_label()
	_progress_lbl.text = "%.1f%% Complete" % GameState.get_progress_percent()

	var show_ep: bool = (GameState.epiphany > 0 or GameState.reincarnation_count > 0)
	if _epiphany_sep != null and _epiphany_top_lbl != null:
		_epiphany_sep.visible = show_ep
		_epiphany_top_lbl.visible = show_ep
		_epiphany_top_lbl.text = "%d ★" % GameState.epiphany

	if _gallery_btn != null:
		var unlocked: int = GameState.get_solved_painting_count()
		if _total_catalog_count > 0:
			_gallery_btn.text = "Gallery (%d/%d)" % [unlocked, _total_catalog_count]
		else:
			_gallery_btn.text = "Gallery (%d)" % unlocked
