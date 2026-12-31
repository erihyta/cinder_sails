class_name Fx
extends RefCounted
## The only place that knows about the EffectBlocks pack. The pack is git-ignored
## (paid, not redistributable), so a checkout without it still runs: effects are
## then simply skipped.

const ROOT := "res://polyblocks/effectblocks/assets/"
const SCENES := {
	"muzzle": "stylized/smoke/eb_stylized_smoke_puff.tscn",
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
## Gun smoke should hang in the air; the pack tunes it for characters.
const LINGER := { "muzzle": 1.7, "splash": 1.2, "hit": 1.2 }
const MAX_LIVE := 120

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
static func warm_up(under: Node3D) -> void:
	parent = under
	_pool.clear()
	_live = 0
	for n: String in SCENES:
		if n.ends_with("_loop"):
			_scene(n)
		else:
			play(n, Vector3(0, -60, 0))

static func play(name: String, pos: Vector3, size := 1.0, yaw := 0.0) -> void:
	var scene := _scene(name)
	if scene == null or _live >= MAX_LIVE:
		return
	var idle: Array = _pool.get_or_add(name, [])
	var node: Node3D
	if idle.is_empty():
		node = scene.instantiate()
		for p: GPUParticles3D in node.find_children("*", "GPUParticles3D", true, false):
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
	node.scale = Vector3.ONE * size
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
