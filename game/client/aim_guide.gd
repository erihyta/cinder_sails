class_name AimGuide
extends Node3D
## Marks on the water that show what the guns will do: an outline round the ship
## each side is firing at, the gun range while asked for, and the
## landing circle of a mortar shell or barrel. Asks the sim, so it never disagrees with it.

const GOLD := Color(1.0, 0.80, 0.36)
const PALE := Color(0.92, 0.97, 1.0)
const FIRE := Color(1.0, 0.42, 0.18)
const MEND := Color(0.42, 0.95, 0.55)
const RIM := Color(0.50, 0.86, 1.0)

var _flat := _material(0)
var _round := _material(1)
var _range: MeshInstance3D
var _range_shown := 0.0
var _range_at := 0.0
var _targets: Array[MeshInstance3D] = []
var _mortar: MeshInstance3D
var _picked: MeshInstance3D

func setup(ocean: Ocean, air: Atmosphere) -> void:
	for m: ShaderMaterial in [_flat, _round]:
		ocean.share_seabed(m)
		air.track(m)
	var plane := PlaneMesh.new()
	plane.size = Vector2(2, 2)
	plane.subdivide_width = 15
	plane.subdivide_depth = 11
	var band := PlaneMesh.new() # x -1..1 round the circle, z 0..1 across its band
	band.size = Vector2(2, 1)
	band.center_offset = Vector3(0, 0, 0.5)
	band.subdivide_width = 191
	band.subdivide_depth = 5
	_range = _add(band, _round)
	for i in 2:
		_targets.append(_add(plane, _flat))
	_mortar = _add(plane, _flat)
	_picked = _add(plane, _flat)

## `cursor` is INF when there is no mouse.
func update(sim: SimWorld, p: ShipState, views: Dictionary, zoom: float, cursor: Vector2, guns: bool, mortar: bool, barrel: int) -> void:
	for n: GeometryInstance3D in get_children():
		n.visible = false
	if not p.alive:
		return
	for m: ShaderMaterial in [_flat, _round]:
		m.set_shader_parameter("width", clampf(zoom * 0.0042, 0.16, 0.7))
	var view: ShipView = views[p.id]
	var thrown := barrel >= 0 and barrel != SimWorld.Barrel.RAM
	_range_shown = move_toward(_range_shown, 1.0 if guns or thrown else 0.0, get_process_delta_time() * 6.0)
	if guns: _range_at = p.def.range
	elif thrown: _range_at = sim.throw_range(p)
	if _range_shown > 0.0:
		_show(_range, view.flat_pos, Vector2.RIGHT, Vector2(_range_at, 0.0), Color(RIM, 0.60 * _range_shown), 0.24)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var loaded := p.in_guns_free and p.loaded(side) * 2 >= int(p.def.guns) # half the side or more
		var t := sim.auto_target(p, side)
		if t != null and views.has(t.id):
			_show(_targets[i], (views[t.id] as ShipView).flat_pos, t.forward(), Vector2(float(t.def.length) * 0.42, float(t.def.beam) * 0.5 + 2.2), Color(GOLD if loaded else PALE, 1.0 if loaded else 0.45), 0.14)
	if views.has(p.in_target) and sim.can_see(p, views[p.in_target].state): # a wider ring, so it reads together with the gold outline
		var v: ShipView = views[p.in_target]
		_show(_picked, v.flat_pos, v.state.forward(), Vector2(float(v.state.def.length) * 0.42, float(v.state.def.beam) * 0.5 + 4.0), FIRE, 0.0)
	if barrel == SimWorld.Barrel.RAM: # the lane ahead
		var half := sim.dash_reach(p) * 0.5
		var fwd := Vector2.from_angle(-view.rotation.y)
		_show(_mortar, view.flat_pos + fwd * (float(p.def.length) * 0.5 + half), fwd, Vector2(half, float(p.def.beam) * 0.5 + 1.0), Color(FIRE, 0.95) if p.barrel_cd[barrel] <= 0.0 else Color(PALE, 0.45), 0.22)
	elif barrel >= 0:
		var at := sim.throw_landing(p, barrel, cursor)
		var size := Vector2(0.0, SimWorld.BARRELS[barrel].radius)
		if barrel == SimWorld.Barrel.FIRE and p.def.fire_line > 0.0:
			size = Vector2(SimWorld.LINE_GAP, SimWorld.LINE_RADIUS)
		if at != Vector2.INF: # no mouse and nobody in reach
			_show(_mortar, at, (at - p.pos).normalized().orthogonal(), size, Color(barrel_paint(barrel), 0.95) if p.barrel_cd[barrel] <= 0.0 else Color(PALE, 0.45), 0.22)
	elif mortar:
		var at := sim.mortar_landing(p, cursor)
		if at != Vector2.INF:
			_show(_mortar, at, Vector2.RIGHT, Vector2(0.0, p.def.mortar.radius), Color(FIRE, 0.95) if p.ability_cd <= 0.0 else Color(PALE, 0.45), 0.22)

static func barrel_paint(kind: int) -> Color:
	return [FIRE, FIRE, MEND, PALE, FIRE, RIM][kind]

func _show(n: MeshInstance3D, at: Vector2, dir: Vector2, size: Vector2, paint: Color, fill: float) -> void:
	n.visible = true
	n.position = Vector3(at.x, 0, at.y) # for sorting; the shader places the vertices
	n.set_instance_shader_parameter("place", Vector4(at.x, at.y, dir.x, dir.y))
	n.set_instance_shader_parameter("size", size)
	n.set_instance_shader_parameter("paint", paint)
	n.set_instance_shader_parameter("fill", fill)

func _add(mesh: Mesh, mat: ShaderMaterial) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.mesh = mesh
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.extra_cull_margin = 120.0
	n.visible = false
	add_child(n)
	return n

static func _material(shape: int) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://client/shaders/guide.gdshader")
	m.set_shader_parameter("shape", shape)
	m.render_priority = 1
	return m
