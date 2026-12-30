# `scripts/ui/` — HUD, Barra Lateral y Galería

Contiene toda la interfaz 2D superpuesta sobre el tablero 3D (`CanvasLayer`), construida por código con estética de escritorio ocultista inspirada en *Cultist Simulator*.

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`hud.gd`](hud.gd) | `HUD`: barra superior de créditos, tasa `Cr/s`, insignia pulsante de *Golden Frenzy* (`⚡ FRENZY x4`), progreso `%`, estrellas `★`, botones de Galería, Menú (`Esc`) y Créditos, franja ambiental (*flavor ticker*), dock inferior (`Manual \| Hybrid \| Full Idle`), visor de referencia arrastrable con atribución de obra/licencia (`_ref_attr_lbl`), modales de Bienvenida Offline (`show_offline_progress_modal()`), Reset Economy 2.0 (`show_economy_reset_modal()`), Menú Esc (`open_esc_menu()` con pila de prioridad `ESC`) y Créditos & Fuentes de Arte (`open_credits_modal()`), popups `+Cr`, destello de portal y toasts de logros. |
| [`shop_sidebar.gd`](shop_sidebar.gd) | `ShopSidebar`: panel lateral colapsable de `360px` con 5 pestañas progresivas con pips de disponibilidad (`●`): **Shop** (próximo tamaño / `ENTER THE PUZZLEVERSE! →`, bandeja de mejoras instantáneas, `Buy 1/10/100/Max`, ETA de tiempo, hitos 25/50/100, íconos 64×64 y teaser `???`), **Research**, **Ascend** (ritual *Hold-to-Ascend* de 1s + perks), **Trophies** y **Style** (temas de mesa, paletas y toggle **Cozy Fog** para la niebla del vacío). |
| [`gallery_modal.gd`](gallery_modal.gd) | `GalleryModal`: ventana modal paginada (`CARDS_PER_PAGE = 48` tarjetas por página) con filtros `All \| Unsolved \| Solved \| Local \| Remote`, barra de hitos de colección (`10 · 25 · 50 · 100 · 153 · 250 · 400 · 600` con `+15%` c/u), estrellas de desafío, atribución completa + botón `Source ↗` hacia Wikimedia Commons y `replay_painting_requested` en modo manual. |
| [`tutorial_overlay.gd`](tutorial_overlay.gd) | `TutorialOverlay`: tarjetas interactivas paso a paso para el primer puzzle (arrastrar, rotar con `R`/`Q`/`E`, voltear 3 piezas con progreso `0/3`, caja/bandeja, apertura de la tienda y explicación interactiva de los 3 *Play Modes* `Manual \| Hybrid \| Full Idle` al contratar el primer asistente), persistidas en `GameState.tutorial_completed`. |
| [`ui_theme.gd`](ui_theme.gd) | `UiTheme`: carga y cachea los PNG editables de [`assets/ui/`](../../assets/ui/README.md) para construir `StyleBoxTexture` 9-slice, divisores de madera e íconos 64×64 (incluyendo los 3 nuevos íconos de Economy 2.0: `icon_app_bench.png`, `icon_curator_loupe.png` e `icon_night_shift.png`) con fallback seguro a `StyleBoxFlat`. |

## Decisiones de diseño ("¿Por qué así y no de la forma obvia?")

- **Popups `+Cr` solo para el jugador humano:** En `HUD.spawn_credit_popup()`, si `by_player == false`, la función retorna de inmediato. Al estilo *Cookie Clicker*, los clics manuales dan feedback táctil inmediato con un `Label` animado por `Tween`, mientras que el ingreso de decenas de ayudantes y mesas pasivas se resume en el contador suavizado de `Cr/s` para no saturar el árbol de nodos ni destruir el framerate.
- **Throttling de refresco en UI:** Las señales de créditos pueden dispararse muchas veces por segundo en el *endgame*. Tanto `HUD` (`COUNTER_THROTTLE_SEC = 0.10`, `Cr/s` cada `0.25s`) como `ShopSidebar` (`REFRESH_THROTTLE_SEC = 0.16`) marcan banderas `_dirty` y actualizan widgets a frecuencia acotada en `_process()`.
- **Interfaz progresiva y segura:** La tienda (`ShopSidebar`) permanece oculta hasta que el jugador puede costear su primera mejora, la fila `_auto_row` aparece recién al comprar el primer ayudante, y las acciones destructivas (Ascenso y borrado de guardado) exigen doble confirmación.
- **Modo manual al rejugar desde Galería:** Al elegir una obra en `GalleryModal`, `main.gd` pausa la automatización (`set_automation_paused(true)`) para priorizar el disfrute manual, reactivable en cualquier momento.

## Trampas comunes / Red Flags

- **`mouse_filter = Control.MOUSE_FILTER_IGNORE`:** Los contenedores raíz de `HUD`, `ShopSidebar`, `TutorialOverlay` y los toasts de logros (`_ach_toast_box` y sus tarjetas) deben ignorar el ratón en áreas vacías para no bloquear el *raycast* hacia las piezas 3D de `PuzzleBoard`.
- **`remove_child()` antes de `queue_free()` en bucles `while`:** En Godot, `queue_free()` no quita el nodo del árbol hasta el final del frame; usar `while box.get_child_count() > 3: box.get_child(0).queue_free()` genera un bucle infinito. Siempre remover con `remove_child()` antes de `queue_free()`.
- **Respetar el desafío `blind_canvas`:** `HUD` debe ocultar automáticamente `_ref_overlay` cuando "Sin Referencia" está activo (`_on_vows_changed`).

## Cómo agregar cosas nuevas

- **Reemplazar o sumar texturas de UI:** Sobrescribí o agregá el PNG en [`assets/ui/`](../../assets/ui/README.md) (`assets/ui/*.png`). `UiTheme.get_texture()` y `UiTheme.make_panel_style()` lo cargan y cachean automáticamente (con fallback a `StyleBoxFlat` si falta); para íconos de mejoras con ID distinto al nombre de archivo, mapealo en `UiTheme.UPGRADE_ICON_MAP` en [`ui_theme.gd`](ui_theme.gd).
- **Agregar una pastilla o insignia al HUD:** En [`hud.gd`](hud.gd), creá el control con `_make_pill()` o `Label` dentro de `_build_top_credits_bar()` (barra superior) o `_build_bottom_dock()` (`top_row` / `bot_row`), y conectá la señal correspondiente de `GameState` para actualizarlo sin recalcular en cada frame.
- **Agregar una nueva pestaña en `ShopSidebar`:** En [`shop_sidebar.gd`](shop_sidebar.gd), registrá `[id, título]` en `tab_specs`, asigná `_tab_containers[id] = _build_<tab>_tab()` y sumá su ID en el bucle de `_ready()`, y gestioná su visibilidad/pip de disponibilidad (`●`) en `_refresh_tab_bar()`.

## Referencias verificadas

- [Godot Engine — Documentación oficial](https://docs.godotengine.org/en/stable/)
- [Game Programming Patterns](https://gameprogrammingpatterns.com/)
