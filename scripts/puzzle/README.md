# `scripts/puzzle/` — Geometría, Tablero, Clústeres y Salón

Aquí vive toda la simulación física y espacial del rompecabezas en 3D: desde cortar la pintura con curvas de Bézier hasta organizar mesas satélite en el Acto II.

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`jigsaw_generator.gd`](jigsaw_generator.gd) | `JigsawGenerator`: genera signos de encastre (`h_edges`, `v_edges`), `shape_code` y agrupa colores con K-means++ determinista para las bandejas. |
| [`jigsaw_mesh_builder.gd`](jigsaw_mesh_builder.gd) | `JigsawMeshBuilder`: construye cada pieza como un `ArrayMesh` de 2 superficies (arte superior + borde de cartón 3D) usando curvas Bézier cúbicas de 3 segmentos estilo Draradech. |
| [`puzzle_piece.gd`](puzzle_piece.gd) | `PuzzlePiece`: nodo de cada pieza; gestiona volteo (`toggle_flip() -> bool`, `is_flipping()`), elevación, hover y parámetros *per-instance* del shader. |
| [`puzzle_cluster.gd`](puzzle_cluster.gd) | `PuzzleCluster`: agrupa piezas conectadas, mantiene `origin_world_pos`, rotación discreta y `frontier_pieces` libres para acelerar búsquedas. |
| [`puzzle_board.gd`](puzzle_board.gd) | `PuzzleBoard`: orquesta la mesa principal, *raycasting*, arrastre, rotación (`R`/`Q`/`E` + rueda), *auto-aim* de encastre (`AUTO_AIM_ROT_TOL_RAD`), señales de tutorial, barajado y construcción de puzzles. |
| [`sorting_plate.gd`](sorting_plate.gd) | `SortingPlate`: bandeja móvil por grupo de color que da bonos a los ayudantes y conserva la rotación de las piezas soltadas. |
| [`puzzle_box.gd`](puzzle_box.gd) / [`puzzle_box_bottom.gd`](puzzle_box_bottom.gd) | Tapa con el arte de referencia (y velo del desafío `blind_canvas`) + base de caja que hereda de `SortingPlate` como bandeja gratuita con margen interior para las pestañas. |
| [`table_furniture.gd`](table_furniture.gd) | Mesas procedurales (`FeltTable`, patas, esquineros de bronce) con `build()` y `resize()` separados. |
| [`hall_manager.gd`](hall_manager.gd) / [`hall_table.gd`](hall_table.gd) | `HallManager` y `HallTable`: administran hasta 8 mesas visibles alrededor de la mesa central e ingresos pasivos del multiverso. |
| [`void_fog.gd`](void_fog.gd) | `VoidFog`: plano procedural debajo de las mesas que activa y evoluciona el shader `void_warp.gdshader` según `reincarnation_count` (vacío → bruma → nebulosa → *Warp* suave) y el modo *Cozy*. |

## Decisiones de diseño ("¿Por qué así y no de la forma obvia?")

- **`ArrayMesh` + 2 `ShaderMaterial` compartidos en vez de 1.000 `Sprite3D`:** Con 1.000 piezas en pantalla, usar `Sprite3D` o materiales únicos dispararía *draw calls* y texturas duplicadas. En su lugar, `PuzzleBoard` crea solo `_shared_piece_mat` y `_shared_back_mat`, y cada `PuzzlePiece` actualiza únicamente el `instance uniform vec4 piece_state`. Además, las piezas llaman `set_process(false)` en reposo (`wake_animation()` las reactiva).
- **K-means++ sobre el cuadro real:** Clasificar piezas por matiz fijo falla en cuadros tenebristas como Rembrandt (todo cae en "oscuro" o "piel"). `_cluster_painting_colors` adapta los 6 centroides a la paleta real de cada pintura.
- **Separar `build()` y `resize()` en `TableFurniture`:** Permite ampliar la mesa al investigar `table_ext_1` o `table_ext_2` sin destruir ni regenerar el árbol de nodos.
- **Anclaje suave del clúster principal (`main_blob`):** El tablero mantiene el grupo más grande cerca de `STARTER_ANCHOR`, pero cede el control (`main_blob_player_anchored`) apenas el jugador lo mueve.

## Trampas comunes / Red Flags

- **Winding horario en Godot 4:** Con `cull_back`, la cara superior `+Y` exige orden horario visto desde arriba: `(v1 - v0).cross(v2 - v0).y < 0`. `JigsawMeshBuilder` corrige triángulos invertidos tras triangular.
- **Signo de rotación en plano XZ:** En Godot, `Vector2.rotated(+theta)` equivale a `rotation.y = -theta` (`PuzzlePiece.set_rotation_rad_immediate`).
- **Pestaña `3D` vs. `Game` en el editor:** `TableFurniture` se genera por código en `_ready()`; en la pestaña `3D` la escena se ve vacía hasta ejecutar el juego o inspeccionar el árbol `Remote`.

## Referencias verificadas

- [Godot Docs — Procedural Geometry (`ArrayMesh`)](https://docs.godotengine.org/en/stable/tutorials/3d/procedural_geometry/arraymesh.html)
- [Draradech — Jigsaw Puzzle Generator](https://draradech.github.io/jigsaw/jigsaw.html)
- [Wikipedia — K-means++](https://es.wikipedia.org/wiki/K-means%2B%2B)
- [Primer on Bézier Curves (Freya Holmér)](https://www.youtube.com/watch?v=aVwxzDHniEw)
