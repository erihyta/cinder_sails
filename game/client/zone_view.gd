class_name ZoneView
extends Node3D
## A patch on the water. What counts (where it is, how far it works) is drawn by our own
## shaders; the pack's flames and sparkles only go on top.

const FLAMES := 5
const PLANKS := 14

static var low := false ## phone settings: fewer, larger puffs

var kind := ""
var _sheet := MeshInstance3D.new()
var _flames: Array[Node3D] = []
var _light: OmniLight3D
var _bits: MultiMeshInstance3D ## fog puffs or floating planks
var _spots: Array[Vector3] = [] ## of the planks: x, z, turn
var _next_soot := 0.0
var _age := 0.0
var _at := Vector2.ZERO
var _radius := 1.0
var _thin := 1.0

func setup(z: Dictionary, ocean: Ocean) -> void:
	kind = z.kind
	_radius = z.radius
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * _radius * 2.0
	plane.subdivide_width = 19
	plane.subdivide_depth = 19
	_sheet.mesh = plane
	_sheet.material_override = { fire = Look.fire, whirl = Look.whirl }.get(kind, Look.calm)
	_sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sheet.extra_cull_margin = 4.0
	_sheet.set_instance_shader_parameter("seed", fmod(float(z.id) * 0.37, 1.0))
	add_child(_sheet)
	match kind:
		"fire": _make_fire(z)
		"repair": _make_repair(z)
		"fog": _make_fog(z)
	update(z, 1.0, 0.0, ocean, Vector2.INF)

func _make_fire(z: Dictionary) -> void:
	_glow(Color(1.0, 0.5, 0.18))
	for i in FLAMES:
		var spot := Vector2.from_angle(TAU * i / (FLAMES - 1.0) + z.id) * _radius * 0.58 if i > 0 else Vector2.ZERO
		var f := Fx.attach(self, "fire_loop", Vector3(spot.x, 0, spot.y), 2.6)
		if f != null:
			_flames.append(f)

func _make_repair(z: Dictionary) -> void:
	_glow(Color(0.45, 1.0, 0.6))
	_sheet.set_instance_shader_parameter("tint", Color(0.36, 0.86, 0.52, 0.55))
	var rng := RandomNumberGenerator.new()
	rng.seed = z.id
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	ShipBuilder._box(st, Vector3.ZERO, Vector3(2.6, 0.16, 0.5), Color(0.72, 0.52, 0.30))
	st.generate_normals()
	st.set_material(Look.solid)
	_bits = _swarm(st.commit(), PLANKS)
	for i in PLANKS:
		var p := Vector2.from_angle(rng.randf() * TAU) * _radius * sqrt(rng.randf_range(0.05, 0.85))
		_spots.append(Vector3(p.x, p.y, rng.randf() * TAU))

func _make_fog(z: Dictionary) -> void:
	_sheet.set_instance_shader_parameter("tint", Color(0.86, 0.91, 0.93, 0.8))
	_sheet.set_instance_shader_parameter("rim", 0.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = z.id
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	quad.material = Look.fog
	var n := int((14 if low else 34) * pow(_radius / 22.0, 1.2)) # the big banks of the dawn
	var big := pow(_radius / 22.0, 0.4)
	_bits = _swarm(quad, n)
	for i in n: # a golden-angle spiral covers the disc evenly
		var out := sqrt((i + 0.5) / n)
		var p := Vector2.from_angle(i * 2.39996 + z.id) * out * _radius * 0.84
		var size := (8.5 if low else 6.5) * rng.randf_range(0.85, 1.2) * lerpf(1.15, 0.8, out) * big
		_bits.multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * size), Vector3(p.x, rng.randf_range(2.0, 6.5) * lerpf(1.2, 0.6, out), p.y)))
		_bits.multimesh.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))

func _glow(color: Color) -> void:
	_light = OmniLight3D.new()
	_light.light_color = color
	_light.omni_range = _radius * 2.6
	_light.position.y = 4.0
	add_child(_light)

func _swarm(mesh: Mesh, n: int) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = n
	mm.custom_aabb = AABB(Vector3(-_radius - 10, -6, -_radius - 10), Vector3(_radius * 2 + 20, 30, _radius * 2 + 20))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

## `eye` is the player's ship: a bank thins out while it lies inside, so the captain
## still sees to steer.
func update(z: Dictionary, alpha: float, delta: float, ocean: Ocean, eye: Vector2) -> void:
	_age += delta
	_at = (z.prev as Vector2).lerp(z.pos, alpha)
	position = Vector3(_at.x, 0, _at.y)
	var heat := smoothstep(0.0, 1.2 if kind == "whirl" else (6.0 if z.owner == 0 else 0.35), _age) * smoothstep(0.0, 1.2, float(z.left))
	_sheet.set_instance_shader_parameter("heat", heat)
	match kind:
		"fire":
			if _at.distance_squared_to(eye) < 240.0 * 240.0:
				if _age >= _next_soot and heat > 0.2:
					_next_soot = _age + (0.23 if low else 0.105)
					var side := Vector2.from_angle(_age * 21.0) * _radius * 0.65
					Fx.soot(position + Vector3(side.x, 1.0, side.y), _radius * heat * 0.83)
				var count := 12 if low else 30
				for j in count:
					var offset := Vector2.from_angle(j * 2.4) * sqrt(float(j) / count) * _radius * 0.83
					var p := _at + offset
					var size := _radius * (0.48 + 0.11 * sin(_age * 6.5 + j))
					Fx.salvo.flame(Vector3(p.x, ocean.height(p), p.y), size * heat, j * 1.71)
			_light.light_energy = heat * (4.0 + sin(_age * 17.0) * 0.3 + sin(_age * 7.3) * 0.3)
			for f in _flames:
				f.position.y = ocean.height(_at + Vector2(f.position.x, f.position.z))
		"repair":
			_light.light_energy = heat * 0.9
			for i in _spots.size():
				var s := _spots[i]
				var y := ocean.height(_at + Vector2(s.x, s.y)) - (1.0 - heat) * 1.2 # sinks away at the end
				var tilt := Vector3(sin(_age * 1.7 + i) * 0.12, s.z + _age * 0.08, cos(_age * 1.4 + i) * 0.12)
				_bits.multimesh.set_instance_transform(i, Transform3D(Basis.from_euler(tilt), Vector3(s.x, y + 0.05, s.y)))
		"fog":
			var within := eye != Vector2.INF and eye.distance_to(_at) < _radius + 4.0
			_thin = move_toward(_thin, 0.42 if within else 1.0, delta * 1.5)
			_bits.set_instance_shader_parameter("heat", heat * _thin)
