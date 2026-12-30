## Utilidad central de piel visual (UI Skinning) para PuzzleTron.
## Carga las texturas editables de `res://assets/ui/*.png` con caché en memoria y construye
## `StyleBoxTexture` (9-slice) e íconos `Texture2D`. Si un PNG falta, cae en un `StyleBoxFlat` seguro.
## Para reemplazar el arte de cualquier marco o ícono, basta con sobrescribir el PNG en `assets/ui/`.
class_name UiTheme
extends RefCounted

const UI_ASSET_DIR: String = "res://assets/ui/"

## Mapeo explícito de IDs internos (conservados por compatibilidad de saves) a nombres legibles de PNG en `assets/ui/`.
const UPGRADE_ICON_MAP: Dictionary = {
	GameCatalog.UpgradeId.APP_BENCH: "icon_app_bench.png",
	GameCatalog.UpgradeId.CURATOR_LOUPE: "icon_curator_loupe.png",
	GameCatalog.UpgradeId.HALL_TABLE: "icon_hall_table.png",
	GameCatalog.UpgradeId.NIGHT_SHIFT: "icon_night_shift.png",
	GameCatalog.UpgradeId.GUILD_PATRONAGE: "icon_guild_patronage.png",
	GameCatalog.UpgradeId.GRAND_CHAPTERS: "icon_grand_chapters.png",
}

static var _tex_cache: Dictionary = {}


## Carga y cachea una textura PNG de `res://assets/ui/` (devuelve `null` si no existe).
## Usa `ResourceLoader` primero (compatible con `.pck` Web/Desktop) y fallback por bytes `res://`.
static func get_texture(filename: String) -> Texture2D:
	if _tex_cache.has(filename):
		return _tex_cache[filename]
	var path: String = UI_ASSET_DIR + filename
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = ResourceLoader.load(path) as Texture2D
	elif FileAccess.file_exists(path):
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
		if not bytes.is_empty():
			var img := Image.new()
			if img.load_png_from_buffer(bytes) == OK and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	if tex != null:
		_tex_cache[filename] = tex
	return tex


## Devuelve el ícono 64x64 asociado a una mejora de tienda (o el ícono de trofeo como fallback).
static func get_upgrade_icon(upgrade_id: String) -> Texture2D:
	var filename: String = str(UPGRADE_ICON_MAP.get(upgrade_id, "icon_%s.png" % upgrade_id))
	var tex: Texture2D = get_texture(filename)
	if tex != null:
		return tex
	return get_texture("icon_trophy.png")


## Construye un `StyleBoxTexture` 9-slice usando `filename` y modulación opcional.
## Si el PNG todavía no existe, devuelve un `StyleBoxFlat` equivalente para nunca romper la UI.
static func make_panel_style(
	filename: String,
	margin_px: float = 10.0,
	content_margin: float = 10.0,
	modulate: Color = Color(1.0, 1.0, 1.0, 1.0),
	fallback_bg: Color = Color(0.055, 0.082, 0.095, 0.95),
	fallback_border: Color = Color(0.42, 0.34, 0.22, 0.92)
) -> StyleBox:
	var tex: Texture2D = get_texture(filename)
	if tex != null:
		var st := StyleBoxTexture.new()
		st.texture = tex
		st.texture_margin_left = margin_px
		st.texture_margin_right = margin_px
		st.texture_margin_top = margin_px
		st.texture_margin_bottom = margin_px
		st.content_margin_left = content_margin
		st.content_margin_right = content_margin
		st.content_margin_top = content_margin
		st.content_margin_bottom = content_margin
		st.modulate_color = modulate
		return st

	var fb := StyleBoxFlat.new()
	fb.bg_color = fallback_bg
	fb.border_color = fallback_border
	fb.set_border_width_all(1)
	fb.set_corner_radius_all(4)
	fb.set_content_margin_all(content_margin)
	return fb


## Construye un divisor visual de viga de madera (`TextureRect` de 8px sin recortar) o un `HSeparator` de respaldo.
static func make_wood_divider() -> Control:
	var tex: Texture2D = get_texture("divider_wood.png")
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_TILE
		tr.custom_minimum_size = Vector2(0, 8)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return tr
	return HSeparator.new()
