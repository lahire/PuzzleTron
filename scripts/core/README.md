# `scripts/core/` — Núcleo, Estado, Economía y Persistencia

Esta carpeta agrupa los **Autoloads** globales y utilidades centrales que sostienen toda la partida, desde los números astronómicos del Acto II hasta el audio procedural.

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`game_catalog.gd`](game_catalog.gd) | Clase `GameCatalog` (`RefCounted`). Fuente única de verdad para datos estáticos (tiers, mejoras, investigación, habilidades de prestigio, reglas de desafío, temas de mesa y paletas) e IDs tipados (`UpgradeId`, `ResearchId`, `SkillId`, `VowId`, `ThemeId`, `PaletteId`) para evitar strings mágicos repetidos en código y tests. |
| [`game_state.gd`](game_state.gd) | Autoload `GameState`. Mantiene el estado mutable de la partida (créditos, tiers, mejoras, investigación, reglas de desafío, prestigio/Epifanía, cosméticos), re-exporta las tablas de `GameCatalog` por compatibilidad y emite señales hacia el mundo 3D y la UI. |
| [`big_number.gd`](big_number.gd) | Clase `BigNumber` (`RefCounted`) con `mantissa` + `exponent` normalizados en base 10 para operar cifras de `1e4` a `1e20+` y formatearlas (`K`, `M`, `1.00e20`). |
| [`painting_library.gd`](painting_library.gd) | Clase `PaintingLibrary` (`Node`). Carga el catálogo estático `res://assets/paintings/paintings_catalog.json`, evita repetir obras en una ventana de `NO_REPEAT_WINDOW = 10` puzzles y cachea miniaturas (`_thumb_cache`). |
| [`save_manager.gd`](save_manager.gd) | Autoload `SaveManager`. Serializa y restaura `user://puzzletron_save.json` (versión 2) cada `15s` y ante hitos clave. |
| [`sfx_synth.gd`](sfx_synth.gd) | Autoload `SfxSynth`. Sintetiza efectos PCM16 en memoria (`AudioStreamWAV`) con un pool rotativo de 8 `AudioStreamPlayer` (`pickup`, `drop`, `snap`, `fumble`, `buy`, `complete`), sin archivos `.wav`/`.ogg`. |

## Decisiones de diseño ("¿Por qué así y no de la forma obvia?")

- **Catálogo estático vs. estado mutable:** `GameCatalog` guarda todas las tablas inmutables (`TIERS`, `UPGRADE_DEFS`, `RESEARCH_DEFS`, `SKILL_DEFS`, `VOW_DEFS`, `TABLE_THEMES`, `HELPER_PALETTES`) y sus IDs tipados, mientras que `GameState` solo gestiona el estado mutable en runtime y las fórmulas económicas. Del mismo modo, `PaintingLibrary` separa los metadatos del catálogo JSON del progreso (`GameState.solved_paintings`). Separar datos inmutables del estado evita ensuciar el guardado, facilita balancear o traducir textos y evita repetir strings mágicos entre el código y `tests/smoke_test.gd`.
- **`BigNumber` en lugar de `float` o `int`:** Un `int` de 64 bits o un `float` pierden precisión entera mucho antes de `1e20` piezas. Guardar `(mantissa, exponent)` permite sumar, multiplicar y comparar economías incrementales sin *overflow* ni pérdida de decimales significativos.
- **`if` vs. `match`:** En `game_state.gd` se usa `match` cuando se mapea un conjunto discreto y cerrado de niveles (como `get_face_down_ratio()` según `upright_unbox`), mientras que `if/elif` o guardas tempranas resuelven rangos continuos o prioridades (`_process`, `can_afford`, `BigNumber.add`).
- **Guardado por eventos + intervalo:** `SaveManager` escucha señales críticas (`upgrade_purchased`, `puzzle_completed`, `reincarnated`, etc.) para guardar al instante sin esperar al temporizador de `15s`.

## Trampas comunes / Red Flags

- **No romper `reset_state()`:** Cada campo nuevo en `GameState` debe reiniciarse en `reset_state()` y considerarse en `SaveManager.serialize_state()` / `deserialize_state()`.
- **Normalizar tras cada operación:** En `BigNumber`, cualquier operación aritmética debe pasar por `_init()` / `_normalize()`, o los exponentes se desalinean al comparar.
- **Audio silenciado por defecto:** `SfxSynth.muted` arranca en `true` (`tests/smoke_test.gd` lo verifica) para respetar ejecuciones web y *headless*.

## Referencias verificadas

- [Godot Docs — Singletons (Autoload)](https://docs.godotengine.org/en/stable/tutorials/scripting/singletons_autoload.html)
- [Game Programming Patterns](https://gameprogrammingpatterns.com/)
- [Godot Engine — Documentación oficial](https://docs.godotengine.org/en/stable/)
