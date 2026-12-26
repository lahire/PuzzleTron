# `shaders/` — Materiales Procedurales y Feedback de Piezas

Alberga los shaders espaciales (`spatial`) escritos en el lenguaje de shading de Godot 4 para renderizar hasta 1.000 piezas simultáneas y el tapete completo de la mesa sin depender de texturas extra.

## Responsabilidad y archivos

| Archivo | Rol principal |
| :--- | :--- |
| [`jigsaw_piece.gdshader`](jigsaw_piece.gdshader) | Dibuja tanto el anverso de la pintura (`UV`) como el reverso de cartón kraft (`UV2` procedural), además del resaltado rojo pulsante (`highlight_facedown_global`), hover, tinte de bandeja, destello al encastrar y brillo dorado pulsante (`piece_state.w`) para piezas *Keystone* y *Macro-Bags* listas. |
| [`felt_table.gdshader`](felt_table.gdshader) | Genera de forma procedural el paño de la mesa: degradado radial, textura tejida (`hash21` + ondas seno), marco doble de bronce (`outer_trim`, `inner_trim`) y borde oscuro de caoba (`min_edge < 0.015`). |
| [`void_warp.gdshader`](void_warp.gdshader) | Niebla procedural suave bajo las mesas (`VoidFog`) con ruido fBm de 3 octavas y remolino lento controlado por `warp_stage` (`0..1`), `opacity_scale` y `speed_scale` (compatible con WebGL2 y modo *Cozy*). |

## Decisiones de diseño ("¿Por qué así y no de la forma obvia?")

- **Solo 2 `ShaderMaterial` compartidos + `instance uniform vec4 piece_state`:** Crear un `Material` distinto por cada una de las 1.000 piezas desbordaría cambios de estado en GPU y memoria de uniforms. Al compartir solo 2 materiales (`is_back_face = false` y `true`), toda variación individual (`x = hover_amount`, `y = flash_amount`, `z = plated_tint`) viaja en un único `vec4` por instancia (`set_instance_shader_parameter`), manteniendo el loteo eficiente.
- **`UV` vs. `UV2` en el mismo mesh:** La cara superior del `ArrayMesh` guarda en `UV` las coordenadas globales del cuadro (`0..1`) y en `UV2` las coordenadas locales de la pieza. Así, cuando `is_back_face = true`, el shader dibuja la trama diagonal y el anillo central centrados en cada pieza individual sin necesidad de otra malla.
- **Tapete 100% procedural:** `felt_table.gdshader` evita cargar texturas grandes de fieltro y permite cambiar de tema cosmético al instante actualizando solo `center_color`, `edge_color` y `trim_color`.

## Trampas comunes / Red Flags

- **No poner `is_face_down` como `instance uniform` para cambiar textura:** Separar cara y dorso en dos materiales compartidos evita ramas pesadas y problemas de límites de uniforms por instancia en web/desktop con 1.000+ piezas.
- **Clamp de `UV` en bordes:** `jigsaw_piece.gdshader` hace `clamp(UV, vec2(0.001), vec2(0.999))` con `repeat_disable` para evitar sangrado de píxeles en los bordes del cuadro.
- **Espacios de color:** Los uniformes de color (`center_color`, `edge_color`, `trim_color`, `painting_tex`) deben declararse con `: source_color` para que Godot realice la conversión sRGB a lineal correctamente.

## Referencias verificadas

- [Godot Docs — Spatial Shader Reference](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/spatial_shader.html)
- [Godot Engine — Documentación oficial](https://docs.godotengine.org/en/stable/)
