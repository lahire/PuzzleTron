## Mesa 3D generada por código: define tanto la mesa principal (#1) como las 8 mesas del fondo.
## Enmarca el "círculo mágico" (*Homo Ludens*) donde vive el rompecabezas sin depender de un `.tscn` aparte.
class_name TableFurniture
extends Node3D

# OJO en Godot 4.x: pestaña 3D vs. pestaña Game (y el árbol Remote).
# Al apretar F5, el juego corre dentro de la pestaña Game; si volvés a la pestaña 3D
# vas a ver el escenario vacío porque la vista 3D solo muestra `scenes/main.tscn` estático,
# y TableFurniture se instancia por código en `_ready()`.
# Para inspeccionar estos nodos en vivo (FeltTable, BrassCorner_0, TableLeg_2),
# activá "Remote" arriba a la izquierda en el panel Scene.

const RAIL_WIDTH: float = 0.78
const RAIL_HEIGHT: float = 0.24
const SLAB_THICKNESS: float = 0.56
const APRON_HEIGHT: float = 1.10
const LEG_HEIGHT: float = 12.6
const LEG_INSET: float = 2.4

var felt_mesh: MeshInstance3D
var legs: Array[Node3D] = []

var _slab_mesh: MeshInstance3D
var _rail_n: MeshInstance3D
var _rail_s: MeshInstance3D
var _rail_w: MeshInstance3D
var _rail_e: MeshInstance3D
var _apron_mesh: MeshInstance3D
var _stretcher_x: MeshInstance3D
var _stretcher_z_l: MeshInstance3D
var _stretcher_z_r: MeshInstance3D
var _corners: Array[MeshInstance3D] = []

var _wood_mat: StandardMaterial3D
var _wood_dark_mat: StandardMaterial3D
var _brass_mat: StandardMaterial3D
var _current_size: Vector2 = Vector2(36.0, 24.0)

## Construye toda la geometría y materiales de la mesa desde cero.
## `dim_factor` (0.2..1.0) permite reutilizar esta misma clase de 4 patas tanto para la Mesa #1
## (`1.0`, madera y bronce cálidos) como para las 8 HallTables (`0.44`, oscurecidas para dar
## profundidad al salón sin robarle foco ni contraste al puzzle activo).
## `build()` y `resize()` están separadas para agrandar la mesa en runtime sin recrear nodos.
func build(table_sz: Vector2, felt_material: Material, dim_factor: float = 1.0) -> void:
	_current_size = table_sz
	var d: float = clampf(dim_factor, 0.2, 1.0)

	_wood_mat = StandardMaterial3D.new()
	_wood_mat.albedo_color = Color(0.22 * d, 0.14 * d, 0.088 * d)
	_wood_mat.roughness = 0.62
	_wood_mat.metallic = 0.05

	_wood_dark_mat = StandardMaterial3D.new()
	_wood_dark_mat.albedo_color = Color(0.14 * d, 0.088 * d, 0.056 * d)
	_wood_dark_mat.roughness = 0.72
	_wood_dark_mat.metallic = 0.04

	_brass_mat = StandardMaterial3D.new()
	_brass_mat.albedo_color = Color(0.68 * d, 0.55 * d, 0.28 * d)
	_brass_mat.roughness = 0.36
	_brass_mat.metallic = 0.68

	# 1. Paño / fieltro superior en y = 0.0
	felt_mesh = MeshInstance3D.new()
	felt_mesh.name = "FeltTable"
	felt_mesh.mesh = PlaneMesh.new()
	felt_mesh.material_override = felt_material
	add_child(felt_mesh)

	# 2. Tapa estructural de madera debajo del paño
	_slab_mesh = MeshInstance3D.new()
	_slab_mesh.name = "TabletopSlab"
	_slab_mesh.mesh = BoxMesh.new()
	_slab_mesh.material_override = _wood_mat
	add_child(_slab_mesh)

	# 3. Bordes perimetrales (evitan visualmente que las piezas parezcan flotar en el borde)
	_rail_n = _make_box_part("RailNorth", _wood_mat)
	_rail_s = _make_box_part("RailSouth", _wood_mat)
	_rail_w = _make_box_part("RailWest", _wood_mat)
	_rail_e = _make_box_part("RailEast", _wood_mat)

	# 4. Esquineros de bronce
	_corners.clear()
	for i in range(4):
		var c := _make_box_part("BrassCorner_%d" % i, _brass_mat)
		_corners.append(c)

	# 5. Faldón inferior que conecta la tapa con las patas
	_apron_mesh = _make_box_part("TableApron", _wood_dark_mat)

	# 6. 4 patas compuestas: dado superior, columna torneada y regatón de bronce
	legs.clear()
	for i in range(4):
		var leg_root := Node3D.new()
		leg_root.name = "TableLeg_%d" % i

		# Dado superior que encastra contra el faldón
		var upper := MeshInstance3D.new()
		var up_box := BoxMesh.new()
		up_box.size = Vector3(1.15, 2.2, 1.15)
		upper.mesh = up_box
		upper.position = Vector3(0.0, -1.5, 0.0)
		upper.material_override = _wood_mat
		leg_root.add_child(upper)

		# Columna principal cónica
		var shaft := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.56
		cyl.bottom_radius = 0.34
		cyl.height = LEG_HEIGHT - 2.0
		cyl.radial_segments = 12
		shaft.mesh = cyl
		shaft.position = Vector3(0.0, -2.5 - (LEG_HEIGHT - 2.0) * 0.5, 0.0)
		shaft.material_override = _wood_dark_mat
		leg_root.add_child(shaft)

		# Puntera / regatón metálico en el apoyo
		var ferrule := MeshInstance3D.new()
		var f_cyl := CylinderMesh.new()
		f_cyl.top_radius = 0.38
		f_cyl.bottom_radius = 0.34
		f_cyl.height = 0.55
		f_cyl.radial_segments = 12
		ferrule.mesh = f_cyl
		ferrule.position = Vector3(0.0, -LEG_HEIGHT - 0.15, 0.0)
		ferrule.material_override = _brass_mat
		leg_root.add_child(ferrule)

		add_child(leg_root)
		legs.append(leg_root)

	# 7. Travesaños en H que amarran las 4 patas entre sí
	_stretcher_x = _make_box_part("StretcherCenter", _wood_dark_mat)
	_stretcher_z_l = _make_box_part("StretcherLeft", _wood_dark_mat)
	_stretcher_z_r = _make_box_part("StretcherRight", _wood_dark_mat)

	resize(table_sz)


func _make_box_part(part_name: String, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = part_name
	m.mesh = BoxMesh.new()
	m.material_override = mat
	add_child(m)
	return m


## Recalcula tamaños y posiciones de todas las partes según `table_sz` sin destruir ni recrear meshes.
func resize(table_sz: Vector2) -> void:
	_current_size = table_sz
	var w: float = table_sz.x
	var h: float = table_sz.y
	var outer_w: float = w + RAIL_WIDTH * 2.0
	var outer_h: float = h + RAIL_WIDTH * 2.0

	if felt_mesh != null and felt_mesh.mesh is PlaneMesh:
		(felt_mesh.mesh as PlaneMesh).size = table_sz

	if _slab_mesh != null and _slab_mesh.mesh is BoxMesh:
		(_slab_mesh.mesh as BoxMesh).size = Vector3(outer_w, SLAB_THICKNESS, outer_h)
		_slab_mesh.position = Vector3(0.0, -SLAB_THICKNESS * 0.5 - 0.012, 0.0)

	var rail_y: float = -0.02 + RAIL_HEIGHT * 0.5 - 0.08
	if _rail_n != null:
		(_rail_n.mesh as BoxMesh).size = Vector3(outer_w, RAIL_HEIGHT, RAIL_WIDTH)
		_rail_n.position = Vector3(0.0, rail_y, -(h * 0.5 + RAIL_WIDTH * 0.5))
		(_rail_s.mesh as BoxMesh).size = Vector3(outer_w, RAIL_HEIGHT, RAIL_WIDTH)
		_rail_s.position = Vector3(0.0, rail_y,  (h * 0.5 + RAIL_WIDTH * 0.5))
		(_rail_w.mesh as BoxMesh).size = Vector3(RAIL_WIDTH, RAIL_HEIGHT, h)
		_rail_w.position = Vector3(-(w * 0.5 + RAIL_WIDTH * 0.5), rail_y, 0.0)
		(_rail_e.mesh as BoxMesh).size = Vector3(RAIL_WIDTH, RAIL_HEIGHT, h)
		_rail_e.position = Vector3( (w * 0.5 + RAIL_WIDTH * 0.5), rail_y, 0.0)

	var cx: float = w * 0.5 + RAIL_WIDTH * 0.5
	var cz: float = h * 0.5 + RAIL_WIDTH * 0.5
	var corner_signs: Array[Vector2] = [
		Vector2(-1.0, -1.0), Vector2(1.0, -1.0),
		Vector2(-1.0,  1.0), Vector2(1.0,  1.0),
	]
	for i in range(mini(_corners.size(), 4)):
		var cm: MeshInstance3D = _corners[i]
		(cm.mesh as BoxMesh).size = Vector3(RAIL_WIDTH + 0.14, RAIL_HEIGHT + 0.03, RAIL_WIDTH + 0.14)
		cm.position = Vector3(corner_signs[i].x * cx, rail_y + 0.006, corner_signs[i].y * cz)

	var apron_w: float = maxf(w - 2.6, 8.0)
	var apron_h: float = maxf(h - 2.6, 6.0)
	if _apron_mesh != null:
		(_apron_mesh.mesh as BoxMesh).size = Vector3(apron_w, APRON_HEIGHT, apron_h)
		_apron_mesh.position = Vector3(0.0, -SLAB_THICKNESS - APRON_HEIGHT * 0.5, 0.0)

	var lx: float = maxf(w * 0.5 - LEG_INSET, 4.0)
	var lz: float = maxf(h * 0.5 - LEG_INSET, 3.0)
	for i in range(mini(legs.size(), 4)):
		legs[i].position = Vector3(corner_signs[i].x * lx, 0.0, corner_signs[i].y * lz)

	var stretch_y: float = -LEG_HEIGHT * 0.72
	if _stretcher_x != null:
		(_stretcher_x.mesh as BoxMesh).size = Vector3(lx * 2.0, 0.42, 0.42)
		_stretcher_x.position = Vector3(0.0, stretch_y, 0.0)
		(_stretcher_z_l.mesh as BoxMesh).size = Vector3(0.42, 0.42, lz * 2.0)
		_stretcher_z_l.position = Vector3(-lx, stretch_y, 0.0)
		(_stretcher_z_r.mesh as BoxMesh).size = Vector3(0.42, 0.42, lz * 2.0)
		_stretcher_z_r.position = Vector3( lx, stretch_y, 0.0)
