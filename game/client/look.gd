class_name Look
extends RefCounted
## The handful of materials the whole scene shares. Per-ship differences are
## instance uniforms, so 20 ships still cost one material each for hull, sails, foam.

static var foliage: Dictionary
static var solid: ShaderMaterial
static var hull: ShaderMaterial
static var terrain: ShaderMaterial
static var sail: ShaderMaterial
static var wake: ShaderMaterial
static var foam: ShaderMaterial
static var ripple: ShaderMaterial
static var flame: ShaderMaterial
static var spark: ShaderMaterial
static var trail: ShaderMaterial
static var timber: ShaderMaterial
static var powder: ShaderMaterial
static var spray: ShaderMaterial
static var fire: ShaderMaterial
static var calm: ShaderMaterial
static var fog: ShaderMaterial
static var whirl: ShaderMaterial

static func setup(air: Atmosphere) -> void:
	foliage = {
		tree = _leaves(air, preload("res://client/trees/oak.png"), "163f32", "5b883d", "634331"),
		aspen = _leaves(air, preload("res://client/trees/aspen.png"), "384e23", "889740", "baa888"),
		pine = _leaves(air, preload("res://client/trees/pine.png"), "0f372c", "397342", "443127"),
	}
	solid = _make(air, preload("res://client/shaders/solid.gdshader"))
	hull = _make(air, preload("res://client/shaders/solid.gdshader"))
	hull.set_shader_parameter("planks", 0.9)
	terrain = _make(air, preload("res://client/shaders/terrain.gdshader"))
	sail = _make(air, preload("res://client/shaders/sail.gdshader"))
	sail.set_shader_parameter("emblems", preload("res://client/textures/emblems.png"))
	wake = _make(air, preload("res://client/shaders/wake.gdshader"))
	foam = _make(air, preload("res://client/shaders/hull_foam.gdshader"))
	ripple = _make(air, preload("res://client/shaders/ripple.gdshader"))
	flame = _make(air, preload("res://client/shaders/flame.gdshader"))
	spark = _make(air, preload("res://client/shaders/spark.gdshader"))
	trail = _make(air, preload("res://client/shaders/trail.gdshader"))
	timber = _make(air, preload("res://client/shaders/timber.gdshader"))
	powder = _make(air, preload("res://client/shaders/powder.gdshader"))
	flame.render_priority = 1
	spark.render_priority = 2
	spray = _make(air, preload("res://client/shaders/spray.gdshader"))
	fire = _make(air, preload("res://client/shaders/fire_patch.gdshader"))
	calm = _make(air, preload("res://client/shaders/calm_patch.gdshader"))
	fog = _make(air, preload("res://client/shaders/fog_puff.gdshader"))
	fog.render_priority = 2
	whirl = _make(air, preload("res://client/shaders/whirl_patch.gdshader"))

static func _make(air: Atmosphere, shader: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("ground_tex", preload("res://client/textures/ground.png"))
	air.track(m)
	return m

static func _leaves(air: Atmosphere, texture: Texture2D, shade: String, tips: String, bark: String) -> ShaderMaterial:
	var m := _make(air, preload("res://client/shaders/foliage.gdshader"))
	m.set_shader_parameter("leaves", texture)
	m.set_shader_parameter("shade", Color(shade))
	m.set_shader_parameter("tips", Color(tips))
	m.set_shader_parameter("bark", Color(bark))
	return m
