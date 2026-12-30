# `tests/` — Suite de Pruebas Headless (*Smoke Tests*)

Suite automatizada pensada para ejecutarse en modo *headless* (`make test`) y detectar regresiones críticas de geometría, economía, agentes, UI y guardado en segundos (**243 aserciones** en total).

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`smoke_test.tscn`](smoke_test.tscn) | Escena raíz mínima que instancia el script de pruebas al arrancar Godot. |
| [`smoke_test.gd`](smoke_test.gd) | Ejecuta las aserciones en `_ready()` y finaliza el proceso con `get_tree().quit(0)` si todo pasa o `quit(1)` si hay fallos. |

## Qué verifica la suite

1. **`_test_big_number`:** Sumas en `1e20` y formato científico (`3.50e20`).
2. **`_test_draradech_meshes`:** Topología de `300` piezas (`20x15`), 2 superficies por `ArrayMesh` y *winding* horario correcto para caras `+Y`.
3. **`_test_painting_library_no_repeat`:** Carga local de `>= 100` pinturas y regla de no repetición en 10 obras seguidas.
4. **`_test_infinite_gallery_and_remote_manifest`:** Verifica las 153 obras locales + `>= 150` entradas remotas en `remote_manifest.json` (licencia estricta PD/CC0, URLs `upload.wikimedia.org`, metadatos sin `QS:` ni duplicados vía `clean_wikimedia_metadata()`) y la selección *Unsolved-First* en el caso 152/153.
5. **`_test_economy_2_0`:** Valida la curva de 14 tiers (`Mini 50` → `Universo 1e20`), umbrales de Ascenso (`1e9`, `1e11`), nuevas mejoras (`APP_BENCH`, `CURATOR_LOUPE`, `NIGHT_SHIFT`), investigaciones (`FRENZY_MASTERY`, `GALLERY_CURATION`, `CHRONO_ARCHIVE`, `HYPER_SYNERGY`), habilidades (`OFFLINE_VAULT`, `ASCENDED_MOMENTUM`) y escalado suave en `CURSOR_AGILITY` arriba de Nv. 15.
6. **`_test_offline_progress_unit`:** Comprueba umbral mínimo (`< 60s` otorga `0 Cr`), cálculo al `25%` base, tope base de `8h` y ampliación a `16h` con `OFFLINE_VAULT` + `CHRONO_ARCHIVE`.
7. **`_test_main_scene_full_loop`:** Instancia `res://scenes/main.tscn` completa y valida `SfxSynth.muted == true`, `PuzzleBox`, doble clic sobre el box proyectado con `cam.unproject_position()`, overlay de referencia, volteo/rotación/encastre, `SortingPlate`, `AgentManager` (incluyendo *Blink-Teleport*), tablero de `1000` piezas, límites de mesa, desafíos (`blind_canvas`, `pure_hand`, `shadow_spread`), mejoras instantáneas, cosméticos, Ascenso (con bloqueo anti-spam), `HallManager`, **`_test_offline_progress_and_save_v3`** (Save v3 + `last_saved_unix` + modal offline + *clock-skew* negativo + JSON corrupto + reset limpio v2 → v3 con modal Economy 2.0) y **`_test_esc_menu_and_credits_modal`** (prioridad de `ESC`: visor de referencia → Créditos → Menú Esc → reapertura).
8. **`_test_tutorial_and_trackpad_ux`:** Verifica `TutorialOverlay` (altura compacta, pasos 1→4 con `0/3` flips y cierre al abrir la tienda), rotación con `R`, preservación de rotación en bandejas, activación estricta de Blink por velocidad, reparto de `PieceFlipper` en Blink, botón clickeable `ENTER THE PUZZLEVERSE!`, y toda la batería de **Fase 3A/3B/3C/3D**: compra en bloque (`10x` / `Max`), asistentes sin tope + límite visual 3D (`24`), mejoras instantáneas, logros + buff pasivo y toasts en el HUD, texturas e íconos de `UiTheme`, hitos `25+` manos (`2×`), *flavor ticker*, bono de Galería, ritual *Hold-to-Ascend* de `1s` + portal, nombres cortos de tiers, niebla progresiva `VoidFog` + modo *Cozy*, manos 3D ascendidas en Blink, piezas *Keystone*, `4–6` *Macro-Bags* (`2×2` / `3×2`), *Golden Frenzy* (`⚡ FRENZY x4`) y selector de 3 modos (`Manual | Hybrid | Full Idle`).
9. **`_test_save_manager_roundtrip`:** Serialización y deserialización completa de `SaveManager` v3 (incluyendo `tutorial_completed`, `current_painting_id`, `total_pieces_connected` y `unlocked_achievements`).

## Decisiones de diseño ("¿Por qué así y no de la forma obvia?")

- **Por qué `SaveManager.auto_save_enabled = false` al inicio:** Los Autoloads (`SaveManager`, `GameState`, `SfxSynth`) se cargan antes que `smoke_test.gd`. Si no se desactiva el autoguardado y se llama a `GameState.reset_state()` en las líneas 18–19, el test leería el `user://puzzletron_save.json` real del desarrollador (contaminando el estado inicial) o lo sobrescribiría al dispararse señales de compra/reencarnación durante la prueba.
- **Uso de `.free()` al cerrar nodos creados en tests:** En una corrida síncrona/*headless* que termina con `quit()`, liberar `PaintingLibrary` y `main_inst` con `free()` evita falsos avisos de instancias huérfanas al salir.

## Trampas comunes / Red Flags

- **No olvidar `await` donde hay físicas:** Las pruebas que usan `unproject_position` o colisiones esperan `physics_frame` antes de simular eventos en `board._unhandled_input(ev)`.
- **Estado mutado entre sub-tests:** Si agregás un nuevo caso dentro de `_test_main_scene_full_loop()`, recordá que comparte escena y `GameState` con los anteriores.

## Cómo agregar un nuevo test

1. Creá una función `func _test_mi_feature() -> void:` en [`smoke_test.gd`](smoke_test.gd) (o `await` si instancia escenas/espera frames) y llamala desde `_ready()`.
2. Empezá reiniciando el estado con `GameState.reset_state()` para no depender de pruebas previas; si instanciás nodos o `main.tscn`, esperá `await get_tree().process_frame` y liberalos al terminar (`queue_free()` / `free()`).
3. Validá cada condición con `_assert(condicion, "Etiqueta: descripción clara")`.
4. Ejecutá `make test` en `PuzzleTron/` (corre `godot --headless --path . res://tests/smoke_test.tscn`) y confirmá `=== ALL TESTS PASSED ===`.

## Referencias verificadas

- [Godot Engine — Documentación oficial](https://docs.godotengine.org/en/stable/)
- [Godot Docs — Procedural Geometry (`ArrayMesh`)](https://docs.godotengine.org/en/stable/tutorials/3d/procedural_geometry/arraymesh.html)
