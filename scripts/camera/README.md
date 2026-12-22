# `scripts/camera/` — Cámara Orbital sobre el Tablero

Controla el punto de vista sobre el escritorio 3D con un encuadre inclinado estilo *Cultist Simulator* que permite manipular piezas con precisión sin perder perspectiva espacial.

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`table_camera.gd`](table_camera.gd) | `TableCamera` (`Camera3D`): gestiona paneo con botón derecho/central del ratón, teclado (`WASD` / flechas), zoom con rueda (`min_distance = 5.2` a `max_distance`), atajo `R` (`reset_view()`), enfoque puntual (`focus_world_point()`) y límites dinámicos (`set_table_bounds()`). |

## Decisiones de diseño ("¿Por qué así y no de la forma obvia?")

- **Paneo por intersección exacta contra el plano `y = 0` (`_ray_to_table`):** En vez de desplazar la cámara sumando píxeles del ratón multiplicados por un factor fijo, al presionar clic derecho/medio se proyecta un rayo al plano del tapete (`t = -origin.y / dir.y`). En cada movimiento se calcula cuánto se desplazó ese punto del mundo respecto al ancla inicial (`_pan_anchor_world - current_world`). Así, la mesa queda "pegada" 1:1 bajo el cursor sin importar el zoom o el `pitch_degrees = 65.0`.
- **Velocidad de teclado proporcional al zoom:** En `_process()`, el desplazamiento con `WASD` multiplica `keyboard_pan_speed` por `_current_distance / default_distance`, evitando que moverse de cerca sea frenético o de lejos resulte lentísimo.
- **Amortiguación suave en `_process()`:** Tanto `_current_focus` como `_current_distance` interpolan hacia sus objetivos (`lerp` con `delta * 12.0`), suavizando saltos al centrar mesas o usar la rueda del ratón.
- **Límites elásticos (`set_table_bounds`):** La cámara no usa constantes rígidas; cuando el jugador investiga expansiones de mesa o desbloquea las mesas satélite de `HallManager` (`hall_active = true`), amplía `pan_bounds_x`, `pan_bounds_z` y `max_distance` hasta `112.0`.

## Trampas comunes / Red Flags

- **Cuidado con `dir.y` casi nulo:** `_ray_to_table()` protege contra divisiones por cero (`absf(dir.y) < 0.0001`). Si algún cambio futuro permitiera bajar el `pitch_degrees` cerca del horizonte, este resguardo evita `INF` o `NaN` en `_target_focus`.
- **Consumir eventos manejados:** El paneo y el zoom llaman a `get_viewport().set_input_as_handled()` para que arrastrar la cámara no dispare interacciones accidentales en `PuzzleBoard`.

## Referencias

- [Godot Engine — Documentación oficial](https://docs.godotengine.org/en/stable/)
