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
# Fractions of the hull length from amidships. The shoulder meets the short
# breaking crest of hull_foam.gdshader about 0.20 lengths behind the stem.
const SHOULDER := 0.275
const STERN := -0.36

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
var _spray: Array[GPUParticles3D] = []
var _lamp: OmniLight3D
var _plunge := 0.0
var _low := false
var _wake := MeshInstance3D.new()
var _wake_mesh := ArrayMesh.new()
var _trail: Array[Dictionary] = []
# Connectivity and UVs are shared between ships with the same detail and trail length.
static var _ribbon_layouts := {}
var _set_amount := 0.0
var _heel := 0.0
var _recoil := 0.0

func setup(s: ShipState, o: Ocean, low: bool = false) -> void:
	_low = low
	state = s
	ocean = o
	_tilt = Node3D.new()
	add_child(_tilt)
	_wake.mesh = _wake_mesh
	_wake.top_level = true
	_wake.extra_cull_margin = 54.0 # the shader spreads it sideways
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
	_wake_mesh.clear_surfaces()
	var hull := Vector2(state.def.length, state.def.beam)
	var plane := PlaneMesh.new()
	plane.size = hull * Vector2(1.32, 2.0)
	plane.subdivide_width = 15 if _low else 27
	plane.subdivide_depth = 9 if _low else 15
	_foam.mesh = plane
	_foam.set_instance_shader_parameter("hull", hull)
	_wake.set_instance_shader_parameter("beam", hull.y)
	_plunge = 0.0
	for jet in _spray:
		jet.queue_free()
	_spray.clear()
	for side in [-1.0, 1.0]:
		var jet := _make_spray(hull.x, hull.y, side)
		add_child(jet)
		_spray.append(jet)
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
	# The wave just ahead of the stem breaks against the rising bow.
	var speed := maxf(state.speed, 0.0) if state.alive else 0.0
	var drive := smoothstep(0.2, 1.0, speed) * minf(1.0, pow(speed / 11.0, 0.73))
	var slope := (ocean.height(flat_pos + fwd * L * 0.53) - bow) / (L * 0.13)
	_plunge = lerpf(_plunge, smoothstep(0.01, 0.23, slope) * drive, 1.0 - exp(-delta * 9.0))
	var slip := clampf(state.vel.dot(right) / maxf(speed, 4.0), -0.7, 0.7)
	_foam.visible = state.dead_time < 1.0
	_foam.set_instance_shader_parameter("motion", Vector4(drive, _plunge, slip, 1.0 - smoothstep(0.0, 1.0, state.dead_time)))
	for jet in _spray:
		var side := signf(jet.position.z)
		var flux := (smoothstep(2.0, 12.0, speed) * 0.68 + _plunge * 0.88) * (1.0 + side * slip)
		jet.emitting = detail and state.alive and flux > 0.04
		if jet.emitting:
			jet.visible = true
			jet.position.y = bow - position.y + 0.14 + B * 0.04 * drive
			jet.amount_ratio = minf(flux, 1.0)
			# Give a wave strike more height even when the spray is already dense.
			(jet.process_material as ParticleProcessMaterial).initial_velocity_max = 5.25 + B * 0.22 + 1.85 * _plunge
	if _lamp != null:
		_lamp.light_energy = night * 2.2
		_lamp.visible = night > 0.05
	_damage_fx(B, detail)
	_update_wake(fwd, right, L)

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

func _update_wake(fwd: Vector2, right: Vector2, L: float) -> void:
	var changed := false
	while not _trail.is_empty() and ocean.time - float(_trail[0].born) > WAKE_LIFE:
		_trail.pop_front()
		changed = true
	# Sample both ends of the moving hull. During a hard turn the bow sweeps
	# inside the old course while the stern slides in the opposite direction.
	var bow := flat_pos + fwd * (L * SHOULDER)
	var stern := flat_pos + fwd * (L * STERN)
	var power := clampf(state.speed / 11.0, 0.0, 1.35) if state.alive else 0.0
	var travel := 0.0
	if not _trail.is_empty():
		var last := _trail[-1]
		travel = maxf(bow.distance_to(last.bow), stern.distance_to(last.stern))
		if travel > maxf(10.0, L):
			_trail.clear() # relocation or respawn
			changed = true
	if power > 0.05 and (_trail.is_empty() or travel > 1.5):
		_trail.append({ bow = bow, stern = stern, right = right, born = ocean.time, power = power })
		changed = true
	if _trail.is_empty():
		if _wake_mesh.get_surface_count() > 0: _wake_mesh.clear_surfaces()
		return
	_wake.set_instance_shader_parameter("heads", Vector4(bow.x, bow.y, stern.x, stern.y))
	_wake.set_instance_shader_parameter("launch", Vector3(right.x, right.y, power))
	if changed:
		_build_wake()

func _wake_layout(rows: int, aft: int, fore: int) -> Array:
	var key := Vector3i(rows, aft, fore)
	if _ribbon_layouts.has(key):
		return _ribbon_layouts[key]
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for bow in [false, true]:
		var cols := fore if bow else aft
		for i in rows:
			var row := (2.0 if bow else 0.0) + float(i == rows - 1)
			for c in cols:
				var v := uvs.size()
				uvs.append(Vector2(row, float(c) / (cols - 1)))
				if i > 0 and c > 0:
					idx.append_array([v - cols - 1, v - cols, v - 1, v - cols, v, v - 1])
	var layout := [uvs, idx]
	# Don't retain exceptional trails from frame spikes or forced movement.
	if rows <= 96:
		_ribbon_layouts[key] = layout
	return layout

## Two independent ribbons in one draw. UV.x encodes the ribbon and its live row.
func _build_wake() -> void:
	_wake_mesh.clear_surfaces()
	var rows := _trail.size() + 1
	var aft := 3 if _low else 5
	var fore := 7 if _low else 11
	var layout := _wake_layout(rows, aft, fore)
	var verts := PackedVector3Array()
	var data := PackedFloat32Array()
	verts.resize(rows * (aft + fore))
	data.resize(verts.size() * 4)
	for i in rows:
		var t := _trail[mini(i, rows - 2)]
		var bow := Vector3(t.bow.x, 0.0, t.bow.y)
		var stern := Vector3(t.stern.x, 0.0, t.stern.y)
		var right: Vector2 = t.right
		var born: float = t.born
		var power: float = 0.0 if i == 0 else t.power
		# The full stern strip precedes the bow strip in the shared index buffer.
		var stern_start := i * aft
		var bow_start := rows * aft + i * fore
		for j in aft + fore:
			var v := stern_start + j if j < aft else bow_start + j - aft
			verts[v] = stern if j < aft else bow
			var base := v * 4
			data[base] = right.x
			data[base + 1] = right.y
			data[base + 2] = born
			data[base + 3] = power
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = layout[0]
	arr[Mesh.ARRAY_CUSTOM0] = data
	arr[Mesh.ARRAY_INDEX] = layout[1]
	_wake_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)

func _make_spray(L: float, B: float, side: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 56 if _low else 155
	p.visible = false
	p.lifetime = 0.66
	p.fixed_fps = 0
	p.emitting = false
	p.position = Vector3(L * 0.385, 0.35, B * side * 0.265)
	p.visibility_aabb = AABB(Vector3(-L, -4, -L), Vector3(L * 2, 14, L * 2))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(L * 0.052, 0.09, B * 0.046)
	pm.direction = Vector3(0.1, 0.9, side).normalized()
	pm.spread = 25.0
	pm.initial_velocity_min = 2.6
	pm.initial_velocity_max = 5.25 + B * 0.22
	pm.gravity = Vector3(0, -13.0, 0)
	pm.inherit_velocity_ratio = 0.70
	pm.scale_min = 0.09 + B * 0.007
	pm.scale_max = 0.44 + B * 0.046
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
