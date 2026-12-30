## Modal de galería de arte jugable para Puzzletron:
## - Las pinturas resueltas desbloquean su miniatura, atribución completa, sellos Master-Piece, enlace a fuente y "Replay (Manual)".
## - Las obras todavía sin completar quedan ocultas/bloqueadas ("?") hasta resolverlas.
## - Incluye barra de filtros (All | Unsolved | Solved | Local | Remote) y paginación acotada (48 tarjetas por página)
##   para mantener 60 FPS incluso con 650+ obras en el catálogo.
class_name GalleryModal
extends Control

signal replay_painting_requested(painting_id: String)

enum FilterMode {
	ALL,
	UNSOLVED,
	SOLVED,
	LOCAL,
	REMOTE,
}

const CARDS_PER_PAGE: int = 48

var _library: PaintingLibrary
var _backdrop: ColorRect
var _panel: PanelContainer
var _count_lbl: Label
var _milestone_lbl: Label
var _scroll: ScrollContainer
var _grid: GridContainer
var _filter_buttons: Dictionary = {} # FilterMode -> Button
var _filter_mode: int = FilterMode.ALL

var _prev_btn: Button
var _page_lbl: Label
var _next_btn: Button
var _current_page: int = 0
var _total_pages: int = 1
var _visible_thumb_rects: Dictionary = {} # painting_id -> TextureRect (página activa).


## Configura el modal a pantalla completa, lo deja oculto por defecto con prioridad alta (`z_index`) y atrapando clics, y construye la UI.
func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	z_index = 40
	# MOUSE_FILTER_STOP evita que los clics dentro del modal atraviesen hacia las piezas 3D de la mesa.
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()


func set_library(lib: PaintingLibrary) -> void:
	if _library != null and is_instance_valid(_library):
		if _library.remote_thumbnail_cached.is_connected(_on_remote_thumbnail_cached):
			_library.remote_thumbnail_cached.disconnect(_on_remote_thumbnail_cached)
	_library = lib
	if _library != null and not _library.remote_thumbnail_cached.is_connected(_on_remote_thumbnail_cached):
		_library.remote_thumbnail_cached.connect(_on_remote_thumbnail_cached)


## Abre el modal y regenera la grilla para reflejar las obras desbloqueadas hasta este momento.
func open_gallery() -> void:
	visible = true
	_current_page = 0
	_rebuild_grid()


func close_gallery() -> void:
	visible = false


func is_open() -> bool:
	return visible


## Cierra la galería al apretar `ESC` y consume el evento para no disparar otros atajos detrás del modal.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_gallery()
		get_viewport().set_input_as_handled()


## Construye por código el fondo oscurecido, el marco principal, filtros, paginación y la grilla scrolleable de 4 columnas.
func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.015, 0.025, 0.032, 0.84)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	_panel = PanelContainer.new()
	_panel.anchor_left = 0.07
	_panel.anchor_right = 0.93
	_panel.anchor_top = 0.06
	_panel.anchor_bottom = 0.92

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.045, 0.068, 0.080, 0.98)
	sb.border_color = Color(0.72, 0.58, 0.30, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(16)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	_panel.add_child(vb)

	# Barra de cabecera con título, contador y botón de cierre
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 10)
	vb.add_child(header)

	var title := Label.new()
	title.text = "PUZZLETRON GALLERY"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color(0.96, 0.86, 0.48))
	header.add_child(title)

	_count_lbl = Label.new()
	_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count_lbl.add_theme_font_size_override("font_size", 13)
	_count_lbl.add_theme_color_override("font_color", Color(0.68, 0.82, 0.80))
	header.add_child(_count_lbl)

	var close_btn := _make_btn("✕ Close (ESC)", Color(0.32, 0.14, 0.14))
	close_btn.pressed.connect(close_gallery)
	header.add_child(close_btn)

	var note := Label.new()
	note.text = "Solve puzzles to unlock them in your permanent collection. Replaying from the Gallery starts in Manual Mode (you can re-enable helpers anytime)."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.64, 0.74, 0.76))
	vb.add_child(note)

	_milestone_lbl = Label.new()
	_milestone_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_milestone_lbl.add_theme_font_size_override("font_size", 12)
	_milestone_lbl.add_theme_color_override("font_color", Color(0.96, 0.84, 0.44))
	vb.add_child(_milestone_lbl)

	# Fila de filtros (All | Unsolved | Solved | Local | Remote) + paginación compacta
	var controls_bar := HBoxContainer.new()
	controls_bar.add_theme_constant_override("separation", 8)
	vb.add_child(controls_bar)

	var filter_specs: Array[Array] = [
		[FilterMode.ALL, "All"],
		[FilterMode.UNSOLVED, "Unsolved"],
		[FilterMode.SOLVED, "Solved"],
		[FilterMode.LOCAL, "Local"],
		[FilterMode.REMOTE, "Remote"],
	]
	for spec in filter_specs:
		var mode_val: int = int(spec[0])
		var btn := _make_btn(str(spec[1]), Color(0.11, 0.16, 0.19))
		btn.pressed.connect(func():
			if _filter_mode != mode_val:
				_filter_mode = mode_val
				_current_page = 0
				_rebuild_grid()
		)
		_filter_buttons[mode_val] = btn
		controls_bar.add_child(btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls_bar.add_child(spacer)

	_prev_btn = _make_btn("◀ Prev", Color(0.14, 0.22, 0.25))
	_prev_btn.pressed.connect(func():
		if _current_page > 0:
			_current_page -= 1
			_rebuild_grid()
	)
	controls_bar.add_child(_prev_btn)

	_page_lbl = Label.new()
	_page_lbl.text = "Page 1 / 1"
	_page_lbl.add_theme_font_size_override("font_size", 12)
	_page_lbl.add_theme_color_override("font_color", Color(0.84, 0.90, 0.88))
	controls_bar.add_child(_page_lbl)

	_next_btn = _make_btn("Next ▶", Color(0.14, 0.22, 0.25))
	_next_btn.pressed.connect(func():
		if _current_page < _total_pages - 1:
			_current_page += 1
			_rebuild_grid()
	)
	controls_bar.add_child(_next_btn)

	vb.add_child(UiTheme.make_wood_divider())

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Solo scroll vertical: las tarjetas se reparten el ancho disponible en 4 columnas.
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_scroll)

	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	_scroll.add_child(_grid)


## Limpia la grilla actual y vuelve a armar solo la página activa (máx. 48 tarjetas) según filtros y estado resuelto.
func _rebuild_grid() -> void:
	if _grid == null:
		return
	for ch in _grid.get_children():
		_grid.remove_child(ch)
		ch.queue_free()
	_visible_thumb_rects.clear()
	if _scroll != null:
		_scroll.scroll_vertical = 0

	var entries: Array[Dictionary] = _library.get_catalog_entries() if _library != null else []
	var total: int = entries.size()
	var local_total: int = _library.get_local_catalog_count() if _library != null else 0
	var remote_total: int = _library.get_remote_catalog_count() if _library != null else 0
	var unlocked: int = GameState.get_solved_painting_count()
	var seals_total: int = GameState.get_masterpiece_seal_count()

	var catalog_breakdown: String = ("%d Local + %d Remote" % [local_total, remote_total]) if remote_total > 0 else ("%d Local" % local_total)
	if seals_total > 0:
		_count_lbl.text = "%d / %d Unlocked (%s)  ·  ★ %d Challenge Stars" % [unlocked, total, catalog_breakdown, seals_total]
	else:
		_count_lbl.text = "%d / %d Unlocked (%s)" % [unlocked, total, catalog_breakdown]

	if _milestone_lbl != null:
		var parts: PackedStringArray = []
		for cp in GameState.COLLECTION_MILESTONES:
			parts.append(("✓%d" % cp) if unlocked >= cp else ("%d" % cp))
		var bonus_pct: int = int(round((GameState.get_gallery_collection_bonus_multiplier() - 1.0) * 100.0))
		_milestone_lbl.text = "Collection Checkpoints (+15%% each): %s   |   Active Bonus: +%d%% (Total Gallery: x%.2f)" % [
			"  ·  ".join(parts),
			bonus_pct,
			GameState.get_gallery_credit_multiplier(),
		]

	for mode_key in _filter_buttons.keys():
		var btn: Button = _filter_buttons[mode_key]
		var active: bool = int(mode_key) == _filter_mode
		_style_btn(btn, Color(0.16, 0.34, 0.36) if active else Color(0.11, 0.16, 0.19), active)

	var solved_list: Array[Dictionary] = []
	var hidden_list: Array[Dictionary] = []
	for entry in entries:
		var pid: String = str(entry.get("id", entry.get("filename", "")))
		var is_solved: bool = GameState.is_painting_solved(pid)
		var is_remote: bool = bool(entry.get("is_remote", false))
		if not _matches_filter(is_solved, is_remote):
			continue
		if is_solved:
			solved_list.append(entry)
		else:
			hidden_list.append(entry)

	# Primero van las pinturas desbloqueadas para que la colección quede siempre visible arriba.
	var ordered: Array[Dictionary] = []
	ordered.append_array(solved_list)
	ordered.append_array(hidden_list)

	if ordered.is_empty():
		_total_pages = 1
		_current_page = 0
		_update_pagination_controls(0)
		var empty_lbl := Label.new()
		empty_lbl.text = _get_empty_filter_message()
		empty_lbl.add_theme_font_size_override("font_size", 14)
		empty_lbl.add_theme_color_override("font_color", Color(0.75, 0.80, 0.78))
		_grid.add_child(empty_lbl)
		return

	_total_pages = maxi(1, int(ceil(float(ordered.size()) / float(CARDS_PER_PAGE))))
	_current_page = clampi(_current_page, 0, _total_pages - 1)
	_update_pagination_controls(ordered.size())

	var start_idx: int = _current_page * CARDS_PER_PAGE
	var end_idx: int = mini(start_idx + CARDS_PER_PAGE, ordered.size())
	for idx in range(start_idx, end_idx):
		var entry: Dictionary = ordered[idx]
		var pid: String = str(entry.get("id", entry.get("filename", "")))
		if GameState.is_painting_solved(pid):
			_grid.add_child(_make_solved_card(entry))
		else:
			_grid.add_child(_make_hidden_card())


func _matches_filter(is_solved: bool, is_remote: bool) -> bool:
	match _filter_mode:
		FilterMode.UNSOLVED:
			return not is_solved
		FilterMode.SOLVED:
			return is_solved
		FilterMode.LOCAL:
			return not is_remote
		FilterMode.REMOTE:
			return is_remote
		_:
			return true


func _get_empty_filter_message() -> String:
	match _filter_mode:
		FilterMode.SOLVED:
			return "No paintings unlocked yet — finish your first puzzle to add it here!"
		FilterMode.UNSOLVED:
			return "Every painting in this catalog is already solved!"
		FilterMode.REMOTE:
			return "No remote Public Domain paintings available in the current manifest."
		_:
			return "No paintings match this filter."


func _update_pagination_controls(filtered_count: int) -> void:
	if _page_lbl != null:
		_page_lbl.text = "Page %d / %d (%d)" % [_current_page + 1, _total_pages, filtered_count]
	if _prev_btn != null:
		_prev_btn.disabled = _current_page <= 0
	if _next_btn != null:
		_next_btn.disabled = _current_page >= _total_pages - 1


func _on_remote_thumbnail_cached(painting_id: String) -> void:
	if not visible or _library == null:
		return
	if _visible_thumb_rects.has(painting_id):
		var rect: TextureRect = _visible_thumb_rects[painting_id]
		if is_instance_valid(rect):
			rect.texture = _library.get_thumbnail_for_id(painting_id)


## Arma la tarjeta de una obra desbloqueada: miniatura, sellos Master-Piece, atribución completa, enlace Source y replay manual.
func _make_solved_card(entry: Dictionary) -> Control:
	var pid: String = str(entry.get("id", entry.get("filename", "")))
	var stats: Dictionary = GameState.solved_paintings.get(pid, {"solve_count": 1, "best_pieces": 50, "masterpiece_seals": 0})
	var seals: int = int(stats.get("masterpiece_seals", 0))

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.088, 0.118, 0.118, 0.98) if seals > 0 else Color(0.072, 0.108, 0.124, 0.98)
	sb.border_color = Color(0.96, 0.80, 0.34, 0.96) if seals > 0 else Color(0.78, 0.64, 0.30, 0.85)
	sb.set_border_width_all(2 if seals > 0 else 1)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(8)
	card.add_theme_stylebox_override("panel", sb)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	card.add_child(vb)

	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(0, 125)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _library != null:
		var tex: ImageTexture = _library.get_thumbnail_for_id(pid)
		thumb.texture = tex
		if tex == null and bool(entry.get("is_remote", false)):
			_visible_thumb_rects[pid] = thumb
			_library.request_thumbnail_for_id(pid)
	vb.add_child(thumb)

	if seals > 0:
		var seal_lbl := Label.new()
		var stars: String = "★".repeat(clampi(seals, 1, 3))
		seal_lbl.text = "%s CHALLENGE COMPLETE" % stars
		seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		seal_lbl.add_theme_font_size_override("font_size", 10)
		seal_lbl.add_theme_color_override("font_color", Color(0.99, 0.86, 0.42))
		vb.add_child(seal_lbl)

	var title_lbl := Label.new()
	title_lbl.text = str(entry.get("title", "Untitled"))
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_lbl.add_theme_font_size_override("font_size", 13)
	title_lbl.add_theme_color_override("font_color", Color(0.95, 0.90, 0.76))
	vb.add_child(title_lbl)

	var attr_lbl := Label.new()
	attr_lbl.text = _format_attribution(entry)
	attr_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	attr_lbl.max_lines_visible = 2
	attr_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	attr_lbl.add_theme_font_size_override("font_size", 10)
	attr_lbl.add_theme_color_override("font_color", Color(0.68, 0.80, 0.80))
	vb.add_child(attr_lbl)

	var stats_lbl := Label.new()
	stats_lbl.text = "Solved %dx · Best: %d pcs" % [
		int(stats.get("solve_count", 1)),
		int(stats.get("best_pieces", 50)),
	]
	stats_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stats_lbl.add_theme_font_size_override("font_size", 10)
	stats_lbl.add_theme_color_override("font_color", Color(0.56, 0.68, 0.70))
	vb.add_child(stats_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	vb.add_child(btn_row)

	var replay_btn := _make_btn("Replay (Manual)", Color(0.16, 0.36, 0.34))
	replay_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	replay_btn.pressed.connect(func():
		close_gallery()
		replay_painting_requested.emit(pid)
	)
	btn_row.add_child(replay_btn)

	var commons_url: String = str(entry.get("commons_url", "")).strip_edges()
	if commons_url.begins_with("https://"):
		var src_btn := _make_btn("Source ↗", Color(0.18, 0.24, 0.28))
		src_btn.tooltip_text = commons_url
		src_btn.pressed.connect(func():
			OS.shell_open(commons_url)
		)
		btn_row.add_child(src_btn)

	return card


func _format_attribution(entry: Dictionary) -> String:
	var parts: PackedStringArray = []
	var artist_str: String = str(entry.get("artist", "Unknown")).strip_edges()
	var date_str: String = str(entry.get("date", "")).strip_edges()
	var source_str: String = str(entry.get("source", "")).strip_edges()
	var license_str: String = str(entry.get("license", "")).strip_edges()
	if not artist_str.is_empty():
		parts.append(artist_str)
	if not date_str.is_empty() and not artist_str.contains(date_str):
		parts.append(date_str)
	if not source_str.is_empty():
		parts.append(source_str)
	if not license_str.is_empty():
		parts.append(license_str)
	return " · ".join(parts)


## Arma una tarjeta bloqueada genérica para obras pendientes sin spoilear título ni imagen.
func _make_hidden_card() -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.038, 0.052, 0.060, 0.92)
	sb.border_color = Color(0.20, 0.25, 0.28, 0.65)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(8)
	card.add_theme_stylebox_override("panel", sb)

	var vb := VBoxContainer.new()
	vb.custom_minimum_size = Vector2(0, 210)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)

	var lock_lbl := Label.new()
	lock_lbl.text = "?"
	lock_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lock_lbl.add_theme_font_size_override("font_size", 36)
	lock_lbl.add_theme_color_override("font_color", Color(0.34, 0.40, 0.42))
	vb.add_child(lock_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "Hidden Masterpiece\nSolve to Unlock"
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.add_theme_font_size_override("font_size", 11)
	sub_lbl.add_theme_color_override("font_color", Color(0.42, 0.48, 0.50))
	vb.add_child(sub_lbl)
	return card


func _make_btn(txt: String, bg: Color) -> Button:
	var b := Button.new()
	b.text = txt
	# FOCUS_NONE evita que atajos de teclado como Space o Tab disparen botones del modal por accidente.
	b.focus_mode = Control.FOCUS_NONE
	_style_btn(b, bg, false)
	return b


## Aplica estilos `StyleBoxFlat` (normal, hover y pressed) resaltando el borde cuando el botón/filtro está activo.
func _style_btn(b: Button, bg: Color, active: bool) -> void:
	var n := StyleBoxFlat.new()
	n.bg_color = bg
	n.border_color = Color(0.88, 0.78, 0.44) if active else Color(0.36, 0.34, 0.26, 0.85)
	n.set_border_width_all(2 if active else 1)
	n.set_corner_radius_all(3)
	n.content_margin_left = 10
	n.content_margin_right = 10
	n.content_margin_top = 4
	n.content_margin_bottom = 4
	var h := n.duplicate()
	h.bg_color = bg.lightened(0.14)
	var dis := n.duplicate()
	dis.bg_color = bg.darkened(0.35)
	dis.border_color = Color(0.24, 0.26, 0.28, 0.55)
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_stylebox_override("disabled", dis)
	b.add_theme_color_override("font_color", Color(0.96, 0.94, 0.86))
	b.add_theme_color_override("font_disabled_color", Color(0.48, 0.52, 0.52))
