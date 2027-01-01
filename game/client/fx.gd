class_name Fx
extends RefCounted
## The only place that knows about the EffectBlocks pack. The pack is git-ignored
## (paid, not redistributable). Powder, spray and flash lighting also work without it.

const ROOT := "res://polyblocks/effectblocks/assets/"
const SCENES := {
	"muzzle": "stylized/smoke/eb_stylized_smoke_puff_soft.tscn",
	"flash": "toon/impacts/eb_toon_impact_fire.tscn",
	"splash": "toon/splash/eb_toon_splash_water.tscn",
	"hit": "stylized/impacts/eb_stylized_impact_debris.tscn",
	"dust": "stylized/smoke/eb_stylized_smoke_dust_puff.tscn",
	"blast": "stylized/explosions/eb_stylized_explosion_fiery.tscn",
	"sink": "stylized/explosions/eb_stylized_explosion_debris.tscn",
	"smoke_loop": "stylized/smoke/eb_stylized_smoke_column.tscn",
	"fire_loop": "stylized/fire/eb_stylized_fire_burning.tscn",
	"mend_loop": "stylized/magic/eb_stylized_magic_healing_aura.tscn",
	"loot": "stylized/magic/eb_stylized_magic_motes.tscn",
	"buff": "colors/magic/eb_stylized_magic_aura_ring_green.tscn",
}
# The pack supplies the short initial burst. The slower drifting smoke is batched below.
const LINGER := { "muzzle": 0.68, "splash": 1.1, "hit": 0.78 }
const MAX_LIVE := 120

const Salvo := preload("res://client/salvo.gd")
static var salvo: Salvo
static var _clouds: MultiMesh
static var _bursts: Array[Puff] = []
static var _lights: Array[OmniLight3D] = []
static var _light_index := 0

static var parent: Node3D
static var _cache := {}
static var _pool := {} ## name -> idle instances
static var _live := 0

static func _scene(name: String) -> PackedScene:
	if not _cache.has(name):
		var path: String = ROOT + SCENES[name]
		_cache[name] = load(path) if ResourceLoader.exists(path) else null
	return _cache[name]

## Instance everything once off-screen so the first broadside does not hitch.
static func warm_up(under: Node3D, low: bool) -> void:
	parent = under
	salvo = Salvo.new(parent, low)
	_pool.clear()
	_live = 0
	for n: String in SCENES:
		if n.ends_with("_loop"):
			_scene(n)
		else:
			_pack(n, Vector3(0, -60, 0), 1.0, 0.0)
	_bursts.clear()
	_lights.clear()
	_light_index = 0
	for i in (2 if low else 8):
		var light := OmniLight3D.new()
		light.light_color = Color("ff943d")
		light.visible = false
		parent.add_child(light)
		_lights.append(light)
	_clouds = MultiMesh.new()
	_clouds.transform_format = MultiMesh.TRANSFORM_3D
	_clouds.use_custom_data = true
	_clouds.instance_count = 96 if low else 384
	_clouds.visible_instance_count = 0
	_clouds.mesh = QuadMesh.new()
	var bank := MultiMeshInstance3D.new()
	bank.multimesh = _clouds
	bank.material_override = Look.powder
	bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(bank)

static func play(name: String, pos: Vector3, size := 1.0, yaw := 0.0) -> void:
	match name:
		"muzzle", "blast", "hit", "splash":
			_burst(name, pos, size, yaw)
		"flash":
			_flare(pos, size)
	if name in ["hit", "blast", "muzzle"]:
		salvo.burst(pos, size, yaw, name == "blast", name == "muzzle")
		if name == "hit": _flare(pos + Vector3.UP, size * 1.2)
	_pack(name, pos, size, yaw)

static func _flare(pos: Vector3, size: float) -> void:
	var light := _lights[_light_index]
	_light_index = (_light_index + 1) % _lights.size()
	light.position = pos
	light.light_energy = 7.6 * size
	light.omni_range = 7.0 + size * 2.5
	light.visible = true

# Many puffs can be alive during a broadside. Keep the hot update loop typed.
class Puff:
	var pos: Vector3
	var travel: Vector3
	var life: float
	var age := 0.0
	var seed: float
	var scale: float
	var kind: int
	var heat: float
	var decay: float

static func _burst(name: String, pos: Vector3, size: float, yaw: float) -> void:
	var water := name == "splash"
	var blast := name == "blast"
	var gun := name == "muzzle"
	if blast: _flare(pos, size * 1.6)
	var count := 7 if blast else 4
	for i in count:
		if _bursts.size() >= _clouds.instance_count: break
		var dir := Vector3.RIGHT.rotated(Vector3.UP, yaw + randf_range(-0.32, 0.32) if gun else i * 2.4)
		var puff := Puff.new()
		puff.pos = pos
		puff.travel = dir * size * randf_range(0.45, 2.1)
		puff.life = randf_range(1.7, 2.9) if gun or blast else randf_range(0.68, 1.24)
		puff.seed = randf()
		puff.scale = size * randf_range(1.7, 2.6)
		puff.kind = int(water)
		puff.heat = 0.0 if water else (0.82 if gun else 1.12)
		puff.decay = 7.5 if gun else 4.1
		_bursts.append(puff)

# Release smoke in world space so a sailing ship leaves the fire plume behind.
static func soot(pos: Vector3, size: float) -> void:
	if _bursts.size() >= _clouds.instance_count / 2: return
	var puff := Puff.new()
	puff.pos = pos
	puff.travel = Vector3.UP * 1.1
	puff.life = randf_range(1.8, 2.7)
	puff.seed = randf()
	puff.scale = size
	puff.kind = -1
	puff.heat = 0.55
	puff.decay = 3.0
	_bursts.append(puff)

static func advance(delta: float, wind: Vector2) -> void:
	salvo.advance(delta)
	for light in _lights:
		if light.visible:
			light.light_energy *= exp(-delta * 12.0)
			light.visible = light.light_energy > 0.03
	var drift := Vector3(wind.x, 0.0, wind.y) * delta * 2.7
	var n := 0
	for b in _bursts:
		b.age += delta
		var t: float = b.age / b.life
		if t >= 1.0: continue
		b.pos += drift
		var extent: float = b.scale * (0.45 + sqrt(t) * 1.33)
		var pos: Vector3 = b.pos + b.travel * (1.0 - exp(-t * 10.0))
		var shape := Vector3.ONE * extent
		if b.kind == 1:
			pos.y += b.scale * 2.95 * t * (1.0 - t)
			shape *= Vector3(0.65, 1.22, 1.0)
		elif b.kind == -1:
			pos.y += b.age * (3.2 + b.seed)
			shape *= Vector3(1.0, 1.32, 1.0)
		else:
			pos.y += b.age * (0.7 + b.seed)
		_clouds.set_instance_transform(n, Transform3D(Basis.IDENTITY.scaled(shape), pos))
		_clouds.set_instance_custom_data(n, Color(t, b.seed, b.heat * exp(-b.age * b.decay), float(b.kind)))
		_bursts[n] = b
		n += 1
	_bursts.resize(n)
	_clouds.visible_instance_count = n

static func _pack(name: String, pos: Vector3, size: float, yaw: float) -> void:
	var scene := _scene(name)
	if scene == null or _live >= MAX_LIVE:
		return
	var idle: Array = _pool.get_or_add(name, [])
	var node: Node3D
	if idle.is_empty():
		node = scene.instantiate()
		for p: GPUParticles3D in node.find_children("*", "GPUParticles3D", true, false):
			if name == "muzzle":
				var powder := p.process_material.duplicate() as ParticleProcessMaterial
				powder.direction = Vector3(1, 0.4, 0).normalized()
				powder.spread = 37.0
				powder.color = Color(1.0, 0.92, 0.79, 0.54)
				p.process_material = powder
			elif name == "blast" and p.name in ["Wave", "Rocks", "Fireball", "Smoke"]:
				p.visible = false # the smoke bank and timber replace the solid cartoon shapes
			elif name == "hit" and p.name in ["Dust", "Wave"]:
				p.visible = false # keep flying fragments, replace the circular ground impact
			p.lifetime *= float(LINGER.get(name, 1.0))
			p.local_coords = true # otherwise the node scale moves particles but does not size them
		if name == "splash":
			_whiten(node)
		parent.add_child(node)
		node.connect("finished", func() -> void:
			_live -= 1
			node.visible = false
			_pool[name].append(node))
	else:
		node = idle.pop_back()
	_live += 1
	node.visible = true
	node.position = pos
	node.rotation.y = yaw
	node.scale = Vector3.ONE * size * (0.66 if name == "muzzle" or name == "hit" else 1.0)
	node.call("play")
	if _loops(node): # sustained effects never finish on their own
		node.get_tree().create_timer(0.9).timeout.connect(func() -> void: node.call("stop"))

## The pack's splash is cartoon blue; wash it towards sea spray.
static func _whiten(node: Node) -> void:
	var spray := Color(0.86, 0.96, 0.98)
	for p: GPUParticles3D in node.find_children("*", "GPUParticles3D", true, false):
		var pm := p.process_material.duplicate() as ParticleProcessMaterial
		if pm == null:
			continue
		pm.color = Color(pm.color.lerp(spray, 0.72), pm.color.a)
		for key: String in ["color_ramp", "color_initial_ramp"]:
			var tex := pm.get(key) as GradientTexture1D
			if tex != null and tex.gradient != null:
				tex = tex.duplicate()
				tex.gradient = tex.gradient.duplicate()
				for i in tex.gradient.get_point_count():
					var c := tex.gradient.get_color(i)
					tex.gradient.set_color(i, Color(c.lerp(spray, 0.72), c.a))
				pm.set(key, tex)
		p.process_material = pm

static func _loops(node: Node) -> bool:
	return node.find_children("*", "GPUParticles3D", true, false).any(func(p: GPUParticles3D) -> bool: return not p.one_shot)

static func attach(to: Node3D, name: String, pos: Vector3, size: float) -> Node3D:
	var scene := _scene(name)
	if scene == null:
		return null
	var node: Node3D = scene.instantiate()
	if name == "fire_loop":
		# Keep the pack's rising cinders and smoke over our softer animated fire.
		for p: GPUParticles3D in node.find_children("*", "GPUParticles3D", true, false):
			if p.name not in ["Sparks", "Smoke", "Licks"]: p.visible = false
		for lamp: OmniLight3D in node.find_children("*", "OmniLight3D", true, false):
			lamp.visible = false
	node.position = pos
	# Trails must stay in world space behind a moving ship, so size the particles
	# themselves instead of scaling the node.
	for p: GPUParticles3D in node.find_children("*", "GPUParticles3D", true, false):
		var pm := p.process_material.duplicate() as ParticleProcessMaterial
		if pm != null:
			pm.scale_min *= size
			pm.scale_max *= size
			pm.initial_velocity_min *= size
			pm.initial_velocity_max *= size
			p.process_material = pm
	to.add_child(node)
	node.call("play")
	return node
