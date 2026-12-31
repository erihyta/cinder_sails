class_name ZoneView
extends Node3D
## A burning patch: our own water shader for what counts, the pack's flames on top.

const FLAMES := 5

var _sheet := MeshInstance3D.new()
var _flames: Array[Node3D] = []
var _light := OmniLight3D.new()
var _age := 0.0
var _at := Vector2.ZERO
var _radius := 1.0

func setup(z: Dictionary, ocean: Ocean) -> void:
	_radius = z.radius
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * _radius * 2.0
	plane.subdivide_width = 19
	plane.subdivide_depth = 19
	_sheet.mesh = plane
	_sheet.material_override = Look.fire
	_sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sheet.extra_cull_margin = 4.0
	_sheet.set_instance_shader_parameter("seed", fmod(float(z.id) * 0.37, 1.0))
	add_child(_sheet)
	_light.light_color = Color(1.0, 0.5, 0.18)
	_light.omni_range = _radius * 2.6
	_light.position.y = 4.0
	add_child(_light)
	for i in FLAMES:
		var spot := Vector2.from_angle(TAU * i / (FLAMES - 1.0) + z.id) * _radius * 0.58 if i > 0 else Vector2.ZERO
		var f := Fx.attach(self, "fire_loop", Vector3(spot.x, 0, spot.y), 2.6)
		if f != null:
			_flames.append(f)
	update(z, 1.0, 0.0, ocean)

func update(z: Dictionary, alpha: float, delta: float, ocean: Ocean) -> void:
	_age += delta
	_at = (z.prev as Vector2).lerp(z.pos, alpha)
	position = Vector3(_at.x, 0, _at.y)
	var heat := smoothstep(0.0, 0.35, _age) * smoothstep(0.0, 1.2, float(z.left))
	_sheet.set_instance_shader_parameter("heat", heat)
	_light.light_energy = heat * (2.0 + sin(_age * 17.0) * 0.3 + sin(_age * 7.3) * 0.3)
	for f in _flames:
		f.position.y = ocean.height(_at + Vector2(f.position.x, f.position.z))
