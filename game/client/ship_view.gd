class_name ShipView
extends Node3D
## Shows one ShipState: interpolates between sim ticks, rides the waves, braces
## the yards, leaves a wake. Reads the sim, never writes to it.

const PAINT := {
	ShipState.Faction.PLAYER: { canvas = Color(0.95, 0.91, 0.80), flag = Color(0.16, 0.42, 0.78), device = Color(0.10, 0.27, 0.52, 0.9), index = 0 },
	ShipState.Faction.MERCHANT: { canvas = Color(0.88, 0.80, 0.60), flag = Color(0.90, 0.72, 0.20), device = Color(0.62, 0.22, 0.12, 0.8), index = 1 },
	ShipState.Faction.PIRATE: { canvas = Color(0.22, 0.20, 0.22), flag = Color(0.72, 0.08, 0.08), device = Color(0.80, 0.77, 0.70, 0.85), index = 2 },
	ShipState.Faction.PATROL: { canvas = Color(0.97, 0.96, 0.93), flag = Color(0.90, 0.72, 0.20), device = Color(0.80, 0.60, 0.12, 0.95), index = 1 } }
const WAKE_LIFE := 6.0 # as in wake.gdshader
const WAKE_COLS := 7

var state: ShipState
var ocean: Ocean
var model: ShipBuilder.Model
var look := {} ## the captain's own parts and colours, see ShipParts.stock; rebuild() after a change
var flat_pos := Vector2.ZERO
var _tilt: Node3D
var _fire: Node3D
var _smoke: Node3D
var _next_soot := 0.0
var _glow: OmniLight3D
var _burning: Node3D
var _mending: Node3D
var _foam: MeshInstance3D
var _spray: GPUParticles3D
var _lamp: OmniLight3D
var _run := 0.0
var _wake := MeshInstance3D.new()
var _wake_mesh := ArrayMesh.new()
var _trail: Array[Dictionary] = []
var _set_amount := 0.0
var _heel := 0.0
var _recoil := 0.0

func setup(s: ShipState, o: Ocean) -> void:
	state = s
	ocean = o
	_tilt = Node3D.new()
	add_child(_tilt)
	_wake.mesh = _wake_mesh
	_wake.top_level = true
	_wake.extra_cull_margin = 40.0 # the shader spreads it sideways
	_wake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_wake.material_override = Look.wake
	add_child(_wake)
	_foam = MeshInstance3D.new()
	_foam.material_override = Look.foam
	_foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_foam.extra_cull_margin = 4.0
	add_child(_foam)
	if s.faction == ShipState.Faction.PLAYER or s.ghost:
		_lamp = OmniLight3D.new()
		_lamp.light_color = Color(0.35, 1.0, 0.75) if s.ghost else Color(1.0, 0.70, 0.36)
		_tilt.add_child(_lamp)
	rebuild()

func rebuild() -> void:
	if model != null:
		model.root.queue_free()
	for fx: Node3D in [_fire, _smoke, _burning, _mending]:
		if fx != null: fx.queue_free()
	_fire = null
	_smoke = null
	_burning = null
	_mending = null
	var paint: Dictionary = PAINT[state.faction]
	if state.black:
		paint = paint.merged({ flag = Color(0.05, 0.05, 0.06), device = Color(0.05, 0.05, 0.06, 0.9), index = 2 }, true)
	if state.ghost:
		paint = paint.merged({ canvas = Color(0.62, 0.95, 0.84), flag = Color(0.75, 1.0, 0.92) }, true)
	model = ShipBuilder.build(state.def, paint, look)
	_tilt.add_child(model.root)
	_tilt.position = Vector3.ZERO
	_trail.clear()
	var half := Vector2(float(state.def.length) * 0.62, float(state.def.beam) * 1.0)
	var plane := PlaneMesh.new()
	plane.size = half * 2.0
	plane.subdivide_width = 11
	plane.subdivide_depth = 5
	_foam.mesh = plane
	_foam.set_instance_shader_parameter("half_size", half)
	if _spray != null:
		_spray.queue_free()
	_spray = _make_spray(float(state.def.length), float(state.def.beam))
	add_child(_spray)
	if _lamp != null:
		_lamp.position = Vector3(-float(state.def.length) * 0.5, ShipBuilder.deck_height(state.def) + 2.5, 0)
		_lamp.omni_range = 9.0 + float(state.def.length) * 0.6

## Where the mouth of a gun is now. side 0 port, 1 starboard; guns count from the stern.
func muzzle(side: int, gun: int) -> Vector3:
	var row: Array = model.muzzles[side]
	if row.is_empty(): # a hull scene without gun markers on this side
		return _tilt.global_transform * Vector3(0, ShipBuilder.deck_height(state.def), 0)
	return _tilt.global_transform * (row[mini(gun, row.size() - 1)] as Vector3)

func kick(side: float) -> void:
	_recoil += side * 0.018

func update(alpha: float, delta: float, wind_to: float, night: float, detail: bool) -> void:
	flat_pos = state.prev_pos.lerp(state.pos, alpha)
	var heading := lerp_angle(state.prev_heading, state.heading, alpha)
	var fwd := Vector2.from_angle(heading)
	var right := Vector2.from_angle(heading + PI / 2.0)
	var L: float = state.def.length
	var B: float = state.def.beam
	# Average a few samples along the hull so big ships ride small waves smoothly.
	var bow := ocean.height(flat_pos + fwd * L * 0.4)
	var stern := ocean.height(flat_pos - fwd * L * 0.4)
	var stbd := ocean.height(flat_pos + right * B * 0.6)
	var port := ocean.height(flat_pos - right * B * 0.6)
	position = Vector3(flat_pos.x, (bow + stern + stbd + port) * 0.25, flat_pos.y)
	rotation.y = -heading

	var off := angle_difference(heading, wind_to) # 0 = wind from dead astern
	var draw := absf(sin(off)) * _set_amount
	var turn_heel := state.rudder * clampf(state.speed / 12.0, 0.0, 1.0) * 0.10
	_heel = lerpf(_heel, signf(sin(off)) * draw * 0.10 - turn_heel, 1.0 - exp(-2.5 * delta))
	_recoil *= exp(-3.0 * delta)
	_tilt.rotation = Vector3(atan2(stbd - port, B * 1.2) * -0.5 + _heel + _recoil, 0.0, atan2(bow - stern, L * 0.8) * 0.8 + state.speed * 0.0015)

	# Sails.
	var want: float = [0.0, 0.42, 0.72, 1.0][clampi(state.in_sail, 0, 3)] if state.alive else 0.0
	_set_amount = lerpf(_set_amount, want, 1.0 - exp(-2.2 * delta))
	var shake := sin(ocean.time * 23.0) * 0.22 if state.shiver > 0.0 and state.alive else 0.0
	var lee := signf(sin(off)) if absf(sin(off)) > 0.05 else 1.0
	for i in model.masts.size():
		var target: float
		if model.square[i]:
			target = clampf(-off * 0.5, -0.95, 0.95) # yards split the angle to the wind
		else:
			target = -lee * lerpf(1.05, 0.12, clampf(absf(off) / 2.4, 0.0, 1.0))
		model.masts[i].rotation.y = lerp_angle(model.masts[i].rotation.y, target, 1.0 - exp(-1.8 * delta))
	for sail in model.sails:
		sail.set_instance_shader_parameter("set_amount", clampf(_set_amount + shake, 0.06, 1.0))
		sail.set_instance_shader_parameter("billow", lee)
		sail.set_instance_shader_parameter("damage", 1.0 - state.sail_hp)
	model.flag.rotation.y = -off + PI

	if not state.alive:
		var t := state.dead_time
		_tilt.position.y = -t * t * 0.17 * (0.6 + L * 0.045)
		_tilt.rotation.z -= minf(t * 0.11, 0.7)
		_tilt.rotation.x += t * 0.05
	_foam.visible = state.dead_time < 3.0
	_run += state.speed * delta
	_foam.set_instance_shader_parameter("strength", clampf(absf(state.speed) / 11.0, 0.05, 1.0))
	_foam.set_instance_shader_parameter("run", fposmod(_run, 9.0 * 4.1 * 10.0))
	# Bow spray: more with speed, bursting as the bow drops into a swell.
	var plunge := clampf((ocean.height(flat_pos + fwd * L * 0.6) - bow) * 1.6, 0.0, 0.6)
	var amount := clampf((state.speed - 5.0) / 8.0, 0.0, 0.7) + (plunge if state.speed > 4.0 else 0.0)
	_spray.emitting = detail and state.alive and amount > 0.04
	_spray.visible = _spray.visible or _spray.emitting
	_spray.amount_ratio = clampf(amount, 0.05, 1.0)
	if _lamp != null:
		_lamp.light_energy = night * 2.2
		_lamp.visible = night > 0.05
	_damage_fx(B, detail)
	_update_wake(fwd, right, L, B)

func _damage_fx(B: float, detail: bool) -> void:
	var ratio: float = state.hp / float(state.def.hp)
	var deck := ShipBuilder.deck_height(state.def)
	if ratio < 0.55 and _smoke == null:
		_smoke = Fx.attach(_tilt, "smoke_loop", Vector3(-1, deck, 0), 0.5 + B * 0.10)
	if ratio < 0.3 and _fire == null:
		_fire = Fx.attach(_tilt, "fire_loop", Vector3(B * 0.4, deck, 0), 0.6 + B * 0.13)
	var alight := state.burn > 0.0 and state.alive
	if alight and _burning == null:
		_burning = Fx.attach(_tilt, "fire_loop", Vector3(float(state.def.length) * 0.18, deck, 0), 0.7 + B * 0.13)
	elif not alight and _burning != null:
		_burning.queue_free()
		_burning = null
	var intensity := maxf(float(alight), clampf(1.0 - ratio / 0.32, 0.0, 1.0))
	var burning := visible and detail and intensity > 0.0 and state.dead_time < 2.4
	if burning:
		if _glow == null:
			_glow = OmniLight3D.new()
			_glow.light_color = Color("ff812e")
			_tilt.add_child(_glow)
		var flicker := sin(ocean.time * 16.7 + state.id)
		_glow.position = Vector3(B * 0.35, deck + 1.6, 0)
		_glow.omni_range = B * 3.5
		_glow.light_energy = intensity * (6.5 + 1.1 * flicker)
		if ocean.time >= _next_soot:
			_next_soot = ocean.time + 0.16
			var origin := Vector3(flicker * B * 0.74, deck + 1.5, sin(ocean.time * 27.0) * B * 0.32)
			Fx.soot(_tilt.global_transform * origin, B * (0.92 + intensity * 0.62))
		for j in 7:
			var pos := Vector3((j - 2.0) * B * 0.28, deck, sin(j * 2.4) * B * 0.33)
			var size := B * (1.18 + 0.30 * cos(j * 1.74 + ocean.time * 7.0))
			Fx.salvo.flame(_tilt.global_transform * pos, size * sqrt(intensity), j * 0.74 + state.id)
	if _glow != null: _glow.visible = burning
	var mending := state.mending and state.alive
	if mending and _mending == null:
		_mending = Fx.attach(_tilt, "mend_loop", Vector3(0, deck, 0), 0.4 + B * 0.08)
	elif not mending and _mending != null:
		_mending.queue_free()
		_mending = null
	if (ratio > 0.6 or state.dead_time > 4.0):
		for fx: Node3D in [_smoke, _fire]:
			if fx != null: fx.queue_free()
		_smoke = null
		_fire = null

func _update_wake(fwd: Vector2, right: Vector2, L: float, B: float) -> void:
	var changed := false
	while not _trail.is_empty() and ocean.time - float(_trail[0].born) > WAKE_LIFE:
		_trail.pop_front()
		changed = true
	var head := flat_pos + fwd * L * 0.30
	var power := clampf(absf(state.speed) / 9.0, 0.0, 1.0) if state.alive else 0.0
	if state.alive and (_trail.is_empty() or head.distance_to(_trail[-1].pos) > 2.2):
		_trail.append({ pos = head, right = right, born = ocean.time, power = power })
		changed = true
	_wake.set_instance_shader_parameter("head", Vector4(head.x, head.y, right.x, right.y))
	_wake.set_instance_shader_parameter("head_power", power)
	_wake.set_instance_shader_parameter("beam", B)
	if changed:
		_build_wake()

## A strip of quads along the trail, WAKE_COLS points wide so it can bend over waves.
func _build_wake() -> void:
	_wake_mesh.clear_surfaces()
	if _trail.is_empty():
		return
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var data := PackedFloat32Array()
	var idx := PackedInt32Array()
	for i in _trail.size() + 1:
		var live := i == _trail.size()
		var t := _trail[mini(i, _trail.size() - 1)]
		for c in WAKE_COLS:
			verts.append(Vector3(t.pos.x, 0.0, t.pos.y))
			uvs.append(Vector2(1.0 if live else 0.0, float(c) / (WAKE_COLS - 1)))
			data.append_array([t.right.x, t.right.y, t.born, 0.0 if i == 0 else t.power])
			if i > 0 and c > 0:
				var v := i * WAKE_COLS + c
				idx.append_array([v - WAKE_COLS - 1, v - WAKE_COLS, v - 1, v - WAKE_COLS, v, v - 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_CUSTOM0] = data
	arr[Mesh.ARRAY_INDEX] = idx
	_wake_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)

func _make_spray(L: float, B: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 110
	p.visible = false
	p.lifetime = 0.75
	p.emitting = false
	p.position = Vector3(L * 0.41, 0.35, 0)
	p.visibility_aabb = AABB(Vector3(-L, -4, -L), Vector3(L * 2, 14, L * 2))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(L * 0.05, 0.15, B * 0.24)
	pm.direction = Vector3(0.35, 1.0, 0)
	pm.spread = 58.0
	pm.initial_velocity_min = 2.0 + L * 0.03
	pm.initial_velocity_max = 5.0 + L * 0.06
	pm.gravity = Vector3(0, -9.0, 0)
	pm.inherit_velocity_ratio = 0.55
	pm.scale_min = 0.10 + L * 0.003
	pm.scale_max = 0.34 + L * 0.011
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.35))
	grow.add_point(Vector2(0.4, 1.0))
	grow.add_point(Vector2(1, 0.7))
	var grow_tex := CurveTexture.new()
	grow_tex.curve = grow
	pm.scale_curve = grow_tex
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.85))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp
	p.process_material = pm
	var quad := QuadMesh.new()
	quad.material = Look.spray
	p.draw_pass_1 = quad
	return p
