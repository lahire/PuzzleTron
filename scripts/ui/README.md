# `scripts/ui/` — HUD, Barra Lateral y Galería

Contiene toda la interfaz 2D superpuesta sobre el tablero 3D (`CanvasLayer`), construida por código con estética de escritorio ocultista inspirada en *Cultist Simulator*.

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`hud.gd`](hud.gd) | `HUD`: barra superior de créditos, tasa `Cr/s`, progreso `%`, Epifanía y botón de Galería; dock inferior (título, selector de tier, pausa/1x/2x, controles de automatización); referencia flotante arrastrable y popups `+Cr`. |
| [`shop_sidebar.gd`](shop_sidebar.gd) | `ShopSidebar`: panel lateral colapsable de `360px` con 4 pestañas progresivas: **Shop** (tiers, ayudantes y mesas), **Study** (*Play-Vows* + investigaciones), **Potlatch** (reencarnación y árbol de Epifanía) y **Style** (temas de mesa, paletas y guardado). |
| [`gallery_modal.gd`](gallery_modal.gd) | `GalleryModal`: ventana modal con la colección permanente de pinturas; muestra obras desbloqueadas con sus sellos y emite `replay_painting_requested` para rejugarlas en modo manual. |
| [`tutorial_overlay.gd`](tutorial_overlay.gd) | `TutorialOverlay`: tarjetas interactivas paso a paso para el primer puzzle (arrastrar, rotar con tap/teclas, voltear, caja/bandeja y cierre al abrir la tienda), persistidas en `GameState.tutorial_completed`. |

## Decisiones de diseño ("¿Por qué así y no de la forma obvia?")

- **Popups `+Cr` solo para el jugador humano:** En `HUD.spawn_credit_popup()`, si `by_player == false`, la función retorna de inmediato. Al estilo *Cookie Clicker*, los clics manuales dan feedback táctil inmediato con un `Label` animado por `Tween`, mientras que el ingreso de decenas de ayudantes y mesas pasivas se resume en el contador suavizado de `Cr/s` para no saturar el árbol de nodos ni destruir el framerate.
- **Throttling de refresco en UI:** Las señales de créditos pueden dispararse muchas veces por segundo en el *endgame*. Tanto `HUD` (`COUNTER_THROTTLE_SEC = 0.10`, `Cr/s` cada `0.25s`) como `ShopSidebar` (`REFRESH_THROTTLE_SEC = 0.16`) marcan banderas `_dirty` y actualizan widgets a frecuencia acotada en `_process()`.
- **Interfaz progresiva y segura:** La tienda (`ShopSidebar`) permanece oculta hasta que el jugador puede costear su primera mejora, la fila `_auto_row` aparece recién al comprar el primer ayudante, y las acciones destructivas (reencarnación *Potlatch* y borrado de guardado) exigen doble confirmación.
- **Modo manual al rejugar desde Galería:** Al elegir una obra en `GalleryModal`, `main.gd` pausa la automatización (`set_automation_paused(true)`) para priorizar el disfrute manual, reactivable en cualquier momento.

## Trampas comunes / Red Flags

- **`mouse_filter = Control.MOUSE_FILTER_IGNORE`:** Los contenedores raíz de `HUD` y `ShopSidebar` cubren toda la pantalla (`PRESET_FULL_RECT`). Si no ignoran el ratón en sus áreas vacías, bloquean todo *raycast* hacia las piezas 3D de `PuzzleBoard`.
- **Respetar el voto `blind_canvas`:** `HUD` debe ocultar automáticamente `_ref_overlay` cuando el voto "Sin referencia" está activo (`_on_vows_changed`).

## Referencias verificadas

- [Godot Engine — Documentación oficial](https://docs.godotengine.org/en/stable/)
- [Game Programming Patterns](https://gameprogrammingpatterns.com/)
