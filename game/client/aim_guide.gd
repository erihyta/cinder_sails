class_name AimGuide
extends Node3D
## Marks on the water that show what the guns will do: an outline round the ship
## each side would auto-aim at, the firing arcs, where a shot at the cursor lands,
## and the mortar's landing circle. Asks the sim, so it never disagrees with it.

const GOLD := Color(1.0, 0.80, 0.36)
const PALE := Color(0.92, 0.97, 1.0)
const FIRE := Color(1.0, 0.42, 0.18)
const NEAR := 1.7 ## arcs appear once an enemy is within this many gun ranges

var _flat := _material(0)
var _fan := _material(1)
var _arcs: Array[MeshInstance3D] = []
var _targets: Array[MeshInstance3D] = []
var _landing: MeshInstance3D
var _mortar: MeshInstance3D

func setup(ocean: Ocean, air: Atmosphere) -> void:
	for m: ShaderMaterial in [_flat, _fan]:
		ocean.share_seabed(m)
		air.track(m)
	var plane := PlaneMesh.new()
	plane.size = Vector2(2, 2)
	plane.subdivide_width = 15
	plane.subdivide_depth = 11
	var fan := PlaneMesh.new() # x -1..1 across the arc, z 0..1 along the range
	fan.size = Vector2(2, 1)
	fan.center_offset = Vector3(0, 0, 0.5)
	fan.subdivide_width = 15
	fan.subdivide_depth = 23
	for i in 2:
		_arcs.append(_add(fan, _fan))
		_targets.append(_add(plane, _flat))
	_landing = _add(plane, _flat)
	_mortar = _add(plane, _flat)

## `cursor` is INF when there is no mouse. `firing` is the left button being held.
func update(sim: SimWorld, p: ShipState, views: Dictionary, zoom: float, cursor: Vector2, firing: bool, mortar: bool) -> void:
	for n: MeshInstance3D in get_children():
		n.visible = false
	if not p.alive:
		return
	for m: ShaderMaterial in [_flat, _fan]:
		m.set_shader_parameter("width", clampf(zoom * 0.0042, 0.16, 0.7))
	var view: ShipView = views[p.id]
	var reach: float = p.def.range
	var foe_near := sim.nearest_enemy(p, reach * NEAR) != null
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var loaded := (p.reload_port if i == 0 else p.reload_starboard) <= 0.0
		if foe_near:
			_show(_arcs[i], view.flat_pos, p.starboard() * side, Vector2(reach, SimWorld.TRAVERSE), Color(GOLD if loaded else PALE, 0.50 if loaded else 0.20), 0.06)
		var t := sim.auto_target(p, side)
		if t != null and views.has(t.id):
			_show(_targets[i], (views[t.id] as ShipView).flat_pos, t.forward(), Vector2(float(t.def.length) * 0.42, float(t.def.beam) * 0.5 + 2.2), Color(GOLD if loaded else PALE, 1.0 if loaded else 0.45), 0.14)
	if mortar:
		var at := sim.mortar_landing(p, cursor)
		if at != Vector2.INF:
			_show(_mortar, at, Vector2.RIGHT, Vector2(0.0, p.def.mortar.radius), Color(FIRE, 0.95) if p.ability_cd <= 0.0 else Color(PALE, 0.45), 0.22)
	elif cursor != Vector2.INF and (foe_near or firing):
		var side := 1.0 if p.starboard().dot(cursor - p.pos) > 0.0 else -1.0
		var ready := (p.reload_starboard if side > 0.0 else p.reload_port) <= 0.0
		_show(_landing, sim.landing(p, side, cursor), p.forward(), Vector2(float(p.def.length) * 0.31, 1.1), Color(PALE, 0.85 if ready else 0.35), 0.18)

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
