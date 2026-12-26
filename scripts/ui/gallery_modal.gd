## Modal de galería de arte jugable para Puzzletron:
## - Las pinturas resueltas desbloquean su miniatura, metadata, sellos Master-Piece y un botón "Replay (Manual)".
## - Las obras todavía sin completar quedan ocultas/bloqueadas ("???") hasta resolverlas.
## - Rejugar un cuadro desde la galería arranca en Modo Manual (helpers pausados), aunque podés reactivarlos en cualquier momento.
## - Toda la UI se arma de forma procedural en código para mantener el estilo visual centralizado sin depender de escenas `.tscn`.
class_name GalleryModal
extends Control

signal replay_painting_requested(painting_id: String)

var _library: PaintingLibrary
var _backdrop: ColorRect
var _panel: PanelContainer
var _count_lbl: Label
var _milestone_lbl: Label
var _grid: GridContainer
var _filter_all_btn: Button
var _filter_solved_btn: Button
var _show_solved_only: bool = false


## Configura el modal a pantalla completa, lo deja oculto por defecto con prioridad alta (`z_index`) y atrapando clics, y construye la UI.
func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	z_index = 40
	# MOUSE_FILTER_STOP evita que los clics dentro del modal atraviesen hacia las piezas 3D de la mesa.
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()


func set_library(lib: PaintingLibrary) -> void:
	_library = lib


## Abre el modal y regenera la grilla para reflejar las obras desbloqueadas hasta este momento.
func open_gallery() -> void:
	visible = true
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


## Construye por código el fondo oscurecido, el marco principal, la cabecera con filtros y la grilla scrolleable de 4 columnas.
func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.015, 0.025, 0.032, 0.84)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	_panel = PanelContainer.new()
	_panel.anchor_left = 0.08
	_panel.anchor_right = 0.92
	_panel.anchor_top = 0.08
	_panel.anchor_bottom = 0.90

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.045, 0.068, 0.080, 0.98)
	sb.border_color = Color(0.72, 0.58, 0.30, 0.95)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(16)
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_panel.add_child(vb)

	# Barra de cabecera con título, contador y filtros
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

	_filter_all_btn = _make_btn("All Paintings", Color(0.16, 0.28, 0.30))
	_filter_all_btn.pressed.connect(func():
		_show_solved_only = false
		_rebuild_grid()
	)
	header.add_child(_filter_all_btn)

	_filter_solved_btn = _make_btn("Unlocked Only", Color(0.12, 0.17, 0.20))
	_filter_solved_btn.pressed.connect(func():
		_show_solved_only = true
		_rebuild_grid()
	)
	header.add_child(_filter_solved_btn)

	var close_btn := _make_btn("✕ Close (ESC)", Color(0.32, 0.14, 0.14))
	close_btn.pressed.connect(close_gallery)
	header.add_child(close_btn)

	var note := Label.new()
	note.text = "Solve puzzles to unlock them in your permanent collection. Replaying from the Gallery starts in Manual Mode (you can re-enable helpers anytime)."
	note.add_theme_font_size_override("font_size", 11)
	note.add_theme_color_override("font_color", Color(0.64, 0.74, 0.76))
	vb.add_child(note)

	_milestone_lbl = Label.new()
	_milestone_lbl.add_theme_font_size_override("font_size", 12)
	_milestone_lbl.add_theme_color_override("font_color", Color(0.96, 0.84, 0.44))
	vb.add_child(_milestone_lbl)

	vb.add_child(UiTheme.make_wood_divider())

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Solo scroll vertical: las tarjetas se reparten el ancho disponible en 4 columnas.
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(_grid)


## Limpia la grilla actual y vuelve a armar las tarjetas según `GameState.solved_paintings` y el filtro elegido.
## Por qué ordena primero las resueltas: así tu colección desbloqueada queda siempre visible arriba sin tener que scrollear entre candados.
func _rebuild_grid() -> void:
	if _grid == null:
		return
	for ch in _grid.get_children():
		ch.queue_free()

	var entries: Array[Dictionary] = _library.get_catalog_entries() if _library != null else []
	var total: int = entries.size()
	var unlocked: int = GameState.get_solved_painting_count()
	var seals_total: int = GameState.get_masterpiece_seal_count()
	if seals_total > 0:
		_count_lbl.text = "%d / %d Unlocked  ·  ★ %d Challenge Stars" % [unlocked, total, seals_total]
	else:
		_count_lbl.text = "%d / %d Unlocked" % [unlocked, total]

	if _milestone_lbl != null:
		var parts: PackedStringArray = []
		for cp in GameState.COLLECTION_MILESTONES:
			parts.append(("✓%d" % cp) if unlocked >= cp else ("%d" % cp))
		var bonus_pct: int = int(round((GameState.get_gallery_collection_bonus_multiplier() - 1.0) * 100.0))
		_milestone_lbl.text = "Collection Checkpoints (+25%% each): %s   |   Active Bonus: +%d%% (Total Gallery: x%.2f)" % [
			"  ·  ".join(parts),
			bonus_pct,
			GameState.get_gallery_credit_multiplier(),
		]

	_style_btn(_filter_all_btn, Color(0.16, 0.34, 0.36) if not _show_solved_only else Color(0.11, 0.16, 0.19), not _show_solved_only)
	_style_btn(_filter_solved_btn, Color(0.16, 0.34, 0.36) if _show_solved_only else Color(0.11, 0.16, 0.19), _show_solved_only)

	var solved_list: Array[Dictionary] = []
	var hidden_list: Array[Dictionary] = []
	for entry in entries:
		var pid: String = str(entry.get("id", entry.get("filename", "")))
		if GameState.is_painting_solved(pid):
			solved_list.append(entry)
		else:
			hidden_list.append(entry)

	if _show_solved_only and solved_list.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No paintings unlocked yet — finish your first puzzle to add it here!"
		empty_lbl.add_theme_font_size_override("font_size", 14)
		empty_lbl.add_theme_color_override("font_color", Color(0.75, 0.80, 0.78))
		_grid.add_child(empty_lbl)
		return

	# Primero van las pinturas desbloqueadas para que la colección quede a la vista ni bien abrís la galería.
	for entry in solved_list:
		_grid.add_child(_make_solved_card(entry))

	if not _show_solved_only:
		for entry in hidden_list:
			_grid.add_child(_make_hidden_card())


## Arma la tarjeta de una obra desbloqueada: miniatura, sellos Master-Piece (si tiene), título, stats y botón de replay manual.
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
	vb.add_theme_constant_override("separation", 6)
	card.add_child(vb)

	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(0, 125)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _library != null:
		thumb.texture = _library.get_thumbnail_for_id(pid)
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

	var meta_lbl := Label.new()
	meta_lbl.text = "%s\nSolved %dx · Best: %d pcs" % [
		str(entry.get("artist", "Unknown")),
		int(stats["solve_count"]),
		int(stats["best_pieces"]),
	]
	meta_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	meta_lbl.add_theme_font_size_override("font_size", 10)
	meta_lbl.add_theme_color_override("font_color", Color(0.65, 0.78, 0.78))
	vb.add_child(meta_lbl)

	var replay_btn := _make_btn("Replay (Manual)", Color(0.16, 0.36, 0.34))
	replay_btn.pressed.connect(func():
		close_gallery()
		replay_painting_requested.emit(pid)
	)
	vb.add_child(replay_btn)
	return card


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
	vb.custom_minimum_size = Vector2(0, 195)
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
	b.add_theme_stylebox_override("normal", n)
	b.add_theme_stylebox_override("hover", h)
	b.add_theme_stylebox_override("pressed", h)
	b.add_theme_color_override("font_color", Color(0.96, 0.94, 0.86))
