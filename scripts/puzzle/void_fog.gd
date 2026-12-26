## Plano procedural de niebla bajo las mesas que evoluciona con tus Ascensos:
## 0 Ascensos = vacío negro limpio; 1-2 = bruma abisal; 3-5 = nebulosa cósmica; 6+ = remolinos lentos del Warp.
## Respeta `GameState.cozy_fog_enabled` (modo reducido y calmo para jugar en segundo monitor).
class_name VoidFog
extends MeshInstance3D

var _shader: Shader = preload("res://shaders/void_warp.gdshader")
var _mat: ShaderMaterial


func _ready() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(340.0, 260.0)
	mesh = plane
	# Debajo de los regatones de las patas de la mesa (`LEG_HEIGHT = 12.6`, terminan en y = -13.1) para no cortarlas.
	position = Vector3(0.0, -13.8, 0.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_mat = ShaderMaterial.new()
	_mat.shader = _shader
	material_override = _mat

	GameState.reincarnated.connect(func(_c, _e): refresh_fog_state())
	GameState.prestige_updated.connect(refresh_fog_state)
	GameState.cosmetic_changed.connect(refresh_fog_state)
	refresh_fog_state()


## Devuelve la etapa normalizada del Warp (0.0 a 1.0) según `GameState.reincarnation_count`.
func get_warp_stage() -> float:
	var r: int = GameState.reincarnation_count
	if r <= 0:
		return 0.0
	if r <= 2:
		return 0.25
	if r <= 5:
		return 0.60
	return 1.0


## Sincroniza visibilidad, etapa del Warp y modo Cozy con `GameState`.
func refresh_fog_state() -> void:
	var stage: float = get_warp_stage()
	visible = stage > 0.0
	if _mat == null:
		return
	_mat.set_shader_parameter("warp_stage", stage)
	if GameState.cozy_fog_enabled:
		_mat.set_shader_parameter("opacity_scale", 0.35)
		_mat.set_shader_parameter("speed_scale", 0.25)
	else:
		_mat.set_shader_parameter("opacity_scale", 0.85)
		_mat.set_shader_parameter("speed_scale", 1.0)
