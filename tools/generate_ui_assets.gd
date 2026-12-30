@tool
extends SceneTree

## Generador procedural de assets placeholder editables para la UI (`res://assets/ui/*.png`).
## Ejecutar headless:
##   Godot --headless --path . --script res://tools/generate_ui_assets.gd
## Genera marcos 9-slice con veta de madera/bronce, fondos texturizados de pizarra/pergamino
## e íconos 64x64 por mejora/logro para que el artista pueda reemplazar cualquier PNG sin tocar código.

const OUT_DIR := "res://assets/ui/"


func _init() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	_gen_panel_wood_frame()
	_gen_card_slate_bg()
	_gen_card_gold_bg()
	_gen_btn_texture("btn_normal.png", Color(0.14, 0.21, 0.23), Color(0.58, 0.48, 0.30), Color(0.06, 0.09, 0.10))
	_gen_btn_texture("btn_hover.png", Color(0.20, 0.30, 0.32), Color(0.86, 0.72, 0.38), Color(0.08, 0.12, 0.13))
	_gen_btn_texture("btn_disabled.png", Color(0.09, 0.11, 0.12), Color(0.24, 0.26, 0.28), Color(0.04, 0.05, 0.06))
	_gen_divider_wood()
	_gen_icon_frame()

	# Íconos 64x64 para mejoras, logros y Ascenso
	_gen_icon_hand("icon_auto_cursor.png", Color(0.32, 0.86, 0.84))
	_gen_icon_eye("icon_color_sorter.png", Color(0.84, 0.52, 0.90))
	_gen_icon_flip("icon_piece_flipper.png", Color(0.98, 0.78, 0.30))
	_gen_icon_tray("icon_sorting_plate.png", Color(0.88, 0.72, 0.36))
	_gen_icon_target("icon_cursor_precision.png", Color(0.46, 0.76, 0.98))
	_gen_icon_bolt("icon_cursor_agility.png", Color(0.98, 0.62, 0.34))
	_gen_icon_coin("icon_art_appraisal.png", Color(0.98, 0.84, 0.34))
	_gen_icon_bench("icon_app_bench.png", Color(0.56, 0.84, 0.46))
	_gen_icon_loupe("icon_curator_loupe.png", Color(0.98, 0.72, 0.28))
	_gen_icon_table("icon_hall_table.png", Color(0.84, 0.66, 0.38))
	_gen_icon_night("icon_night_shift.png", Color(0.46, 0.56, 0.94))
	_gen_icon_crown("icon_guild_patronage.png", Color(0.46, 0.88, 0.90))
	_gen_icon_arches("icon_grand_chapters.png", Color(0.90, 0.60, 0.98))
	_gen_icon_trophy("icon_trophy.png", Color(0.98, 0.84, 0.34))
	_gen_icon_portal("icon_puzzleverse.png", Color(0.82, 0.54, 0.98))

	print("Generated UI placeholder PNGs in ", OUT_DIR)
	quit(0)


func _hash2(x: int, y: int) -> float:
	var n: int = (x * 374761393 + y * 668265263) ^ (x * 1274126177)
	n = (n ^ (n >> 13)) * 1274126177
	return float((n ^ (n >> 16)) & 0xFFFF) / 65535.0


func _save(img: Image, filename: String) -> void:
	var full: String = ProjectSettings.globalize_path(OUT_DIR + filename)
	img.save_png(full)


## Marco 9-slice 64x64 de madera oscura + moldura de bronce y remaches en las esquinas (margen 12px).
func _gen_panel_wood_frame() -> void:
	var w := 64
	var h := 64
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var edge: int = mini(mini(x, w - 1 - x), mini(y, h - 1 - y))
			var grain: float = sin(float(y) * 0.65 + _hash2(x / 3, y) * 1.4) * 0.035 + (_hash2(x, y) - 0.5) * 0.025
			var col: Color
			if edge == 0:
				col = Color(0.06, 0.04, 0.03, 0.98)
			elif edge <= 4:
				# Moldura de madera cálida con veta
				var shade: float = 1.0 - float(edge - 1) * 0.08
				col = Color(0.24 * shade + grain, 0.16 * shade + grain * 0.7, 0.10 * shade + grain * 0.4, 0.98)
			elif edge == 5 or edge == 6:
				# Filete de bronce labrado
				var gleam: float = 0.88 if edge == 5 else 0.64
				col = Color(0.76 * gleam + grain, 0.62 * gleam + grain * 0.8, 0.30 * gleam, 0.98)
			elif edge == 7:
				col = Color(0.03, 0.04, 0.05, 0.97)
			else:
				# Interior de pizarra/fieltro oscuro con textura sutil
				var tex: float = (_hash2(x, y) - 0.5) * 0.022
				col = Color(0.055 + tex, 0.082 + tex, 0.095 + tex, 0.95)
			img.set_pixel(x, y, col)
	# Remaches dorados en las 4 esquinas
	for cx in [3, w - 4]:
		for cy in [3, h - 4]:
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var d := absf(float(dx)) + absf(float(dy))
					if d <= 1.5:
						img.set_pixel(cx + dx, cy + dy, Color(0.92, 0.78, 0.40, 1.0) if d == 0.0 else Color(0.54, 0.42, 0.18, 1.0))
	_save(img, "panel_wood_frame.png")


## Tarjeta 9-slice 48x48 de pizarra cepillada con borde biselado (margen 8px).
func _gen_card_slate_bg() -> void:
	var s := 48
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in range(s):
		for x in range(s):
			var edge: int = mini(mini(x, s - 1 - x), mini(y, s - 1 - y))
			var noise: float = (_hash2(x, y) - 0.5) * 0.028
			var stripe: float = 0.010 if ((x / 4) % 2 == 0) else -0.006
			var col: Color
			if edge == 0:
				col = Color(0.04, 0.06, 0.07, 0.96)
			elif edge == 1:
				var top_hi: bool = (y == 1 or x == 1)
				col = Color(0.30, 0.36, 0.36, 0.95) if top_hi else Color(0.08, 0.11, 0.12, 0.96)
			elif edge == 2:
				col = Color(0.16, 0.21, 0.22, 0.95)
			else:
				col = Color(0.095 + noise + stripe, 0.135 + noise + stripe, 0.152 + noise + stripe, 0.95)
			img.set_pixel(x, y, col)
	_save(img, "card_slate_bg.png")


## Tarjeta 9-slice 48x48 dorada/pergamino oscuro para hitos destacados y logros (margen 8px).
func _gen_card_gold_bg() -> void:
	var s := 48
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in range(s):
		for x in range(s):
			var edge: int = mini(mini(x, s - 1 - x), mini(y, s - 1 - y))
			var noise: float = (_hash2(x, y) - 0.5) * 0.026
			var col: Color
			if edge == 0:
				col = Color(0.12, 0.08, 0.03, 0.98)
			elif edge == 1 or edge == 2:
				var hi: float = 1.0 if edge == 1 else 0.72
				col = Color(0.84 * hi + noise, 0.68 * hi + noise, 0.28 * hi, 0.98)
			else:
				col = Color(0.115 + noise, 0.105 + noise, 0.072 + noise, 0.96)
			img.set_pixel(x, y, col)
	_save(img, "card_gold_bg.png")


## Botón 9-slice 32x32 biselado estilo madera/bronce (margen 6px).
func _gen_btn_texture(filename: String, base_col: Color, rim_col: Color, shadow_col: Color) -> void:
	var s := 32
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in range(s):
		for x in range(s):
			var edge: int = mini(mini(x, s - 1 - x), mini(y, s - 1 - y))
			var noise: float = (_hash2(x, y) - 0.5) * 0.025
			var grad: float = (1.0 - float(y) / float(s)) * 0.07
			var col: Color
			if edge == 0:
				col = shadow_col
			elif edge == 1:
				col = rim_col if (y <= 1 or x <= 1) else rim_col.darkened(0.35)
			elif edge == 2:
				col = base_col.lightened(0.10) if y == 2 else base_col.darkened(0.14)
			else:
				col = Color(
					clampf(base_col.r + grad + noise, 0.0, 1.0),
					clampf(base_col.g + grad + noise, 0.0, 1.0),
					clampf(base_col.b + grad + noise, 0.0, 1.0),
					0.98
				)
			img.set_pixel(x, y, col)
	_save(img, filename)


## Viga divisoria horizontal de madera con filete de bronce (64x8).
func _gen_divider_wood() -> void:
	var w := 64
	var h := 8
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		for x in range(w):
			var grain: float = sin(float(x) * 0.25 + float(y) * 0.7) * 0.03 + (_hash2(x, y) - 0.5) * 0.02
			var col: Color
			if y == 0 or y == h - 1:
				col = Color(0.05, 0.03, 0.02, 0.95)
			elif y == 1:
				col = Color(0.72 + grain, 0.58 + grain, 0.28, 0.96)
			elif y == h - 2:
				col = Color(0.14 + grain, 0.09 + grain, 0.05, 0.96)
			else:
				col = Color(0.28 + grain, 0.18 + grain, 0.10, 0.98)
			img.set_pixel(x, y, col)
	_save(img, "divider_wood.png")


## Marco cuadrado biselado 48x48 para rodear los íconos 64x64 de mejoras y logros.
func _gen_icon_frame() -> void:
	var s := 48
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	for y in range(s):
		for x in range(s):
			var edge: int = mini(mini(x, s - 1 - x), mini(y, s - 1 - y))
			var col: Color
			if edge == 0:
				col = Color(0.06, 0.04, 0.02, 1.0)
			elif edge == 1 or edge == 2:
				col = Color(0.76, 0.62, 0.30, 1.0) if (x < s - 3 and y < s - 3) else Color(0.42, 0.32, 0.14, 1.0)
			elif edge == 3:
				col = Color(0.04, 0.06, 0.07, 1.0)
			else:
				var d: float = Vector2(float(x) - 24.0, float(y) - 24.0).length() / 28.0
				col = Color(0.08 + (1.0 - d) * 0.06, 0.12 + (1.0 - d) * 0.07, 0.14 + (1.0 - d) * 0.07, 0.96)
			img.set_pixel(x, y, col)
	_save(img, "icon_frame.png")


# --- Helpers de dibujo para íconos 64x64 editables ---

func _new_icon(accent: Color) -> Image:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in range(64):
		for x in range(64):
			var edge: int = mini(mini(x, 63 - x), mini(y, 63 - y))
			if edge <= 2:
				img.set_pixel(x, y, Color(0.68, 0.56, 0.28, 1.0) if edge == 1 else Color(0.07, 0.05, 0.04, 1.0))
			else:
				var d: float = Vector2(float(x) - 32.0, float(y) - 32.0).length() / 36.0
				var glow: float = clampf(1.0 - d, 0.0, 1.0) * 0.22
				img.set_pixel(x, y, Color(
					0.07 + accent.r * glow,
					0.09 + accent.g * glow,
					0.11 + accent.b * glow,
					1.0
				))
	return img


func _fill_circle(img: Image, cx: float, cy: float, r: float, col: Color) -> void:
	for y in range(maxi(0, int(cy - r - 1)), mini(64, int(cy + r + 2))):
		for x in range(maxi(0, int(cx - r - 1)), mini(64, int(cx + r + 2))):
			if Vector2(float(x) - cx, float(y) - cy).length() <= r:
				img.set_pixel(x, y, col)


func _fill_rect(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
	for y in range(maxi(0, y0), mini(64, y1)):
		for x in range(maxi(0, x0), mini(64, x1)):
			img.set_pixel(x, y, col)


func _gen_icon_hand(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	# Palma + 4 dedos + pulgar estilo cursor de guante
	_fill_rect(img, 22, 30, 44, 48, accent)
	_fill_circle(img, 33, 46, 10.5, accent)
	_fill_rect(img, 23, 14, 29, 32, accent.lightened(0.18)) # índice señalando
	_fill_circle(img, 26, 14, 3.0, accent.lightened(0.22))
	_fill_rect(img, 30, 21, 35, 32, accent)
	_fill_rect(img, 36, 23, 41, 32, accent)
	_fill_rect(img, 42, 26, 46, 35, accent.darkened(0.10))
	_fill_rect(img, 15, 32, 23, 38, accent.lightened(0.10)) # pulgar
	_fill_rect(img, 24, 50, 42, 55, Color(0.92, 0.78, 0.38)) # puño dorado
	_save(img, filename)


func _gen_icon_eye(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	for y in range(14, 50):
		for x in range(8, 56):
			var nx: float = (float(x) - 32.0) / 22.0
			var ny: float = (float(y) - 32.0) / 13.0
			if nx * nx + ny * ny <= 1.0:
				img.set_pixel(x, y, Color(0.94, 0.92, 0.96))
	_fill_circle(img, 32, 32, 10.0, accent)
	_fill_circle(img, 32, 32, 5.0, Color(0.06, 0.04, 0.09))
	_fill_circle(img, 29, 28, 2.2, Color(1.0, 1.0, 1.0))
	_save(img, filename)


func _gen_icon_flip(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	# Pieza girando + flecha curva arriba
	_fill_rect(img, 18, 28, 46, 50, accent)
	_fill_circle(img, 32, 28, 5.5, accent)
	_fill_circle(img, 46, 39, 5.0, accent)
	_fill_rect(img, 18, 15, 44, 20, Color(0.96, 0.94, 0.86))
	_fill_rect(img, 40, 11, 48, 24, Color(0.96, 0.94, 0.86))
	_save(img, filename)


func _gen_icon_tray(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	_fill_rect(img, 10, 20, 54, 48, accent)
	_fill_rect(img, 15, 25, 49, 43, Color(0.09, 0.14, 0.15))
	_fill_rect(img, 22, 14, 42, 20, accent.lightened(0.15))
	_fill_circle(img, 24, 34, 4.5, Color(0.32, 0.82, 0.78))
	_fill_circle(img, 38, 34, 4.5, Color(0.92, 0.62, 0.34))
	_save(img, filename)


func _gen_icon_target(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	_fill_circle(img, 32, 32, 20.0, accent)
	_fill_circle(img, 32, 32, 14.5, Color(0.08, 0.11, 0.14))
	_fill_circle(img, 32, 32, 9.5, accent.lightened(0.15))
	_fill_circle(img, 32, 32, 4.0, Color(0.98, 0.94, 0.80))
	_save(img, filename)


func _gen_icon_bolt(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	for y in range(10, 54):
		var t: float = float(y - 10) / 44.0
		var cx: int = int(38.0 - t * 18.0) if y < 32 else int(36.0 - (t - 0.5) * 26.0)
		var hw: int = 7 if y < 32 else 6
		_fill_rect(img, cx - hw, y, cx + hw, y + 1, accent.lightened(0.12) if y < 32 else accent)
	_save(img, filename)


func _gen_icon_coin(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	_fill_circle(img, 32, 32, 19.0, accent)
	_fill_circle(img, 32, 32, 14.5, accent.darkened(0.22))
	_fill_circle(img, 32, 32, 12.5, accent.lightened(0.10))
	_fill_rect(img, 29, 21, 35, 43, Color(0.34, 0.24, 0.06))
	_fill_rect(img, 24, 25, 40, 29, Color(0.34, 0.24, 0.06))
	_fill_rect(img, 24, 35, 40, 39, Color(0.34, 0.24, 0.06))
	_save(img, filename)


func _gen_icon_table(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	_fill_rect(img, 10, 18, 54, 32, accent)
	_fill_rect(img, 14, 21, 50, 29, Color(0.10, 0.22, 0.22))
	_fill_rect(img, 14, 32, 20, 52, accent.darkened(0.22))
	_fill_rect(img, 44, 32, 50, 52, accent.darkened(0.22))
	_save(img, filename)


func _gen_icon_crown(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	_fill_rect(img, 14, 34, 50, 48, accent)
	_fill_rect(img, 14, 20, 22, 36, accent)
	_fill_rect(img, 28, 16, 36, 36, accent.lightened(0.14))
	_fill_rect(img, 42, 20, 50, 36, accent)
	_fill_circle(img, 32, 41, 3.5, Color(0.98, 0.86, 0.42))
	_save(img, filename)


func _gen_icon_arches(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	for offset_x in [14, 29, 44]:
		_fill_rect(img, offset_x - 4, 24, offset_x + 4, 50, accent)
		_fill_circle(img, float(offset_x), 24.0, 4.5, accent.lightened(0.15))
	_fill_rect(img, 10, 48, 54, 54, Color(0.86, 0.72, 0.36))
	_save(img, filename)


func _gen_icon_trophy(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	_fill_rect(img, 18, 14, 46, 34, accent)
	_fill_circle(img, 32, 30, 12.0, accent)
	_fill_rect(img, 28, 38, 36, 48, accent.darkened(0.12))
	_fill_rect(img, 20, 48, 44, 54, accent)
	_save(img, filename)


func _gen_icon_portal(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	_fill_circle(img, 32, 32, 21.0, accent)
	_fill_circle(img, 32, 32, 15.0, accent.darkened(0.42))
	_fill_circle(img, 32, 32, 9.5, accent.lightened(0.24))
	_fill_circle(img, 32, 32, 4.0, Color(1.0, 0.96, 1.0))
	_save(img, filename)


## Ícono 64x64 de Mesa de Aprendiz: banco de trabajo de madera con tapete verde y pieza de práctica.
func _gen_icon_bench(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	_fill_rect(img, 10, 26, 54, 34, Color(0.56, 0.38, 0.20))
	_fill_rect(img, 14, 22, 50, 28, accent)
	_fill_rect(img, 14, 34, 20, 52, Color(0.42, 0.28, 0.14))
	_fill_rect(img, 44, 34, 50, 52, Color(0.42, 0.28, 0.14))
	_fill_rect(img, 24, 15, 40, 22, Color(0.94, 0.86, 0.56))
	_fill_circle(img, 32, 15, 3.0, Color(0.98, 0.92, 0.66))
	_save(img, filename)


## Ícono 64x64 de Lupa de Curador: lente dorado con brillo vítreo y mango diagonal.
func _gen_icon_loupe(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	for i in range(16):
		var px: int = 36 + i
		var py: int = 36 + i
		_fill_circle(img, float(px), float(py), 3.6, Color(0.52, 0.34, 0.16))
	_fill_circle(img, 27, 27, 15.0, accent)
	_fill_circle(img, 27, 27, 11.0, Color(0.18, 0.32, 0.42))
	_fill_circle(img, 23, 23, 4.0, Color(0.74, 0.92, 0.98))
	_save(img, filename)


## Ícono 64x64 de Turno Nocturno: luna creciente y estrellas sobre el taller nocturno.
func _gen_icon_night(filename: String, accent: Color) -> void:
	var img := _new_icon(accent)
	_fill_circle(img, 30, 32, 16.0, Color(0.96, 0.88, 0.54))
	_fill_circle(img, 37, 28, 13.0, Color(0.09, 0.11, 0.16))
	_fill_circle(img, 46, 18, 2.5, Color(0.98, 0.96, 0.84))
	_fill_circle(img, 18, 18, 2.0, accent.lightened(0.35))
	_fill_circle(img, 48, 42, 2.2, accent.lightened(0.35))
	_save(img, filename)
