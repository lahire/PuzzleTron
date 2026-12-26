# `assets/ui/` — Texturas e Íconos Editables de la Interfaz

Esta carpeta contiene todos los PNG de piel visual (marcos 9-slice, divisores de madera e íconos 64×64) que usa [`scripts/ui/ui_theme.gd`](../../scripts/ui/ui_theme.gd) para vestir `ShopSidebar`, `HUD` y `TutorialOverlay`.

## Cómo reemplazar cualquier imagen sin tocar código

Abrí cualquier PNG en Aseprite, Krita, Photoshop o GIMP, pintalo a tu gusto respetando el tamaño / margen 9-slice indicado abajo y guardalo con el mismo nombre: Godot lo reimporta y lo aplica al instante.

Si querés regenerar los placeholders base desde cero:

```powershell
Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tools/generate_ui_assets.gd
```

## Inventario de archivos

| Archivo | Tamaño | Margen 9-slice | Uso |
| :--- | :--- | :--- | :--- |
| `panel_wood_frame.png` | `64×64` | `12px` | Marco principal de `ShopSidebar`, barra superior del `HUD` y `TutorialOverlay`. |
| `card_slate_bg.png` | `48×48` | `8px` | Fondo texturizado de las tarjetas de mejoras, logros y desafíos. |
| `card_gold_bg.png` | `48×48` | `8px` | Tarjeta dorada destacada (próximo tamaño, *Enter the Puzzleverse* y toasts de logros). |
| `btn_normal.png` / `btn_hover.png` / `btn_disabled.png` | `32×32` | `6px` | Estados base de botones biselados. |
| `divider_wood.png` | `64×8` | tile horizontal | Viga divisoria de madera y bronce entre secciones. |
| `icon_frame.png` | `48×48` | `6px` | Marco cuadrado de bronce para íconos. |
| `icon_<upgrade_id>.png` | `64×64` | — | Ícono de cada mejora en la tienda (`auto_cursor`, `color_sorter`, `piece_flipper`, `sorting_plate`, `cursor_precision`, `cursor_agility`, `art_appraisal`, `hall_table`, `guild_patronage`, `grand_chapters`). |
| `icon_trophy.png` / `icon_puzzleverse.png` | `64×64` | — | Íconos de logros/toasts y del portal de Ascenso. |
