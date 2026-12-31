class_name CameraRig
extends Node3D
## Top-down / isometric chase camera. Right-drag (or two fingers) turns and tilts,
## wheel (or pinch) zooms, arrow keys turn. The view does not spin with the ship.

var yaw := 0.48
var pitch := deg_to_rad(36.0)
var distance := 96.0
var cam := Camera3D.new()
var _want_distance := 96.0
var _want_yaw := 0.48
var _shake := 0.0
var _touches := {}
var _started := false

func _ready() -> void:
	cam.fov = 38.0
	cam.near = 1.0
	cam.far = 1400.0
	add_child(cam)
	cam.make_current()

func shake(amount: float) -> void:
	_shake = minf(1.0, _shake + amount)

func handle(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		_turn(event.relative)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP: _zoom(0.89)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: _zoom(1.12)
	elif event is InputEventScreenTouch:
		if event.pressed: _touches[event.index] = event.position
		else: _touches.erase(event.index)
	elif event is InputEventScreenDrag and _touches.has(event.index):
		if _touches.size() == 1:
			_turn(event.relative)
		elif _touches.size() == 2:
			var other: Vector2
			for k: int in _touches:
				if k != event.index: other = _touches[k]
			_zoom((_touches[event.index] as Vector2).distance_to(other) / maxf(1.0, event.position.distance_to(other)))
		_touches[event.index] = event.position

func _turn(rel: Vector2) -> void:
	_want_yaw -= rel.x * 0.005
	yaw = _want_yaw
	pitch = clampf(pitch + rel.y * 0.004, deg_to_rad(24.0), deg_to_rad(82.0))

func _zoom(f: float) -> void:
	_want_distance = clampf(_want_distance * f, 32.0, 190.0)

func set_view(p_yaw: float, p_pitch_deg: float, p_distance: float) -> void:
	yaw = p_yaw
	_want_yaw = p_yaw
	pitch = deg_to_rad(p_pitch_deg)
	distance = p_distance
	_want_distance = p_distance

func follow(target: Vector3, velocity: Vector2, delta: float) -> void:
	_want_yaw += Input.get_axis("cam_left", "cam_right") * 1.7 * delta
	yaw = lerp_angle(yaw, _want_yaw, 1.0 - exp(-12.0 * delta))
	distance = lerpf(distance, _want_distance, 1.0 - exp(-8.0 * delta))
	var goal := target + Vector3(velocity.x, 0, velocity.y) * 0.8
	goal.y = 2.0
	position = goal if not _started else position.lerp(goal, 1.0 - exp(-5.0 * delta))
	_started = true
	var dir := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
	_shake = move_toward(_shake, 0.0, delta * 2.2)
	var j := _shake * _shake * distance * 0.010
	cam.position = dir * distance + Vector3(randf_range(-j, j), randf_range(-j, j), randf_range(-j, j))
	cam.look_at(global_position, Vector3.UP)

## Depth from the camera to the nearest and farthest sea in view (x, y).
## y is INF when the top of the screen looks at or above the horizon.
func sea_depths() -> Vector2:
	var half := deg_to_rad(cam.fov * 0.5)
	var height := sin(pitch) * distance + 2.0
	var top := pitch - half
	return Vector2(height / sin(minf(pitch + half, PI * 0.5)), height / sin(top) if top > 0.02 else INF) * cos(half)

func jump() -> void:
	_started = false

## Where a screen point meets the sea, in sim coordinates.
func sea_point(screen: Vector2) -> Vector2:
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	if d.y > -0.02:
		d.y = -0.02
	var p := o + d * (-o.y / d.y)
	return Vector2(p.x, p.z)
