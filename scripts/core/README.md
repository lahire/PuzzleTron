# `scripts/core/` — Núcleo, Estado, Economía y Persistencia

Esta carpeta agrupa los **Autoloads** globales y utilidades centrales que sostienen toda la partida, desde los números astronómicos del Acto II hasta el audio procedural.

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`game_catalog.gd`](game_catalog.gd) | Clase `GameCatalog` (`RefCounted`). Fuente única de verdad para datos estáticos (tiers, mejoras sin límite de nivel, mejoras instantáneas de hitos, habilidades de Ascenso, desafíos, logros, temas de mesa y paletas) e IDs tipados (`UpgradeId`, `ResearchId`, `SkillId`, `VowId`, `ThemeId`, `PaletteId`, `AchievementId`). |
| [`game_state.gd`](game_state.gd) | Autoload `GameState`. Mantiene el estado mutable de la partida (créditos, tiers, compra en bloque `1/10/100/Max`, mejoras instantáneas, desafíos, Ascenso / Prestige Stars `★`, logros con buff pasivo global y cosméticos), re-exporta las tablas de `GameCatalog` y emite señales hacia el mundo 3D y la UI. |
| [`big_number.gd`](big_number.gd) | Clase `BigNumber` (`RefCounted`) con `mantissa` + `exponent` normalizados en base 10 para operar cifras de `1e4` a `1e20+` y formatearlas (`K`, `M`, `1.00e20`). |
| [`painting_library.gd`](painting_library.gd) | Clase `PaintingLibrary` (`Node`). Carga el catálogo estático `res://assets/paintings/paintings_catalog.json`, evita repetir obras en una ventana de `NO_REPEAT_WINDOW = 10` puzzles y cachea miniaturas (`_thumb_cache`). |
| [`save_manager.gd`](save_manager.gd) | Autoload `SaveManager`. Serializa y restaura `user://puzzletron_save.json` (versión 2) con espejo síncrono en `window.localStorage` para Web (GitHub Pages), debounce diferido por frame y persistencia de `current_painting_id`, tutorial y logros. |
| [`sfx_synth.gd`](sfx_synth.gd) | Autoload `SfxSynth`. Sintetiza efectos PCM16 en memoria (`AudioStreamWAV`) con un pool rotativo de 8 `AudioStreamPlayer` (`pickup`, `drop`, `snap`, `fumble`, `buy`, `complete`), sin archivos `.wav`/`.ogg`. |

## Decisiones de diseño ("¿Por qué así y no de la forma obvia?")

- **Catálogo estático vs. estado mutable:** `GameCatalog` guarda todas las tablas inmutables (`TIERS`, `UPGRADE_DEFS`, `RESEARCH_DEFS`, `SKILL_DEFS`, `VOW_DEFS`, `TABLE_THEMES`, `HELPER_PALETTES`) y sus IDs tipados, mientras que `GameState` solo gestiona el estado mutable en runtime y las fórmulas económicas. Del mismo modo, `PaintingLibrary` separa los metadatos del catálogo JSON del progreso (`GameState.solved_paintings`). Separar datos inmutables del estado evita ensuciar el guardado, facilita balancear o traducir textos y evita repetir strings mágicos entre el código y `tests/smoke_test.gd`.
- **`BigNumber` en lugar de `float` o `int`:** Un `int` de 64 bits o un `float` pierden precisión entera mucho antes de `1e20` piezas. Guardar `(mantissa, exponent)` permite sumar, multiplicar y comparar economías incrementales sin *overflow* ni pérdida de decimales significativos.
- **`if` vs. `match`:** En `game_state.gd` se usa `match` cuando se mapea un conjunto discreto y cerrado de niveles (como `get_face_down_ratio()` según `upright_unbox`), mientras que `if/elif` o guardas tempranas resuelven rangos continuos o prioridades (`_process`, `can_afford`, `BigNumber.add`).
- **Compra en bloque y sin tope artificial:** Los asistentes y multiplicadores usan `max_level: 0` (ilimitados, frenados solo por costo exponencial). `get_bulk_upgrade_cost()` usa la serie geométrica y `get_max_affordable_count()` búsqueda binaria O(log N) para soportar `Buy 1 / 10 / 100 / Max` hasta `1e20+`.
- **Modos de juego (`PlayMode`) y *Golden Frenzy*:** `GameState` expone `MANUAL`, `HYBRID` (default) y `FULL_IDLE`, persistidos en `SaveManager`. Cuando el jugador humano encastra una pieza *Keystone* o une dos *Macro-Bags*, recibe un bono instantáneo `10×` y activa/refresca `20s` de *Golden Frenzy* (`4×` Créditos y `1.5×` velocidad de ayudantes).
- **Ascenso anti-spam y mejoras instantáneas:** Las técnicas de `RESEARCH_DEFS` se desbloquean al instante sin barra de espera, y tras el primer Ascenso `get_next_ascension_credit_threshold()` exige ganar créditos crecientes (`1e5`, `1e7`, `1e9`...) en la partida actual para poder volver a ascender.
- **Guardado por eventos con debounce + Web `localStorage`:** `SaveManager` agrupa múltiples señales del mismo frame (`_flush_event_save.call_deferred()`) y bloquea guardados recursivos durante `load_game()`. En Web espeja síncronamente a `localStorage` (con fallback a `user://` si falla o se corrompe) para evitar pérdidas por el flush asíncrono de IndexedDB al cerrar la pestaña.

## Trampas comunes / Red Flags

- **No romper `reset_state()`:** Cada campo nuevo en `GameState` debe reiniciarse en `reset_state()` y considerarse en `SaveManager.serialize_state()` / `deserialize_state()`.
- **Normalizar tras cada operación:** En `BigNumber`, cualquier operación aritmética debe pasar por `_init()` / `_normalize()`, o los exponentes se desalinean al comparar.
- **Audio silenciado por defecto:** `SfxSynth.muted` arranca en `true` (`tests/smoke_test.gd` lo verifica) para respetar ejecuciones web y *headless*.

## Cómo agregar cosas nuevas

- **Nueva mejora de tienda:** Agregá la constante en `GameCatalog.UpgradeId`, su definición en `UPGRADE_DEFS` y su orden en `UPGRADE_ORDER` dentro de [`game_catalog.gd`](game_catalog.gd). Sumá el ícono 64×64 en [`assets/ui/icon_<id>.png`](../../assets/ui/README.md) (o mapealo en `UiTheme.UPGRADE_ICON_MAP` si el archivo usa otro nombre).
- **Nueva mejora instantánea de hitos:** Declarala en `GameCatalog.ResearchId`, definila en `RESEARCH_DEFS` y `RESEARCH_ORDER`, y consultá `GameState.has_research(ResearchId.<ID>)` en el método de [`game_state.gd`](game_state.gd) o tablero donde aplique el efecto.
- **Nuevo logro:** Agregá la clave en `GameCatalog.AchievementId`, su ficha en `ACHIEVEMENT_DEFS` y `ACHIEVEMENT_ORDER`, y la condición con `_unlock_achievement(AchievementId.<ID>)` dentro de `GameState.check_achievements()`.
- **Nuevo tema de mesa, paleta o frase del ticker:** Sumá la entrada en `TABLE_THEMES` + `TABLE_THEME_ORDER`, `HELPER_PALETTES` + `HELPER_PALETTE_ORDER`, o añadí strings a `TICKER_LINES_EARLY`, `TICKER_LINES_MID` o `TICKER_LINES_COSMIC` en [`game_catalog.gd`](game_catalog.gd); la UI y el guardado los detectan solos.

## Referencias verificadas

- [Godot Docs — Singletons (Autoload)](https://docs.godotengine.org/en/stable/tutorials/scripting/singletons_autoload.html)
- [Game Programming Patterns](https://gameprogrammingpatterns.com/)
- [Godot Engine — Documentación oficial](https://docs.godotengine.org/en/stable/)
