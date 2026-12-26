class_name TableCamera
extends Camera3D

#Maneja la cámara
# Similar a Cultist Simulator

# Algunos valores por defecto
# Valores obtenidos usando metodo CUD
# Algunos son valores que se tocan en runtime
#y otros son por ahora estáticos (por ejemplo, pitch_degrees)
@export var pitch_degrees: float = 65.0
@export var min_distance: float = 5.2
@export var max_distance: float = 36.0
@export var default_distance: float = 18.0
@export var default_focus: Vector3 = Vector3(-0.6, 0.0, -0.2)
@export var pan_bounds_x: Vector2 = Vector2(-19.5, 19.5)
@export var pan_bounds_z: Vector2 = Vector2(-12.5, 13.0)
@export var keyboard_pan_speed: float = 13.0

var _target_focus: Vector3 = Vector3.ZERO
var _current_focus: Vector3 = Vector3.ZERO
var _target_distance: float = 23.5
var _current_distance: float = 23.5

var _is_panning: bool = false
var _pan_anchor_world: Vector3 = Vector3.ZERO
var _rumble_time: float = 0.0
var _rumble_duration: float = 0.42
var _rumble_intensity: float = 0.0


func _ready() -> void:
	# Arranca la cámara
	fov = 40.0
	_target_focus = default_focus
	_current_focus = default_focus
	_target_distance = default_distance
	_current_distance = default_distance
	_apply_transform()


func reset_view() -> void:
	# Resetea la cámara a valores por defecto
	_target_focus = default_focus
	_target_distance = default_distance


func focus_world_point(world_xz: Vector3, desired_dist: float = 20.0) -> void:
	# Me concentro en un punto en el mundo (limitado con clampf)
	_target_focus = Vector3(world_xz.x, 0.0, world_xz.z)
	_target_distance = clampf(desired_dist, min_distance, max_distance)
	_clamp_target()


func set_table_bounds(table_sz: Vector2, hall_active: bool = false) -> void:
	# Pongo los límites de la cámara en relación a la mesa
	var pad_x: float = (table_sz.x + 14.0) if hall_active else 0.0
	var pad_z: float = (table_sz.y + 12.0) if hall_active else 0.0
	pan_bounds_x = Vector2(-table_sz.x * 0.45 - pad_x, table_sz.x * 0.45 + pad_x)
	pan_bounds_z = Vector2(-table_sz.y * 0.45 - pad_z, table_sz.y * 0.45 + pad_z)
	max_distance = 112.0 if hall_active else (38.0 + maxf(table_sz.x - 36.0, 0.0) * 0.65)
	_clamp_target()


func _process(delta: float) -> void:
	# Manejo el teclado
	# Esto es medio placeholder porque no hay posibilidad de cambiar el keybind
	var move_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move_dir.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move_dir.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move_dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move_dir.x += 1.0

	if move_dir.length_squared() > 0.0:
		move_dir = move_dir.normalized()
		var zoom_factor: float = _current_distance / default_distance
		_target_focus.x += move_dir.x * keyboard_pan_speed * zoom_factor * delta
		_target_focus.z += move_dir.y * keyboard_pan_speed * zoom_factor * delta
		_clamp_target()

	var t: float = clampf(delta * 12.0, 0.0, 1.0)
	_current_focus = _current_focus.lerp(_target_focus, t)
	_current_distance = lerpf(_current_distance, _target_distance, t)
	if _rumble_time > 0.0:
		_rumble_time = maxf(_rumble_time - delta, 0.0)
	_apply_transform()


## Dispara una sacudida breve y decreciente de cámara (al cruzar el portal de Ascenso).
func trigger_rumble(intensity: float = 0.42, duration: float = 0.42) -> void:
	_rumble_intensity = intensity
	_rumble_duration = maxf(duration, 0.05)
	_rumble_time = _rumble_duration


func _unhandled_input(event: InputEvent) -> void:
	# Maneja el mouse
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			if mb.pressed:
				_is_panning = true
				_pan_anchor_world = _ray_to_table(mb.position)
				get_viewport().set_input_as_handled()
			else:
				_is_panning = false
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_target_distance = clampf(_target_distance * 0.87, min_distance, max_distance)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_target_distance = clampf(_target_distance * 1.15, min_distance, max_distance)
			get_viewport().set_input_as_handled()

	elif event is InputEventMouseMotion and _is_panning:
		var current_world: Vector3 = _ray_to_table(event.position)
		var delta_world: Vector3 = _pan_anchor_world - current_world
		_target_focus.x += delta_world.x
		_target_focus.z += delta_world.z
		_clamp_target()
		_current_focus = _current_focus.lerp(_target_focus, 0.55)
		_apply_transform()
		get_viewport().set_input_as_handled()

	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			reset_view()


func _clamp_target() -> void:
	# "ata" las coordenadas para que siempre esten en los boundaries del plano
	_target_focus.x = clampf(_target_focus.x, pan_bounds_x.x, pan_bounds_x.y)
	_target_focus.z = clampf(_target_focus.z, pan_bounds_z.x, pan_bounds_z.y)


func _apply_transform() -> void:
	# Transforma las pos en radianes, kcyo esto lo robe de algun lado
	var pitch_rad: float = deg_to_rad(pitch_degrees)
	var height: float = sin(pitch_rad) * _current_distance
	var back_z: float = cos(pitch_rad) * _current_distance
	var shake := Vector3.ZERO
	if _rumble_time > 0.0:
		var decay: float = _rumble_time / _rumble_duration
		var amp: float = _rumble_intensity * decay * decay
		shake = Vector3(randf_range(-amp, amp), randf_range(-amp * 0.4, amp * 0.4), randf_range(-amp, amp))
	position = Vector3(_current_focus.x, height, _current_focus.z + back_z) + shake
	look_at(_current_focus + shake * 0.35, Vector3.UP)


func _ray_to_table(screen_pos: Vector2) -> Vector3:
	# Apunta la cámara
	var origin: Vector3 = project_ray_origin(screen_pos)
	var dir: Vector3 = project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return _current_focus
	var t: float = -origin.y / dir.y
	return origin + dir * t
