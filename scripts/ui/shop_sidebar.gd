## Panel lateral derecho colapsable ("Atelier") inspirado en Cultist Simulator, con 4 pestañas progresivas:
## - `Shop`: licencias de tamaño (Acto I y escala grande Acto II), helpers y mesas del salón.
## - `Study`: Play-Vows voluntarios (Agon, al estilo *Homo Ludens*) e investigaciones temporizadas.
## - `Potlatch`: reinicio de prestigio (Grand Potlatch) y árbol permanente de Epifanía.
## - `Style`: temas permanentes del paño de mesa, paletas de aura para helpers y controles de guardado.
## Por qué no reconstruye nodos al refrescar: arma las 4 páginas una sola vez en `_build_ui()` y luego
## solo actualiza textos, visibilidad y estilos cacheados in-place para no trabar la UI en endgame.
class_name ShopSidebar
extends Control

signal request_reset_save()

const PANEL_WIDTH: float = 360.0
const REFRESH_THROTTLE_SEC: float = 0.16

var _is_open: bool = true
var _active_tab: String = "shop"
var _buy_qty: int = 1 # 1, 10, 100 o -1 (Max)
var _ascend_holding: bool = false
var _ascend_hold_sec: float = 0.0
const ASCEND_HOLD_DURATION: float = 1.0
var _reincarnate_confirm: bool = false
var _reset_save_confirm: bool = false
var _dirty: bool = false
var _refresh_accum: float = 0.0

var _panel: PanelContainer
var _toggle_btn: Button
var _header_title: Label
var _stats_label: Label

# Botones de pestañas y contenedores scrolleables pre-construidos
var _tab_buttons: Dictionary = {}
var _tab_containers: Dictionary = {}

# Referencias a tarjetas de la pestaña Shop
var _tier_card: PanelContainer
var _tier_title_lbl: Label
var _tier_desc_lbl: Label
var _tier_buy_btn: Button
var _upgrades_tray_box: VBoxContainer
var _upgrades_tray_grid: GridContainer
var _upgrades_tray_btns: Dictionary = {}
var _bulk_buttons: Dictionary = {}
var _cards: Dictionary = {}
var _teaser_card: PanelContainer

# Referencias de la pestaña Research (Challenges + Mejoras instantáneas)
var _vow_status_lbl: Label
var _vow_cards: Dictionary = {}
var _research_status_lbl: Label
var _research_bar: ProgressBar
var _research_cards: Dictionary = {}

# Referencias de la pestaña Ascend (Prestigio)
var _epiphany_lbl: Label
var _reincarnate_info_lbl: Label
var _reincarnate_btn: Button
var _ascend_fill_rect: ColorRect
var _skill_cards: Dictionary = {}

# Referencias de la pestaña Trophies (Logros + Buff pasivo)
var _ach_summary_lbl: Label
var _ach_cards: Dictionary = {}

# Referencias de la pestaña Style
var _theme_buttons: Dictionary = {}
var _palette_buttons: Dictionary = {}
var _cozy_fog_btn: Button
var _save_status_lbl: Label
var _reset_save_btn: Button


## Construye toda la jerarquía de las 4 pestañas una única vez, conecta señales de `GameState` y aplica el estado inicial.
func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# El contenedor raíz ignora el mouse para no tapar los clics sobre la mesa 3D fuera del panel.
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()

	# Limitamos los refrescos por ticks de créditos (~6 Hz máx) para eliminar tirones de UI en endgame.
	GameState.credits_changed.connect(func(_c): _mark_dirty())
	GameState.upgrade_purchased.connect(func(_id, _l): refresh_all())
	GameState.tier_changed.connect(func(_i): refresh_all())
	GameState.tier_unlocked.connect(func(_m): refresh_all())
	GameState.shop_unlocked_changed.connect(_on_shop_unlocked)
	GameState.research_started.connect(func(_id): refresh_all())
	GameState.research_progress_changed.connect(_on_research_progress)
	GameState.research_completed.connect(func(_id):
		SfxSynth.play("buy", 0.03)
		refresh_all()
	)
	GameState.vows_changed.connect(func(): refresh_all())
	GameState.prestige_updated.connect(func(): refresh_all())
	GameState.reincarnated.connect(func(_c, _e):
		_cancel_ascend_hold()
		_reincarnate_confirm = false
		refresh_all()
	)
	GameState.cosmetic_changed.connect(func(): refresh_all())
	GameState.void_tables_changed.connect(func(): refresh_all())
	GameState.gallery_updated.connect(func(_n): _mark_dirty())
	GameState.achievement_unlocked.connect(func(_a): _mark_dirty())

	_apply_visibility()
	_select_tab("shop")
	refresh_all()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_cancel_ascend_hold()


## Aplica throttling a los refrescos marcados como sucios (`_dirty`) y avanza el ritual "Hold to Ascend" de 1s.
func _process(delta: float) -> void:
	if _ascend_holding:
		if not GameState.can_reincarnate() or _active_tab != "skills" or not _reincarnate_btn.is_visible_in_tree():
			_cancel_ascend_hold()
		else:
			_ascend_hold_sec += delta
			var ratio: float = clampf(_ascend_hold_sec / ASCEND_HOLD_DURATION, 0.0, 1.0)
			if _ascend_fill_rect != null:
				_ascend_fill_rect.anchor_right = ratio
				_ascend_fill_rect.visible = true
			if _ascend_hold_sec >= ASCEND_HOLD_DURATION:
				_cancel_ascend_hold()
				GameState.perform_reincarnation()

	if not _dirty:
		return
	_refresh_accum += delta
	if _refresh_accum >= REFRESH_THROTTLE_SEC:
		_refresh_accum = 0.0
		_dirty = false
		refresh_all()


func _cancel_ascend_hold() -> void:
	_ascend_holding = false
	_ascend_hold_sec = 0.0
	if _ascend_fill_rect != null:
		_ascend_fill_rect.anchor_right = 0.0
		_ascend_fill_rect.visible = false


func _mark_dirty() -> void:
	_dirty = true


## Construye el panel lateral, su cabecera, la barra de 4 pestañas, la tira de estadísticas y el botón flotante de reapertura.
func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -PANEL_WIDTH - 12.0
	_panel.offset_right = -12.0
	_panel.offset_top = 12.0
	_panel.offset_bottom = -92.0

	_panel.add_theme_stylebox_override("panel", UiTheme.make_panel_style("panel_wood_frame.png", 12.0, 12.0))
	add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	_panel.add_child(vbox)

	# Fila de cabecera
	var header := HBoxContainer.new()
	vbox.add_child(header)

	_header_title = Label.new()
	_header_title.text = "PUZZLE SHOP"
	_header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_title.add_theme_font_size_override("font_size", 17)
	_header_title.add_theme_color_override("font_color", Color(0.92, 0.84, 0.64))
	header.add_child(_header_title)

	var hide_btn := _make_flat_button("Hide ▶", Color(0.14, 0.20, 0.23))
	hide_btn.pressed.connect(func(): _set_open(false))
	header.add_child(hide_btn)

	# Barra de 4 pestañas (la divulgación progresiva oculta las pestañas bloqueadas sin reconstruir la barra)
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 4)
	vbox.add_child(tab_bar)

	var tab_specs: Array[Array] = [
		["shop", "Shop"],
		["research", "Research"],
		["skills", "Ascend"],
		["trophies", "Trophies"],
		["style", "Style"],
	]
	for spec in tab_specs:
		var tid: String = spec[0]
		var tlabel: String = spec[1]
		var tb := _make_flat_button(tlabel, Color(0.10, 0.15, 0.18))
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tb.add_theme_font_size_override("font_size", 11)
		tb.pressed.connect(func(): _select_tab(tid))
		tab_bar.add_child(tb)
		_tab_buttons[tid] = tb

	# Tira de métricas en vivo
	_stats_label = Label.new()
	_stats_label.add_theme_font_size_override("font_size", 11)
	_stats_label.add_theme_color_override("font_color", Color(0.68, 0.82, 0.80))
	_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_stats_label)

	vbox.add_child(UiTheme.make_wood_divider())

	# Construye las 5 páginas scrolleables de entrada y luego solo alterna `visible` al cambiar de pestaña.
	_tab_containers["shop"] = _build_shop_tab()
	_tab_containers["research"] = _build_research_tab()
	_tab_containers["skills"] = _build_skills_tab()
	_tab_containers["trophies"] = _build_achievements_tab()
	_tab_containers["style"] = _build_style_tab()

	for tid in ["shop", "research", "skills", "trophies", "style"]:
		var sc: Control = _tab_containers[tid]
		sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sc.visible = (tid == "shop")
		vbox.add_child(sc)

	# Pastilla flotante para volver a desplegar el panel cuando está colapsado
	_toggle_btn = _make_flat_button("◀ Shop", Color(0.11, 0.19, 0.21))
	_toggle_btn.anchor_left = 1.0
	_toggle_btn.anchor_right = 1.0
	_toggle_btn.anchor_top = 0.0
	_toggle_btn.anchor_bottom = 0.0
	_toggle_btn.offset_left = -106.0
	_toggle_btn.offset_right = -12.0
	_toggle_btn.offset_top = 14.0
	_toggle_btn.offset_bottom = 48.0
	_toggle_btn.visible = false
	_toggle_btn.pressed.connect(func(): _set_open(true))
	add_child(_toggle_btn)


## Crea un `ScrollContainer` vertical (sin scroll horizontal) con su `VBoxContainer` interno y devuelve ambos.
func _make_scroll_list() -> Array:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	return [scroll, list]


## Arma la pestaña `Shop`: tarjeta de próximo tamaño, bandeja de mejoras instantáneas, barra Buy 1/10/100/Max y ayudantes.
func _build_shop_tab() -> Control:
	var pair := _make_scroll_list()
	var scroll: ScrollContainer = pair[0]
	var list: VBoxContainer = pair[1]

	_tier_card = _build_tier_unlock_card()
	list.add_child(_tier_card)

	# Bandeja compacta de mejoras instantáneas de hitos (estilo Cookie Clicker arriba de los ayudantes)
	_upgrades_tray_box = VBoxContainer.new()
	_upgrades_tray_box.add_theme_constant_override("separation", 4)
	_upgrades_tray_box.visible = false
	list.add_child(_upgrades_tray_box)

	var up_hdr := Label.new()
	up_hdr.text = "UPGRADES (INSTANT)"
	up_hdr.add_theme_font_size_override("font_size", 10)
	up_hdr.add_theme_color_override("font_color", Color(0.54, 0.88, 0.90))
	_upgrades_tray_box.add_child(up_hdr)

	_upgrades_tray_grid = GridContainer.new()
	_upgrades_tray_grid.columns = 2
	_upgrades_tray_grid.add_theme_constant_override("h_separation", 5)
	_upgrades_tray_grid.add_theme_constant_override("v_separation", 5)
	_upgrades_tray_box.add_child(_upgrades_tray_grid)

	for rid in GameState.RESEARCH_ORDER:
		var rdef: Dictionary = GameState.RESEARCH_DEFS[rid]
		var ubtn := Button.new()
		ubtn.custom_minimum_size = Vector2(0, 36)
		ubtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ubtn.focus_mode = Control.FOCUS_NONE
		ubtn.clip_text = true
		ubtn.add_theme_font_size_override("font_size", 10)
		ubtn.tooltip_text = "%s\n%s" % [str(rdef["title"]), str(rdef["desc"])]
		ubtn.pressed.connect(func():
			if GameState.start_research(rid):
				SfxSynth.play("buy", 0.05)
		)
		_upgrades_tray_grid.add_child(ubtn)
		_upgrades_tray_btns[rid] = ubtn

	# Barra de compra en bloque (Buy: 1 | 10 | 100 | Max)
	var bulk_row := HBoxContainer.new()
	bulk_row.add_theme_constant_override("separation", 4)
	list.add_child(bulk_row)

	var bulk_lbl := Label.new()
	bulk_lbl.text = "Buy:"
	bulk_lbl.add_theme_font_size_override("font_size", 11)
	bulk_lbl.add_theme_color_override("font_color", Color(0.84, 0.82, 0.72))
	bulk_row.add_child(bulk_lbl)

	for bspec in [[1, "1"], [10, "10"], [100, "100"], [-1, "Max"]]:
		var qty_val: int = int(bspec[0])
		var qty_lbl: String = str(bspec[1])
		var bb := _make_flat_button(qty_lbl, Color(0.10, 0.15, 0.18))
		bb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bb.add_theme_font_size_override("font_size", 11)
		bb.pressed.connect(func(): _set_buy_qty(qty_val))
		bulk_row.add_child(bb)
		_bulk_buttons[qty_val] = bb

	for id in GameState.UPGRADE_ORDER:
		var card: Control = _build_upgrade_card(id)
		list.add_child(card)

	# Tarjeta teaser `???` estilo Cookie Clicker antes del primer Ascenso
	_teaser_card = _make_card_panel(Color(0.32, 0.28, 0.42))
	var tvb := VBoxContainer.new()
	tvb.add_theme_constant_override("separation", 2)
	_teaser_card.add_child(tvb)
	var ttitle := Label.new()
	ttitle.text = "???  (Puzzleverse Tables)"
	ttitle.add_theme_font_size_override("font_size", 13)
	ttitle.add_theme_color_override("font_color", Color(0.56, 0.52, 0.66))
	tvb.add_child(ttitle)
	var tdesc := Label.new()
	tdesc.text = "Reach 1,000 pieces and Ascend to reveal cosmic Hall Tables & multipliers."
	tdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tdesc.add_theme_font_size_override("font_size", 10)
	tdesc.add_theme_color_override("font_color", Color(0.46, 0.48, 0.54))
	tvb.add_child(tdesc)
	list.add_child(_teaser_card)

	return scroll


func _set_buy_qty(qty: int) -> void:
	_buy_qty = qty
	refresh_all()


## Arma la pestaña `Study` con las tarjetas de Play-Vows (Agon) arriba y la mesa de investigaciones temporizadas abajo.
func _build_research_tab() -> Control:
	var pair := _make_scroll_list()
	var scroll: ScrollContainer = pair[0]
	var list: VBoxContainer = pair[1]

	# --- Desafíos voluntarios ---
	var vow_hdr := Label.new()
	vow_hdr.text = "CHALLENGES (BONUS CREDITS & ★ STARS)"
	vow_hdr.add_theme_font_size_override("font_size", 11)
	vow_hdr.add_theme_color_override("font_color", Color(0.96, 0.84, 0.44))
	list.add_child(vow_hdr)

	_vow_status_lbl = Label.new()
	_vow_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_vow_status_lbl.add_theme_font_size_override("font_size", 10)
	_vow_status_lbl.add_theme_color_override("font_color", Color(0.76, 0.80, 0.72))
	list.add_child(_vow_status_lbl)

	for vid in GameState.VOW_ORDER:
		var vdef: Dictionary = GameState.VOW_DEFS[vid]
		var vcard := _make_card_panel(Color(0.92, 0.76, 0.34))
		list.add_child(vcard)
		var vvb := VBoxContainer.new()
		vvb.add_theme_constant_override("separation", 4)
		vcard.add_child(vvb)

		var vtop := HBoxContainer.new()
		vvb.add_child(vtop)

		var vtitle := Label.new()
		vtitle.text = str(vdef["title"])
		vtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vtitle.add_theme_font_size_override("font_size", 13)
		vtitle.add_theme_color_override("font_color", Color(0.98, 0.92, 0.76))
		vtop.add_child(vtitle)

		var vtag := Label.new()
		vtag.add_theme_font_size_override("font_size", 10)
		vtag.add_theme_color_override("font_color", Color(0.96, 0.82, 0.42))
		vtop.add_child(vtag)

		var vdesc := Label.new()
		vdesc.text = str(vdef["desc"])
		vdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vdesc.add_theme_font_size_override("font_size", 10)
		vdesc.add_theme_color_override("font_color", Color(0.72, 0.78, 0.76))
		vvb.add_child(vdesc)

		var vbtn := Button.new()
		vbtn.custom_minimum_size = Vector2(0, 26)
		vbtn.focus_mode = Control.FOCUS_NONE
		vbtn.pressed.connect(func(): GameState.toggle_vow(vid))
		vvb.add_child(vbtn)

		_vow_cards[vid] = {
			"tag_label": vtag,
			"button": vbtn,
		}

	list.add_child(HSeparator.new())

	var res_hdr := Label.new()
	res_hdr.text = "CRAFT & TECHNIQUE RESEARCH"
	res_hdr.add_theme_font_size_override("font_size", 11)
	res_hdr.add_theme_color_override("font_color", Color(0.54, 0.88, 0.90))
	list.add_child(res_hdr)

	# Cartel superior con el progreso de la investigación en curso
	var banner := PanelContainer.new()
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(0.065, 0.115, 0.135, 0.96)
	bsb.border_color = Color(0.32, 0.78, 0.82, 0.75)
	bsb.set_border_width_all(1)
	bsb.set_corner_radius_all(3)
	bsb.set_content_margin_all(8)
	banner.add_theme_stylebox_override("panel", bsb)
	list.add_child(banner)

	var bvb := VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 5)
	banner.add_child(bvb)

	_research_status_lbl = Label.new()
	_research_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_research_status_lbl.add_theme_font_size_override("font_size", 12)
	_research_status_lbl.add_theme_color_override("font_color", Color(0.84, 0.94, 0.92))
	bvb.add_child(_research_status_lbl)

	_research_bar = ProgressBar.new()
	_research_bar.min_value = 0.0
	_research_bar.max_value = 100.0
	_research_bar.value = 0.0
	_research_bar.custom_minimum_size = Vector2(0, 14)
	_research_bar.show_percentage = false
	_research_bar.visible = false
	bvb.add_child(_research_bar)

	for rid in GameState.RESEARCH_ORDER:
		var def: Dictionary = GameState.RESEARCH_DEFS[rid]
		var card := _make_card_panel(Color(0.34, 0.78, 0.84))
		list.add_child(card)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 4)
		card.add_child(vb)

		var top := HBoxContainer.new()
		vb.add_child(top)

		var title := Label.new()
		title.text = str(def["title"])
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.add_theme_font_size_override("font_size", 14)
		title.add_theme_color_override("font_color", Color(0.94, 0.94, 0.90))
		top.add_child(title)

		var dur_lbl := Label.new()
		dur_lbl.add_theme_font_size_override("font_size", 11)
		dur_lbl.add_theme_color_override("font_color", Color(0.58, 0.86, 0.88))
		top.add_child(dur_lbl)

		var desc := Label.new()
		desc.text = str(def["desc"])
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 11)
		desc.add_theme_color_override("font_color", Color(0.70, 0.78, 0.80))
		vb.add_child(desc)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 28)
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(func():
			if GameState.start_research(rid):
				SfxSynth.play("buy", 0.05)
		)
		vb.add_child(btn)

		_research_cards[rid] = {
			"panel": card,
			"dur_label": dur_lbl,
			"button": btn,
		}

	return scroll


## Arma la pestaña `Potlatch` con el altar de reencarnación y las tarjetas del árbol permanente de Epifanía.
func _build_skills_tab() -> Control:
	var pair := _make_scroll_list()
	var scroll: ScrollContainer = pair[0]
	var list: VBoxContainer = pair[1]

	# Tarjeta del altar de Prestigio / Reencarnación
	var altar := PanelContainer.new()
	var asb := StyleBoxFlat.new()
	asb.bg_color = Color(0.11, 0.075, 0.14, 0.96)
	asb.border_color = Color(0.78, 0.56, 0.98, 0.88)
	asb.border_width_left = 4
	asb.border_width_top = 1
	asb.border_width_right = 1
	asb.border_width_bottom = 1
	asb.set_corner_radius_all(3)
	asb.set_content_margin_all(9)
	altar.add_theme_stylebox_override("panel", asb)
	list.add_child(altar)

	var avb := VBoxContainer.new()
	avb.add_theme_constant_override("separation", 5)
	altar.add_child(avb)

	_epiphany_lbl = Label.new()
	_epiphany_lbl.add_theme_font_size_override("font_size", 15)
	_epiphany_lbl.add_theme_color_override("font_color", Color(0.90, 0.78, 1.0))
	avb.add_child(_epiphany_lbl)

	_reincarnate_info_lbl = Label.new()
	_reincarnate_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reincarnate_info_lbl.add_theme_font_size_override("font_size", 11)
	_reincarnate_info_lbl.add_theme_color_override("font_color", Color(0.80, 0.76, 0.88))
	avb.add_child(_reincarnate_info_lbl)

	_reincarnate_btn = Button.new()
	_reincarnate_btn.custom_minimum_size = Vector2(0, 34)
	_reincarnate_btn.focus_mode = Control.FOCUS_NONE
	_reincarnate_btn.clip_text = true
	_reincarnate_btn.add_theme_font_size_override("font_size", 12)
	_reincarnate_btn.button_down.connect(_on_ascend_button_down)
	_reincarnate_btn.button_up.connect(_cancel_ascend_hold)
	avb.add_child(_reincarnate_btn)

	# Barra de llenado embebida dentro del botón para el ritual "Hold to Ascend" (inspirado en A Dark Room).
	_ascend_fill_rect = ColorRect.new()
	_ascend_fill_rect.anchor_left = 0.0
	_ascend_fill_rect.anchor_right = 0.0
	_ascend_fill_rect.anchor_top = 0.0
	_ascend_fill_rect.anchor_bottom = 1.0
	_ascend_fill_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ascend_fill_rect.color = Color(0.92, 0.72, 1.0, 0.38)
	_ascend_fill_rect.visible = false
	_reincarnate_btn.add_child(_ascend_fill_rect)

	for sid in GameState.SKILL_ORDER:
		var def: Dictionary = GameState.SKILL_DEFS[sid]
		var card := _make_card_panel(Color(0.74, 0.52, 0.96))
		list.add_child(card)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 4)
		card.add_child(vb)

		var top := HBoxContainer.new()
		vb.add_child(top)

		var name_lbl := Label.new()
		name_lbl.text = str(def["title"])
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_size_override("font_size", 14)
		name_lbl.add_theme_color_override("font_color", Color(0.95, 0.92, 0.98))
		top.add_child(name_lbl)

		var lvl_lbl := Label.new()
		lvl_lbl.add_theme_font_size_override("font_size", 12)
		lvl_lbl.add_theme_color_override("font_color", Color(0.84, 0.66, 0.98))
		top.add_child(lvl_lbl)

		var desc := Label.new()
		desc.text = str(def["desc"])
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 11)
		desc.add_theme_color_override("font_color", Color(0.72, 0.76, 0.82))
		vb.add_child(desc)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 28)
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(func():
			if GameState.buy_skill(sid):
				SfxSynth.play("buy", 0.04)
		)
		vb.add_child(btn)

		_skill_cards[sid] = {
			"level_label": lvl_lbl,
			"button": btn,
		}

	return scroll


## Arma la pestaña `Trophies` con el resumen del buff pasivo global y la lista de logros bloqueados/desbloqueados.
func _build_achievements_tab() -> Control:
	var pair := _make_scroll_list()
	var scroll: ScrollContainer = pair[0]
	var list: VBoxContainer = pair[1]

	var banner := _make_card_panel(Color(0.94, 0.78, 0.34))
	list.add_child(banner)
	var bvb := VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 4)
	banner.add_child(bvb)

	var hdr := Label.new()
	hdr.text = "ACHIEVEMENTS & PASSIVE BUFF"
	hdr.add_theme_font_size_override("font_size", 12)
	hdr.add_theme_color_override("font_color", Color(0.98, 0.86, 0.44))
	bvb.add_child(hdr)

	_ach_summary_lbl = Label.new()
	_ach_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ach_summary_lbl.add_theme_font_size_override("font_size", 11)
	_ach_summary_lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.88))
	bvb.add_child(_ach_summary_lbl)

	for aid in GameState.ACHIEVEMENT_ORDER:
		var card := _make_card_panel(Color(0.45, 0.48, 0.50))
		list.add_child(card)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		card.add_child(hb)

		var badge_lbl := Label.new()
		badge_lbl.custom_minimum_size = Vector2(40, 32)
		badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge_lbl.add_theme_font_size_override("font_size", 12)
		hb.add_child(badge_lbl)

		var vb := VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_theme_constant_override("separation", 2)
		hb.add_child(vb)

		var title_lbl := Label.new()
		title_lbl.add_theme_font_size_override("font_size", 13)
		vb.add_child(title_lbl)

		var desc_lbl := Label.new()
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_font_size_override("font_size", 10)
		vb.add_child(desc_lbl)

		_ach_cards[aid] = {
			"panel": card,
			"badge_label": badge_lbl,
			"title_label": title_lbl,
			"desc_label": desc_lbl,
		}

	return scroll


## Arma la pestaña `Style` con temas de mesa, paletas de aura para helpers y controles de guardado manual/borrado.
func _build_style_tab() -> Control:
	var pair := _make_scroll_list()
	var scroll: ScrollContainer = pair[0]
	var list: VBoxContainer = pair[1]

	var th_hdr := Label.new()
	th_hdr.text = "TABLE FELT THEMES (Permanent)"
	th_hdr.add_theme_font_size_override("font_size", 12)
	th_hdr.add_theme_color_override("font_color", Color(0.92, 0.84, 0.62))
	list.add_child(th_hdr)

	for tid in GameState.TABLE_THEME_ORDER:
		var def: Dictionary = GameState.TABLE_THEMES[tid]
		var row_card := _make_card_panel(def["trim"])
		list.add_child(row_card)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		row_card.add_child(hb)

		var swatch := ColorRect.new()
		swatch.color = def["center"]
		swatch.custom_minimum_size = Vector2(24, 24)
		hb.add_child(swatch)

		var lbl := Label.new()
		lbl.text = str(def["title"])
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", Color(0.92, 0.92, 0.88))
		hb.add_child(lbl)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(118, 28)
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(func():
			if GameState.buy_or_equip_table_theme(tid):
				SfxSynth.play("buy", 0.03)
		)
		hb.add_child(btn)
		_theme_buttons[tid] = btn

	list.add_child(HSeparator.new())

	var pal_hdr := Label.new()
	pal_hdr.text = "HELPER AURA PALETTES (Permanent)"
	pal_hdr.add_theme_font_size_override("font_size", 12)
	pal_hdr.add_theme_color_override("font_color", Color(0.92, 0.84, 0.62))
	list.add_child(pal_hdr)

	for pid in GameState.HELPER_PALETTE_ORDER:
		var def: Dictionary = GameState.HELPER_PALETTES[pid]
		var row_card := _make_card_panel(def["tint"])
		list.add_child(row_card)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		row_card.add_child(hb)

		var swatch := ColorRect.new()
		swatch.color = def["tint"]
		swatch.custom_minimum_size = Vector2(24, 24)
		hb.add_child(swatch)

		var lbl := Label.new()
		lbl.text = str(def["title"])
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 13)
		lbl.add_theme_color_override("font_color", Color(0.92, 0.92, 0.88))
		hb.add_child(lbl)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(118, 28)
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(func():
			if GameState.buy_or_equip_helper_palette(pid):
				SfxSynth.play("buy", 0.03)
		)
		hb.add_child(btn)
		_palette_buttons[pid] = btn

	list.add_child(UiTheme.make_wood_divider())

	var fog_card := _make_card_panel(Color(0.46, 0.36, 0.68))
	list.add_child(fog_card)
	var fhb := HBoxContainer.new()
	fhb.add_theme_constant_override("separation", 8)
	fog_card.add_child(fhb)
	var flbl := Label.new()
	flbl.text = "Void / Warp Fog"
	flbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flbl.add_theme_font_size_override("font_size", 13)
	flbl.add_theme_color_override("font_color", Color(0.92, 0.90, 0.96))
	fhb.add_child(flbl)
	_cozy_fog_btn = Button.new()
	_cozy_fog_btn.custom_minimum_size = Vector2(142, 28)
	_cozy_fog_btn.focus_mode = Control.FOCUS_NONE
	_cozy_fog_btn.add_theme_font_size_override("font_size", 11)
	_cozy_fog_btn.pressed.connect(func():
		GameState.set_cozy_fog_enabled(not GameState.cozy_fog_enabled)
	)
	fhb.add_child(_cozy_fog_btn)

	list.add_child(UiTheme.make_wood_divider())

	var save_card := _make_card_panel(Color(0.36, 0.42, 0.46))
	list.add_child(save_card)
	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 6)
	save_card.add_child(svb)

	_save_status_lbl = Label.new()
	_save_status_lbl.text = "Auto-Save active (saves every 15s & on milestones)."
	_save_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_save_status_lbl.add_theme_font_size_override("font_size", 11)
	_save_status_lbl.add_theme_color_override("font_color", Color(0.70, 0.78, 0.80))
	svb.add_child(_save_status_lbl)

	var save_row := HBoxContainer.new()
	save_row.add_theme_constant_override("separation", 6)
	svb.add_child(save_row)

	var save_now := _make_flat_button("Save Now", Color(0.14, 0.28, 0.26))
	save_now.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_now.pressed.connect(func():
		if SaveManager.save_game():
			_save_status_lbl.text = "Saved progress to disk!"
	)
	save_row.add_child(save_now)

	_reset_save_btn = _make_flat_button("Reset Save", Color(0.34, 0.14, 0.14))
	_reset_save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reset_save_btn.pressed.connect(_on_reset_save_pressed)
	save_row.add_child(_reset_save_btn)

	return scroll


func _make_card_panel(accent: Color) -> PanelContainer:
	var card := PanelContainer.new()
	# Tinta sutil del acento sobre la tarjeta texturizada de pizarra (`assets/ui/card_slate_bg.png`).
	var tint: Color = Color(1.0, 1.0, 1.0, 1.0).lerp(accent.lightened(0.25), 0.14)
	card.add_theme_stylebox_override("panel", UiTheme.make_panel_style("card_slate_bg.png", 8.0, 8.0, tint))
	return card


## Construye la tarjeta destacada para comprar la licencia del siguiente tamaño de puzzle (o mostrar el tope de acto).
func _build_tier_unlock_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", UiTheme.make_panel_style("card_gold_bg.png", 8.0, 9.0))

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	card.add_child(vb)

	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 8)
	vb.add_child(hdr_row)

	var p_icon := TextureRect.new()
	p_icon.texture = UiTheme.get_texture("icon_puzzleverse.png")
	p_icon.visible = p_icon.texture != null
	p_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	p_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	p_icon.custom_minimum_size = Vector2(28, 28)
	hdr_row.add_child(p_icon)

	_tier_title_lbl = Label.new()
	_tier_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tier_title_lbl.add_theme_font_size_override("font_size", 14)
	_tier_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.86, 0.44))
	hdr_row.add_child(_tier_title_lbl)

	_tier_desc_lbl = Label.new()
	_tier_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tier_desc_lbl.add_theme_font_size_override("font_size", 11)
	_tier_desc_lbl.add_theme_color_override("font_color", Color(0.84, 0.82, 0.72))
	vb.add_child(_tier_desc_lbl)

	_tier_buy_btn = Button.new()
	_tier_buy_btn.custom_minimum_size = Vector2(0, 30)
	_tier_buy_btn.focus_mode = Control.FOCUS_NONE
	_tier_buy_btn.clip_text = true
	_tier_buy_btn.add_theme_font_size_override("font_size", 12)
	_tier_buy_btn.pressed.connect(_on_buy_tier_pressed)
	vb.add_child(_tier_buy_btn)
	return card


## Crea la tarjeta de una mejora de tienda con su ícono 64x64 editable (`assets/ui/icon_<id>.png`) y guarda referencias en `_cards`.
func _build_upgrade_card(id: String) -> Control:
	var def: Dictionary = GameState.UPGRADE_DEFS[id]
	var accent: Color = def["accent"]
	var card := _make_card_panel(accent)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	card.add_child(vb)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	vb.add_child(top_row)

	var icon_box := PanelContainer.new()
	icon_box.add_theme_stylebox_override("panel", UiTheme.make_panel_style("icon_frame.png", 6.0, 3.0))
	var icon_rect := TextureRect.new()
	icon_rect.texture = UiTheme.get_upgrade_icon(id)
	icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon_rect.custom_minimum_size = Vector2(36, 36)
	icon_box.add_child(icon_rect)
	icon_box.visible = icon_rect.texture != null
	top_row.add_child(icon_box)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 1)
	top_row.add_child(title_col)

	var name_row := HBoxContainer.new()
	title_col.add_child(name_row)

	var name_lbl := Label.new()
	name_lbl.text = str(def["title"])
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", Color(0.94, 0.94, 0.90))
	name_row.add_child(name_lbl)

	var lvl_lbl := Label.new()
	lvl_lbl.add_theme_font_size_override("font_size", 12)
	lvl_lbl.add_theme_color_override("font_color", accent.lightened(0.2))
	name_row.add_child(lvl_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = str(def["desc"])
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_font_size_override("font_size", 11)
	desc_lbl.add_theme_color_override("font_color", Color(0.68, 0.76, 0.78))
	title_col.add_child(desc_lbl)

	var buy_btn := Button.new()
	buy_btn.custom_minimum_size = Vector2(0, 29)
	buy_btn.focus_mode = Control.FOCUS_NONE
	buy_btn.clip_text = true
	buy_btn.add_theme_font_size_override("font_size", 12)
	buy_btn.pressed.connect(func(): _on_buy_pressed(id))
	vb.add_child(buy_btn)

	_cards[id] = {
		"panel": card,
		"level_label": lvl_lbl,
		"buy_button": buy_btn,
		"accent": accent,
	}
	return card


func _make_flat_button(text_str: String, bg_col: Color) -> Button:
	var btn := Button.new()
	btn.text = text_str
	btn.focus_mode = Control.FOCUS_NONE
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg_col
	normal.border_color = Color(0.42, 0.36, 0.24, 0.8)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(3)
	normal.set_content_margin_all(5)
	var hover := normal.duplicate()
	hover.bg_color = bg_col.lightened(0.14)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_color_override("font_color", Color(0.92, 0.90, 0.82))
	return btn


## Cambia la pestaña activa, limpia confirmaciones pendientes para evitar clics accidentales y refresca solo la pestaña visible.
func _select_tab(tid: String) -> void:
	_active_tab = tid
	_cancel_ascend_hold()
	_reincarnate_confirm = false
	_reset_save_confirm = false
	for k in _tab_containers.keys():
		(_tab_containers[k] as Control).visible = (k == tid)
	match tid:
		"shop": _header_title.text = "PUZZLE SHOP"
		"research": _header_title.text = "CHALLENGES & UPGRADES"
		"skills": _header_title.text = "ASCEND & PERKS"
		"trophies": _header_title.text = "TROPHIES & BUFFS"
		"style": _header_title.text = "TABLE STYLE"
	_refresh_tab_bar()
	refresh_all()


## Aplica divulgación progresiva a la barra de pestañas y marca `Study` con `●` (estudiando) o `★` (voto activo).
func _refresh_tab_bar() -> void:
	# La pestaña Study se habilita ni bien abre el Atelier para que puedas tomar votos desde el Acto I.
	var show_research: bool = GameState.shop_unlocked
	var show_skills: bool = GameState.has_conquered_1000 or GameState.reincarnation_count > 0 or GameState.epiphany > 0

	(_tab_buttons["research"] as Control).visible = show_research
	(_tab_buttons["skills"] as Control).visible = show_skills

	# Si la pestaña abierta se ocultó (por ejemplo tras un Reset Save), volvemos a Shop.
	if (_active_tab == "research" and not show_research) or (_active_tab == "skills" and not show_skills):
		_active_tab = "shop"
		for k in _tab_containers.keys():
			(_tab_containers[k] as Control).visible = (k == "shop")

	# Pips de disponibilidad en pestañas para no tener que entrar a revisar manualmente si hay algo comprable.
	var shop_can_buy: bool = GameState.can_afford_next_tier()
	if not shop_can_buy:
		for uid in GameState.UPGRADE_ORDER:
			if GameState.can_afford(uid):
				shop_can_buy = true
				break
	(_tab_buttons["shop"] as Button).text = "Shop ●" if (shop_can_buy and _active_tab != "shop") else "Shop"

	var res_btn: Button = _tab_buttons["research"]
	var res_can_buy: bool = false
	for rid in GameState.RESEARCH_ORDER:
		if GameState.can_start_research(rid):
			res_can_buy = true
			break
	var vow_cnt: int = GameState.get_intact_vow_count()
	if res_can_buy and _active_tab != "research":
		res_btn.text = "Research ●"
	elif vow_cnt > 0:
		res_btn.text = "Research ★"
	else:
		res_btn.text = "Research"

	var asc_btn: Button = _tab_buttons["skills"]
	var asc_ready: bool = GameState.can_reincarnate()
	if not asc_ready:
		for sid in GameState.SKILL_ORDER:
			if GameState.can_buy_skill(sid):
				asc_ready = true
				break
	asc_btn.text = "Ascend ●" if (asc_ready and _active_tab != "skills") else "Ascend"

	for tid in _tab_buttons.keys():
		var b: Button = _tab_buttons[tid]
		var is_cur: bool = (tid == _active_tab)
		var bg_col: Color = Color(0.22, 0.34, 0.34) if is_cur else Color(0.09, 0.13, 0.16)
		if tid == "skills" and is_cur:
			bg_col = Color(0.32, 0.20, 0.44)
		_style_buy_button(
			b,
			bg_col,
			Color(0.99, 0.94, 0.78) if is_cur else Color(0.76, 0.80, 0.80),
			Color(0.90, 0.76, 0.38) if is_cur else Color(0.32, 0.30, 0.24)
		)


func _set_open(open: bool) -> void:
	_is_open = open
	if not open:
		_cancel_ascend_hold()
	_apply_visibility()


func _apply_visibility() -> void:
	if not GameState.shop_unlocked:
		_panel.visible = false
		_toggle_btn.visible = false
		return
	_panel.visible = _is_open
	_toggle_btn.visible = not _is_open


## Despliega el panel con un fade-in suave la primera vez que se desbloquea el Atelier.
func _on_shop_unlocked(unlocked: bool) -> void:
	if unlocked:
		_is_open = true
		_apply_visibility()
		_panel.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(_panel, "modulate:a", 1.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		refresh_all()
	else:
		_apply_visibility()


func _pulse_button(btn: Button) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	if btn.has_meta("_pulse_tw"):
		var old_tw: Tween = btn.get_meta("_pulse_tw") as Tween
		if old_tw != null and old_tw.is_valid():
			old_tw.kill()
	btn.pivot_offset = btn.size * 0.5
	var tw := btn.create_tween()
	btn.set_meta("_pulse_tw", tw)
	tw.tween_property(btn, "scale", Vector2(0.96, 0.96), 0.04)
	tw.tween_property(btn, "scale", Vector2.ONE, 0.06).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _format_eta(cost: BigNumber) -> String:
	if GameState.credits.gte(cost):
		return ""
	var cps: BigNumber = GameState.get_credits_per_sec()
	if cps.is_zero():
		return ""
	var rem: BigNumber = cost.sub(GameState.credits)
	var secs: float = rem.div(cps).to_float()
	if secs <= 0.5 or secs > 356400.0: # > 99h no aporta mostrar ETA
		return ""
	if secs < 60.0:
		return " (~%ds)" % int(ceil(secs))
	if secs < 3600.0:
		return " (~%dm %ds)" % [int(secs / 60.0), int(fmod(secs, 60.0))]
	return " (~%dh)" % int(round(secs / 3600.0))


func _on_buy_pressed(id: String) -> void:
	if GameState.buy_upgrade_bulk(id, _buy_qty) > 0:
		SfxSynth.play("buy", 0.04)
		if _cards.has(id):
			_pulse_button(_cards[id]["buy_button"])


func _on_buy_tier_pressed() -> void:
	if not GameState.has_next_tier_to_unlock() and not GameState.is_void_era_unlocked() and GameState.can_reincarnate():
		_select_tab("skills")
		return
	if GameState.buy_next_tier_unlock():
		SfxSynth.play("buy", 0.02)
		_pulse_button(_tier_buy_btn)


func _on_ascend_button_down() -> void:
	if not GameState.can_reincarnate():
		return
	_ascend_holding = true
	_ascend_hold_sec = 0.0


## Mantiene compatibilidad para tests o clics directos mientras el usuario disfruta el ritual Hold-to-Ascend.
func _on_reincarnate_pressed() -> void:
	if not GameState.can_reincarnate():
		return
	GameState.perform_reincarnation()


## Borra el guardado tras pedir una segunda confirmación explícita en el mismo botón.
func _on_reset_save_pressed() -> void:
	if not _reset_save_confirm:
		_reset_save_confirm = true
		_reset_save_btn.text = "Confirm Wipe?"
		return
	_reset_save_confirm = false
	_reset_save_btn.text = "Reset Save"
	_buy_qty = 1
	_select_tab("shop")
	request_reset_save.emit()


## Actualiza la barra y el tiempo restante de la investigación activa sin refrescar el resto del panel.
func _on_research_progress(rid: String, elapsed: float, duration: float) -> void:
	if _research_bar == null or _research_status_lbl == null:
		return
	var title: String = str(GameState.RESEARCH_DEFS.get(rid, {}).get("title", rid))
	var rem: float = maxf(duration - elapsed, 0.0)
	_research_status_lbl.text = "Studying: %s  (%.1fs left)" % [title, rem]
	_research_bar.value = clampf((elapsed / maxf(duration, 0.01)) * 100.0, 0.0, 100.0)


## Sincroniza visibilidad, barra de pestañas, tira superior de stats y actualiza únicamente la pestaña activa in-place.
func refresh_all() -> void:
	_apply_visibility()
	_refresh_tab_bar()

	var spd: float = GameState.get_agent_speed_multiplier()
	var mode_tag: String = "  |  Blink: ON" if GameState.is_teleport_mode_active() else ""
	var line1: String = "Per Piece: %s Cr  |  Speed: %.2fx%s" % [GameState.get_piece_credit_value().format(1), spd, mode_tag]
	var line2: String = "Gallery Bonus: x%.2f" % GameState.get_gallery_credit_multiplier()
	if GameState.get_upgrade_level("void_table") > 0:
		line2 += "  |  Hall Tables: %s (+%s Cr/s)" % [
			GameState.get_virtual_hall_table_count().format(1),
			GameState.get_hall_credits_per_sec().format(1),
		]
	_stats_label.text = line1 + "\n" + line2

	match _active_tab:
		"shop":
			_refresh_shop_tab()
		"research":
			_refresh_research_tab()
		"skills":
			_refresh_skills_tab()
		"trophies":
			_refresh_achievements_tab()
		"style":
			_refresh_style_tab()


## Actualiza la tarjeta de próximo tamaño y los costos/visibilidad/niveles de cada mejora en la pestaña `Shop`.
func _refresh_shop_tab() -> void:
	if GameState.has_next_tier_to_unlock():
		var next_idx: int = GameState.unlocked_tier_max + 1
		var next_t: Dictionary = GameState.get_tier(next_idx)
		var next_bn: BigNumber = GameState.get_tier_piece_count(next_idx)
		var mult: float = float(next_t["reward_mult"])
		var cost_bn: BigNumber = GameState.get_next_tier_unlock_cost()
		var can_buy_tier: bool = GameState.can_afford_next_tier()
		var is_grand: bool = int(next_t["mode"]) == GameState.PuzzleMode.SWARM_MACRO
		_tier_title_lbl.text = "NEXT SIZE: %s (%s pcs)" % [str(next_t["name"]), next_bn.format(1)]
		if is_grand:
			_tier_desc_lbl.text = "Grand-Scale Edition! Solve the full uncropped painting cleanly at 10x10 scale on Table #1 (%.0fx Cr/link)!" % mult
		else:
			_tier_desc_lbl.text = "Buy license to unlock %dx%d puzzles with %.1fx base Credit value per connection!" % [int(next_t["cols"]), int(next_t["rows"]), mult]
		var eta_tier: String = "" if can_buy_tier else _format_eta(cost_bn)
		_tier_buy_btn.text = "Unlock Size  —  %s Cr%s" % [cost_bn.format(1), eta_tier]
		_tier_buy_btn.disabled = not can_buy_tier
		if can_buy_tier:
			_style_buy_button(_tier_buy_btn, Color(0.42, 0.32, 0.08), Color(1.0, 0.96, 0.80), Color(0.96, 0.80, 0.34))
		else:
			_style_buy_button(_tier_buy_btn, Color(0.11, 0.11, 0.09), Color(0.54, 0.52, 0.44), Color(0.32, 0.28, 0.18))
	elif not GameState.is_void_era_unlocked():
		if GameState.can_reincarnate():
			_tier_title_lbl.text = "READY FOR THE PUZZLEVERSE!"
			_tier_desc_lbl.text = "You beat 1,000 pieces! Ascend now to unlock Hall Tables, permanent perks, and cosmic 10K -> 1e20 puzzles!"
			_tier_buy_btn.text = "ENTER THE PUZZLEVERSE!  →"
			_tier_buy_btn.disabled = false
			_style_buy_button(_tier_buy_btn, Color(0.36, 0.18, 0.54), Color(1.0, 0.96, 1.0), Color(0.84, 0.58, 1.0))
		else:
			_tier_title_lbl.text = "ENTER THE PUZZLEVERSE (1,000 PCS)"
			_tier_desc_lbl.text = "Finish a 1,000-piece puzzle to unlock Ascension, Hall Tables & cosmic 10K -> 1e20 puzzles!"
			_tier_buy_btn.text = "BEAT 1,000 PCS TO ENTER THE PUZZLEVERSE"
			_tier_buy_btn.disabled = true
			_style_buy_button(_tier_buy_btn, Color(0.16, 0.12, 0.22), Color(0.76, 0.66, 0.90), Color(0.46, 0.34, 0.62))
	else:
		_tier_title_lbl.text = "MAX PUZZLE SIZE UNLOCKED (1e20 PCS)"
		_tier_desc_lbl.text = "All cosmic editions unlocked! Expand your Hall Tables and earn ★ Challenge Stars in the Gallery."
		_tier_buy_btn.text = "MAX TIER REACHED"
		_tier_buy_btn.disabled = true
		_style_buy_button(_tier_buy_btn, Color(0.12, 0.16, 0.18), Color(0.5, 0.55, 0.58))

	# Refresca bandeja de mejoras instantáneas disponibles en la parte superior del Shop
	var visible_upgrades: int = 0
	for rid in GameState.RESEARCH_ORDER:
		if not _upgrades_tray_btns.has(rid):
			continue
		var ubtn: Button = _upgrades_tray_btns[rid]
		var show_u: bool = (not GameState.has_research(rid)) and GameState.is_research_unlocked(rid)
		ubtn.visible = show_u
		if not show_u:
			continue
		visible_upgrades += 1
		var rdef: Dictionary = GameState.RESEARCH_DEFS[rid]
		var rcost: BigNumber = GameState.get_research_cost(rid)
		var can_u: bool = GameState.can_start_research(rid)
		ubtn.text = "%s\n%s Cr" % [str(rdef["title"]), rcost.format(1)]
		ubtn.disabled = not can_u
		if can_u:
			_style_buy_button(ubtn, Color(0.14, 0.34, 0.36), Color(0.98, 0.96, 0.86), Color(0.42, 0.88, 0.92))
		else:
			_style_buy_button(ubtn, Color(0.08, 0.11, 0.13), Color(0.48, 0.54, 0.56), Color(0.22, 0.28, 0.32))
	if _upgrades_tray_box != null:
		_upgrades_tray_box.visible = visible_upgrades > 0

	# Refresca botones de compra en bloque (1 / 10 / 100 / Max)
	for q in _bulk_buttons.keys():
		var bb: Button = _bulk_buttons[q]
		var sel: bool = (int(q) == _buy_qty)
		_style_buy_button(
			bb,
			Color(0.24, 0.38, 0.36) if sel else Color(0.09, 0.13, 0.16),
			Color(0.99, 0.95, 0.78) if sel else Color(0.72, 0.78, 0.78),
			Color(0.92, 0.78, 0.36) if sel else Color(0.28, 0.32, 0.34)
		)

	for id in GameState.UPGRADE_ORDER:
		if not _cards.has(id):
			continue
		var refs: Dictionary = _cards[id]
		var card_panel: Control = refs["panel"]
		var vis: bool = GameState.is_upgrade_visible(id)
		card_panel.visible = vis
		if not vis:
			continue

		var lvl: int = GameState.get_upgrade_level(id)
		var max_lvl: int = int(GameState.UPGRADE_DEFS[id]["max_level"])
		var lvl_lbl: Label = refs["level_label"]
		var btn: Button = refs["buy_button"]
		var accent: Color = refs["accent"]

		if id == GameCatalog.UpgradeId.AUTO_CURSOR:
			var next_ms: int = GameState.get_next_hand_milestone()
			var ms_mult: float = GameState.get_hand_milestone_multiplier()
			var ms_tag: String = (" · 2x@%d" % next_ms) if next_ms > 0 else (" · %.0fx!" % ms_mult)
			lvl_lbl.text = "Owned: %d%s" % [lvl, ms_tag]
		else:
			lvl_lbl.text = ("Owned: %d / %d" % [lvl, max_lvl]) if max_lvl > 0 else ("Owned: %d" % lvl)
		var maxed: bool = GameState.is_upgrade_maxed(id)

		if maxed:
			btn.text = "MAXED"
			btn.disabled = true
			_style_buy_button(btn, Color(0.12, 0.16, 0.18), Color(0.5, 0.55, 0.58))
		else:
			var max_n: int = GameState.get_max_affordable_count(id) if _buy_qty <= 0 else 0
			var eff_qty: int = _buy_qty
			if _buy_qty <= 0:
				eff_qty = maxi(max_n, 1)
			elif max_lvl > 0:
				eff_qty = mini(_buy_qty, maxi(max_lvl - lvl, 1))
			var cost_bn: BigNumber = GameState.get_bulk_upgrade_cost(id, eff_qty)
			var affordable: bool = (max_n > 0) if _buy_qty <= 0 else GameState.credits.gte(cost_bn)
			var eta_str: String = "" if affordable else _format_eta(cost_bn)
			if _buy_qty <= 0:
				btn.text = ("Buy Max (x%d)  —  %s Cr" % [max_n, cost_bn.format(1)]) if max_n > 0 else ("Buy Max (x0)  —  %s Cr%s" % [cost_bn.format(1), eta_str])
			elif eff_qty == 1:
				btn.text = "Hire / Buy  —  %s Cr%s" % [cost_bn.format(1), eta_str]
			else:
				btn.text = "Buy x%d  —  %s Cr%s" % [eff_qty, cost_bn.format(1), eta_str]
			btn.disabled = not affordable
			if affordable:
				_style_buy_button(btn, accent.darkened(0.55), Color(0.98, 0.95, 0.84), accent)
			else:
				_style_buy_button(btn, Color(0.08, 0.11, 0.13), Color(0.46, 0.52, 0.54), Color(0.2, 0.25, 0.28))

	if _teaser_card != null:
		_teaser_card.visible = (not GameState.is_void_era_unlocked()) and GameState.unlocked_tier_max >= 2


## Actualiza el estado de cada Play-Vow (intacto/en cola/disponible) y el avance/requisitos de las investigaciones en `Study`.
func _refresh_research_tab() -> void:
	# Actualiza Desafíos voluntarios
	if _vow_status_lbl != null:
		var intact: int = GameState.get_intact_vow_count()
		if intact > 0:
			var bonus_pct: int = int(round((GameState.get_active_vow_credit_multiplier() - 1.0) * 100.0))
			_vow_status_lbl.text = "Active on this puzzle: %d challenge(s) active (+%d%% completion Cr · ★ Star on finish)." % [intact, bonus_pct]
		else:
			_vow_status_lbl.text = "Toggle optional Challenges for your next painting to earn bonus Credits and permanent Gallery ★ Stars."

	for vid in GameState.VOW_ORDER:
		if not _vow_cards.has(vid):
			continue
		var vrefs: Dictionary = _vow_cards[vid]
		var vtag: Label = vrefs["tag_label"]
		var vbtn: Button = vrefs["button"]
		var selected: bool = GameState.is_vow_selected(vid)
		var intact_now: bool = GameState.is_vow_active_and_intact(vid)
		var bonus_pct: int = int(round(float(GameState.VOW_DEFS[vid]["credit_bonus"]) * 100.0))
		if intact_now:
			vtag.text = "ACTIVE ★ (+%d%%)" % bonus_pct
			vbtn.text = "Challenge Active (Click to Cancel)"
			_style_buy_button(vbtn, Color(0.42, 0.30, 0.08), Color(1.0, 0.96, 0.80), Color(0.96, 0.80, 0.34))
		elif selected:
			vtag.text = "QUEUED (+%d%%)" % bonus_pct
			vbtn.text = "Queued for Next Painting ✓"
			_style_buy_button(vbtn, Color(0.24, 0.28, 0.14), Color(0.94, 0.94, 0.78), Color(0.76, 0.70, 0.34))
		else:
			vtag.text = "+%d%% Cr" % bonus_pct
			vbtn.text = "Enable Challenge"
			_style_buy_button(vbtn, Color(0.11, 0.15, 0.17), Color(0.86, 0.88, 0.84), Color(0.36, 0.34, 0.26))

	_research_status_lbl.text = "Instant Milestone Upgrades — unlock smarter helper techniques immediately (also shown in Shop)."
	_research_bar.visible = false

	for rid in GameState.RESEARCH_ORDER:
		if not _research_cards.has(rid):
			continue
		var refs: Dictionary = _research_cards[rid]
		var def: Dictionary = GameState.RESEARCH_DEFS[rid]
		var dur_lbl: Label = refs["dur_label"]
		var btn: Button = refs["button"]
		dur_lbl.text = "INSTANT"

		if GameState.has_research(rid):
			btn.text = "UNLOCKED ✓"
			btn.disabled = true
			_style_buy_button(btn, Color(0.10, 0.24, 0.20), Color(0.66, 0.96, 0.82), Color(0.28, 0.68, 0.54))
		elif not GameState.is_research_unlocked(rid):
			var reqs: Array = def.get("requires", [])
			var req_name: String = str(GameState.RESEARCH_DEFS.get(str(reqs[0]), {}).get("title", "Previous")) if not reqs.is_empty() else "Locked"
			btn.text = "Requires: %s" % req_name
			btn.disabled = true
			_style_buy_button(btn, Color(0.08, 0.10, 0.12), Color(0.48, 0.52, 0.56))
		else:
			var cost_bn: BigNumber = GameState.get_research_cost(rid)
			var can_start: bool = GameState.can_start_research(rid)
			btn.text = "Unlock  —  %s Cr" % cost_bn.format(1)
			btn.disabled = not can_start
			if can_start:
				_style_buy_button(btn, Color(0.14, 0.34, 0.36), Color(0.98, 0.96, 0.86), Color(0.36, 0.82, 0.86))
			else:
				_style_buy_button(btn, Color(0.08, 0.11, 0.13), Color(0.46, 0.52, 0.54))


## Actualiza el contador de logros, el buff pasivo global y el estado desbloqueado/oculto de cada trofeo.
func _refresh_achievements_tab() -> void:
	var unlocked_cnt: int = GameState.get_achievement_count()
	var total_cnt: int = GameState.ACHIEVEMENT_ORDER.size()
	var pct: int = int(round((float(unlocked_cnt) / float(maxi(total_cnt, 1))) * 100.0))
	var cr_bonus_pct: int = int(round((GameState.get_achievement_credit_multiplier() - 1.0) * 100.0))
	var spd_bonus_pct: float = (GameState.get_achievement_speed_multiplier() - 1.0) * 100.0
	_ach_summary_lbl.text = (
		"Unlocked: %d / %d (%d%%)\nPermanent Passive Buff: +%d%% Credits/piece  ·  +%.1f%% Helper Speed\n(Each achievement permanently boosts your entire game!)"
		% [unlocked_cnt, total_cnt, pct, cr_bonus_pct, spd_bonus_pct]
	)

	for aid in GameState.ACHIEVEMENT_ORDER:
		if not _ach_cards.has(aid):
			continue
		var refs: Dictionary = _ach_cards[aid]
		var unlocked: bool = GameState.is_achievement_unlocked(aid)
		var def: Dictionary = GameState.ACHIEVEMENT_DEFS[aid]
		var badge_lbl: Label = refs["badge_label"]
		var title_lbl: Label = refs["title_label"]
		var desc_lbl: Label = refs["desc_label"]
		if unlocked:
			badge_lbl.text = "[%s]" % str(def.get("badge", "★"))
			badge_lbl.add_theme_color_override("font_color", Color(0.98, 0.86, 0.42))
			title_lbl.text = str(def["title"])
			title_lbl.add_theme_color_override("font_color", Color(0.98, 0.94, 0.80))
			desc_lbl.text = "%s\n\"%s\"" % [str(def["desc"]), str(def.get("quote", ""))]
			desc_lbl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.82))
		else:
			badge_lbl.text = "[?]"
			badge_lbl.add_theme_color_override("font_color", Color(0.55, 0.34, 0.36))
			title_lbl.text = "???"
			title_lbl.add_theme_color_override("font_color", Color(0.52, 0.56, 0.58))
			desc_lbl.text = "Keep puzzling to discover this achievement."
			desc_lbl.add_theme_color_override("font_color", Color(0.42, 0.46, 0.48))


## Actualiza la Epifanía pendiente por prestigiar, el botón de Potlatch y los niveles/costos del árbol permanente.
func _refresh_skills_tab() -> void:
	var pending: int = GameState.get_pending_epiphany()
	var seals_total: int = GameState.get_masterpiece_seal_count()
	_epiphany_lbl.text = "Prestige Stars: %d ★   (Ascensions: %d)" % [GameState.epiphany, GameState.reincarnation_count]
	_reincarnate_info_lbl.text = (
		"Reset your Credits, helpers, sizes & Research to enter the Puzzleverse! Earn +%d ★ Prestige Stars, +50%% permanent Credits, and unlock Hall Tables.\nGallery (%d solved -> x%.2f Cr, ★ %d Challenge Stars) & Style stay forever."
		% [pending, GameState.get_solved_painting_count(), GameState.get_gallery_credit_multiplier(), seals_total]
	)

	var can_r: bool = GameState.can_reincarnate()
	_reincarnate_btn.disabled = not can_r
	if not can_r:
		if not GameState.has_conquered_1000:
			_reincarnate_btn.text = "Finish a 1,000-Piece Puzzle First"
		else:
			var req_bn: BigNumber = GameState.get_next_ascension_credit_threshold()
			_reincarnate_btn.text = "Earn %s Cr this run (%s / %s)" % [req_bn.format(0), GameState.lifetime_credits.format(1), req_bn.format(0)]
		_style_buy_button(_reincarnate_btn, Color(0.12, 0.10, 0.16), Color(0.54, 0.50, 0.60))
	else:
		_reincarnate_btn.text = "Hold 1s to Enter the Puzzleverse  (+%d ★)" % pending
		_style_buy_button(_reincarnate_btn, Color(0.34, 0.18, 0.52), Color(0.98, 0.94, 1.0), Color(0.80, 0.54, 0.98))

	for sid in GameState.SKILL_ORDER:
		if not _skill_cards.has(sid):
			continue
		var refs: Dictionary = _skill_cards[sid]
		var lvl: int = GameState.get_skill_level(sid)
		var max_lvl: int = int(GameState.SKILL_DEFS[sid]["max_level"])
		(refs["level_label"] as Label).text = "Lv %d / %d" % [lvl, max_lvl]
		var btn: Button = refs["button"]
		if GameState.is_skill_maxed(sid):
			btn.text = "MAXED"
			btn.disabled = true
			_style_buy_button(btn, Color(0.14, 0.16, 0.20), Color(0.56, 0.60, 0.66))
		else:
			var cost_ep: int = GameState.get_skill_cost(sid)
			var can_buy: bool = GameState.can_buy_skill(sid)
			btn.text = "Unlock  —  %d ★" % cost_ep
			btn.disabled = not can_buy
			if can_buy:
				_style_buy_button(btn, Color(0.32, 0.18, 0.48), Color(0.98, 0.94, 1.0), Color(0.78, 0.54, 0.98))
			else:
				_style_buy_button(btn, Color(0.10, 0.10, 0.14), Color(0.48, 0.48, 0.56))


## Actualiza los botones de compra/equipado de temas de mesa y paletas de aura, más el botón de reinicio de save.
func _refresh_style_tab() -> void:
	for tid in GameState.TABLE_THEME_ORDER:
		if not _theme_buttons.has(tid):
			continue
		var btn: Button = _theme_buttons[tid]
		var owned: bool = GameState.owned_table_themes.has(tid)
		var equipped: bool = (GameState.active_table_theme == tid)
		if equipped:
			btn.text = "Equipped ✓"
			btn.disabled = true
			_style_buy_button(btn, Color(0.14, 0.28, 0.22), Color(0.72, 0.98, 0.84), Color(0.34, 0.74, 0.56))
		elif owned:
			btn.text = "Equip"
			btn.disabled = false
			_style_buy_button(btn, Color(0.16, 0.24, 0.28), Color(0.94, 0.94, 0.88), Color(0.46, 0.62, 0.66))
		else:
			var cost := BigNumber.from_float(float(GameState.TABLE_THEMES[tid]["cost"]))
			var aff: bool = GameState.credits.gte(cost)
			btn.text = "Buy %s Cr" % cost.format(0)
			btn.disabled = not aff
			_style_buy_button(btn, Color(0.34, 0.26, 0.10) if aff else Color(0.09, 0.11, 0.13), Color(0.98, 0.94, 0.80) if aff else Color(0.48, 0.52, 0.54))

	for pid in GameState.HELPER_PALETTE_ORDER:
		if not _palette_buttons.has(pid):
			continue
		var btn: Button = _palette_buttons[pid]
		var owned: bool = GameState.owned_helper_palettes.has(pid)
		var equipped: bool = (GameState.active_helper_palette == pid)
		if equipped:
			btn.text = "Equipped ✓"
			btn.disabled = true
			_style_buy_button(btn, Color(0.14, 0.28, 0.22), Color(0.72, 0.98, 0.84), Color(0.34, 0.74, 0.56))
		elif owned:
			btn.text = "Equip"
			btn.disabled = false
			_style_buy_button(btn, Color(0.16, 0.24, 0.28), Color(0.94, 0.94, 0.88), Color(0.46, 0.62, 0.66))
		else:
			var cost := BigNumber.from_float(float(GameState.HELPER_PALETTES[pid]["cost"]))
			var aff: bool = GameState.credits.gte(cost)
			btn.text = "Buy %s Cr" % cost.format(0)
			btn.disabled = not aff
			_style_buy_button(btn, Color(0.34, 0.26, 0.10) if aff else Color(0.09, 0.11, 0.13), Color(0.98, 0.94, 0.80) if aff else Color(0.48, 0.52, 0.54))

	if _cozy_fog_btn != null:
		var cozy: bool = GameState.cozy_fog_enabled
		_cozy_fog_btn.text = "Cozy (Reduced)" if cozy else "Normal Fog"
		_style_buy_button(
			_cozy_fog_btn,
			Color(0.16, 0.32, 0.28) if cozy else Color(0.22, 0.16, 0.34),
			Color(0.94, 0.98, 0.94) if cozy else Color(0.92, 0.88, 1.0),
			Color(0.42, 0.78, 0.66) if cozy else Color(0.58, 0.42, 0.84)
		)

	if _reset_save_btn != null and not _reset_save_confirm:
		_reset_save_btn.text = "Reset Save"


## Estiliza un botón de compra/estado cacheando `_style_key` en metadata para evitar alocar `StyleBoxFlat` innecesarios.
func _style_buy_button(btn: Button, bg: Color, text_col: Color, border_col: Color = Color(0.28, 0.34, 0.36)) -> void:
	# Saltea la realocación de StyleBoxFlat si el color no cambió: esto evita tirones de GC en cada tick de créditos.
	var style_key: String = "%d|%d|%d" % [bg.to_rgba32(), text_col.to_rgba32(), border_col.to_rgba32()]
	if btn.has_meta("_style_key") and str(btn.get_meta("_style_key")) == style_key:
		return
	btn.set_meta("_style_key", style_key)

	var n: StyleBox = UiTheme.make_panel_style("btn_normal.png", 6.0, 4.0, bg.lightened(0.45), bg, border_col)
	var h: StyleBox = UiTheme.make_panel_style("btn_hover.png", 6.0, 4.0, bg.lightened(0.60), bg.lightened(0.16), border_col)
	var d: StyleBox = UiTheme.make_panel_style("btn_disabled.png", 6.0, 4.0, bg.lightened(0.35), bg, border_col)
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", h)
	btn.add_theme_stylebox_override("disabled", d)
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_disabled_color", text_col)
