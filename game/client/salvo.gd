extends RefCounted
## Bounded visual batches. All trajectories and timers here are render-only.
const TRAIL_FADE := 0.32
var _trails: MultiMesh
var _sparks: MultiMesh
var _timber: MultiMesh
var _flames: MultiMesh
var _paths := {}
var _bursts: Array[Burst] = []
var _low: bool
var _fire_count := 0

func _init(parent: Node3D, low: bool) -> void:
	_low = low
	var ribbon := QuadMesh.new()
	ribbon.subdivide_width = 15
	_trails = _batch(parent, ribbon, Look.trail, 64 if low else 256)
	_sparks = _batch(parent, QuadMesh.new(), Look.spark, 320 if low else 1280)
	_timber = _batch(parent, BoxMesh.new(), Look.timber, 80 if low else 320)
	_flames = _batch(parent, QuadMesh.new(), Look.flame, 96 if low else 384)

func _batch(parent: Node3D, mesh: Mesh, material: Material, capacity: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = capacity
	mm.visible_instance_count = 0
	# The shaders move the geometry away from the launch point.
	mm.custom_aabb = AABB(Vector3(-950, -40, -950), Vector3(1900, 200, 1900))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return mm

func follow(shot: Dictionary, pos: Vector2) -> void:
	if not _paths.has(shot.id):
		if _paths.size() >= _trails.instance_count: return
		var start: Vector2 = shot.from
		var at := Transform3D(Basis(Vector3.UP, -(shot.dir as Vector2).angle()), Vector3(start.x, shot.h0, start.y))
		_paths[shot.id] = {at = at, curve = Color(0.0, shot.dist, shot.arc, shot.h0),
			heat = float(shot.radius > 0.0), age = 0.0, seed = fmod(shot.id * 0.618, 1.0)}
	var path: Dictionary = _paths[shot.id]
	path.curve.r = pos.distance_to(shot.from)
	path.age = 0.0

func draw_paths(delta: float) -> void:
	var i := 0
	for id: int in _paths.keys():
		var path: Dictionary = _paths[id]
		if path.age >= TRAIL_FADE:
			_paths.erase(id)
			continue
		_trails.set_instance_transform(i, path.at)
		_trails.set_instance_custom_data(i, path.curve)
		_trails.set_instance_color(i, Color(path.heat, path.seed, path.age / TRAIL_FADE))
		path.age += delta
		i += 1
	_trails.visible_instance_count = i

# Compute each trajectory once. Sparks and splinters share launch directions,
# with a slower horizontal speed for timber. Only the age changes per frame.
class Burst:
	var origin: Vector3
	var age := 0.0
	var duration: float
	var seed: float
	var flash_size: float
	var sparks := PackedColorArray() # velocity.xyz, seed
	var timber: Array[Splinter] = []

class Splinter:
	var velocity: Vector3
	var seed: float
	var angle: float
	var scale: Vector3

func burst(pos: Vector3, size: float, yaw: float, blast: bool, muzzle: bool) -> void:
	if _bursts.size() >= (24 if _low else 80): return
	var b := Burst.new()
	b.origin = pos
	b.seed = randf()
	b.duration = 1.36 if blast else (0.24 if muzzle else 0.88)
	b.flash_size = size * (3.4 if blast else (1.84 if muzzle else 3.68))
	var spread := TAU if blast else (0.86 if muzzle else 3.95)
	var count := 64 if blast else (5 if muzzle else 18)
	var pieces := 0 if muzzle else (16 if blast else 4)
	b.sparks.resize(count / 2 if _low else count)
	for j in b.sparks.size():
		var seed := fmod(b.seed + j * 0.618034, 1.0)
		var angle := yaw + spread * (seed - 0.5)
		var speed := 11.0 + 25.0 * fmod(seed * 17.73, 1.0)
		var dir := Vector3(cos(angle), 0, -sin(angle))
		var v := dir * speed
		v.y = 1.65 + fmod(seed * 61.5, 1.0) * (5.0 if muzzle else 16.0)
		b.sparks[j] = Color(v.x, v.y, v.z, seed)
		if j < pieces:
			var wood := Splinter.new()
			wood.velocity = dir * (speed * 0.67)
			wood.velocity.y = v.y
			wood.seed = seed
			wood.angle = angle
			var span := (0.58 + 1.69 * seed) * (1.6 if blast else 1.0)
			wood.scale = Vector3(span, 0.14, span * 0.23)
			b.timber.append(wood)
	_bursts.append(b)

func flame(pos: Vector3, size: float, seed: float, age := 0.0) -> void:
	if _fire_count >= _flames.instance_count: return
	_flames.set_instance_transform(_fire_count, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * size), pos))
	_flames.set_instance_custom_data(_fire_count, Color(seed, age, 0.0))
	_fire_count += 1

func advance(delta: float) -> void:
	var live := 0
	var sparks := 0
	var timber := 0
	for b in _bursts:
		b.age += delta
		if b.age >= b.duration: continue
		_bursts[live] = b
		live += 1
		var t := b.age / b.duration
		if t < 0.65:
			var launch := Transform3D(Basis.IDENTITY, b.origin)
			for spark in b.sparks:
				if sparks == _sparks.instance_count: break
				_sparks.set_instance_custom_data(sparks, Color(spark.r, spark.g, spark.b, b.age))
				_sparks.set_instance_transform(sparks, launch)
				_sparks.set_instance_color(sparks, Color(spark.a, t, 0.0))
				sparks += 1
			flame(b.origin, b.flash_size * (0.7 + t), b.seed, t / 0.65)
		for wood in b.timber:
			if timber == _timber.instance_count: break
			var at := Transform3D(Basis.IDENTITY, b.origin)
			at.origin += wood.velocity * b.age - Vector3.UP * 11.0 * b.age * b.age
			at.basis = Basis.from_euler(Vector3(wood.seed * TAU + b.age * 9.0, wood.angle, b.age * (7.0 + 9.0 * wood.seed)))
			at.basis = at.basis.scaled_local(wood.scale)
			_timber.set_instance_transform(timber, at)
			_timber.set_instance_color(timber, Color(wood.seed, t, 0.0))
			timber += 1
	_bursts.resize(live)
	_sparks.visible_instance_count = sparks
	_timber.visible_instance_count = timber
	_flames.visible_instance_count = _fire_count
	_fire_count = 0
