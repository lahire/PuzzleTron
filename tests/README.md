# `tests/` — Suite de Pruebas Headless (*Smoke Tests*)

Suite automatizada pensada para ejecutarse en modo *headless* (`make test`) y detectar regresiones críticas de geometría, economía, agentes, UI y guardado en segundos.

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`smoke_test.tscn`](smoke_test.tscn) | Escena raíz mínima que instancia el script de pruebas al arrancar Godot. |
| [`smoke_test.gd`](smoke_test.gd) | Ejecuta las aserciones en `_ready()` y finaliza el proceso con `get_tree().quit(0)` si todo pasa o `quit(1)` si hay fallos. |

## Qué verifica la suite

1. **`_test_big_number`:** Sumas en `1e20` y formato científico (`3.50e20`).
2. **`_test_draradech_meshes`:** Topología de `300` piezas (`20x15`), 2 superficies por `ArrayMesh` y *winding* horario correcto para caras `+Y`.
3. **`_test_painting_library_no_repeat`:** Carga local de `>= 100` pinturas y regla de no repetición en 10 obras seguidas.
4. **`_test_main_scene_full_loop`:** Instancia `res://scenes/main.tscn` completa y valida `SfxSynth.muted == true`, `PuzzleBox`, doble clic sobre el box proyectado con `cam.unproject_position()`, overlay de referencia, volteo/rotación/encastre, `SortingPlate`, `AgentManager` (incluyendo *Blink-Teleport*), tablero de `1000` piezas, límites de mesa, desafíos (`blind_canvas`, `pure_hand`, `shadow_spread`), mejoras instantáneas, cosméticos, Ascenso (con bloqueo anti-spam) y `HallManager`.
5. **`_test_tutorial_and_trackpad_ux`:** Verifica `TutorialOverlay` (altura compacta, pasos 1→4 con `0/3` flips y cierre al abrir la tienda), rotación con `R`, preservación de rotación en bandejas, activación estricta de Blink por velocidad, reparto de `PieceFlipper` en Blink, botón clickeable `ENTER THE PUZZLEVERSE!`, compra en bloque (`10x`), asistentes sin tope + límite visual 3D (`24`), logros + buff pasivo y toasts en el HUD.
6. **`_test_save_manager_roundtrip`:** Serialización y deserialización completa de `SaveManager` (incluyendo `tutorial_completed`, `current_painting_id`, `total_pieces_connected` y `unlocked_achievements`).

## Decisiones de diseño ("¿Por qué así y no de la forma obvia?")

- **Por qué `SaveManager.auto_save_enabled = false` al inicio:** Los Autoloads (`SaveManager`, `GameState`, `SfxSynth`) se cargan antes que `smoke_test.gd`. Si no se desactiva el autoguardado y se llama a `GameState.reset_state()` en las líneas 18–19, el test leería el `user://puzzletron_save.json` real del desarrollador (contaminando el estado inicial) o lo sobrescribiría al dispararse señales de compra/reencarnación durante la prueba.
- **Uso de `.free()` al cerrar nodos creados en tests:** En una corrida síncrona/*headless* que termina con `quit()`, liberar `PaintingLibrary` y `main_inst` con `free()` evita falsos avisos de instancias huérfanas al salir.

## Trampas comunes / Red Flags

- **No olvidar `await` donde hay físicas:** Las pruebas que usan `unproject_position` o colisiones esperan `physics_frame` antes de simular eventos en `board._unhandled_input(ev)`.
- **Estado mutado entre sub-tests:** Si agregás un nuevo caso dentro de `_test_main_scene_full_loop()`, recordá que comparte escena y `GameState` con los anteriores.

## Referencias verificadas

- [Godot Engine — Documentación oficial](https://docs.godotengine.org/en/stable/)
- [Godot Docs — Procedural Geometry (`ArrayMesh`)](https://docs.godotengine.org/en/stable/tutorials/3d/procedural_geometry/arraymesh.html)
