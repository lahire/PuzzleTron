# `scripts/agents/` — Ayudantes Autónomos y Speed-Puzzling

Esta carpeta modela la automatización visible sobre la mesa: manos fantasma que arman el rompecabezas, ojos ordenadores que llenan bandejas y saltadores que voltean piezas boca abajo.

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`table_agent.gd`](table_agent.gd) | `TableAgent`: clase base 3D común (cono/octaedro, halo luminoso, movimiento XZ, paletas cosméticas y gestión segura de reservas `reserved_by`). |
| [`auto_cursor.gd`](auto_cursor.gd) | `AutoCursor`: mano fantasma con estrategias de *speed-puzzling* (`BORDER`, `ISLAND`, `SHAPE`), rotación automática, margen de error humano (*fumble*) y modo *Blink-Teleport*. |
| [`color_sorter.gd`](color_sorter.gd) | `ColorSorter`: ojo fantasma que recoge piezas boca arriba sueltas y las lleva a su `SortingPlate` coincidente o pila de color. |
| [`piece_flipper.gd`](piece_flipper.gd) | `PieceFlipper`: agente dedicado a buscar piezas boca abajo y voltearlas de a 1 o en lotes de 3 (`batch_flipping`). |
| [`agent_manager.gd`](agent_manager.gd) | `AgentManager`: sincroniza la cantidad de nodos de cada tipo con `GameState`, aplica cambios cosméticos y resetea reservas al pausar o cambiar de tablero. |

## Decisiones de diseño

- **¿Por qué existe el modo *Blink-Teleport*?:** Cuando el jugador acumula muchos ayudantes o velocidad (`cursor_agility >= 4` o `total_agents >= 10` en `GameState.is_teleport_mode_active()`), simular decenas de máquinas de estados desplazándose cuadro a cuadro sobre la mesa encarece el bucle por frame. En modo *Blink-Teleport*, cada agente (`AutoCursor`, `ColorSorter`, `PieceFlipper`) salta directo a su destino al cumplirse su ciclo temporal, conservando el ritmo visual de *Cookie Clicker* sin sacrificar FPS.
- **Estrategias inspiradas en *speed-puzzling* competitivo:** Los `AutoCursor` rotan entre armar bordes (`BORDER`), construir islas de color (`ISLAND`) y buscar siluetas (`SHAPE`). Además priorizan drenar piezas ya clasificadas en bandejas (`find_any_plated_frontier_match`) para aprovechar sus bonos de velocidad y precisión, e incluso simulan fallos ocasionales (`FUMBLE_COLOR`).
- **`match` vs. `if`:** Las máquinas de estado finitas (`State.IDLE`, `SEEKING`, `CARRYING`, `ATTEMPTING`, `FUMBLE_RETURN`, `COOLDOWN`) y el despacho por `Strategy` usan `match` por claridad y exhaustividad sobre `enum`, mientras que las validaciones de pausa, reserva o prioridad global usan guardas `if` tempranas.
- **Tensión manual vs. automatización:** El voto `pure_hand` pausa toda automatización para devolver el desafío al jugador; si el jugador toca una pieza reservada, `interrupt_piece()` cede el control al instante.

## Trampas comunes / Red Flags

- **Reservas huérfanas:** Todo agente que cambie de estado, entre en pausa o pase a *Blink-Teleport* debe liberar `reserved_by` (`release_all_reservations()` o `unreserve_all(self)`), o esas piezas quedarán bloqueadas para siempre.
- **Reducción al reencarnar:** `AgentManager.sync_agents()` usa bucles `while` tanto para crear como para `queue_free()` excedentes; asumir que los niveles solo suben rompe el prestigio.

## Referencias

- [Game Programming Patterns](https://gameprogrammingpatterns.com/)
- [Godot Engine — Documentación oficial](https://docs.godotengine.org/en/stable/)
