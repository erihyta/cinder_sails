class_name AimGuide
extends Node3D
## Marks on the water that show what the guns will do: an outline round the ship
## each side would auto-aim at, the flight paths and gun range while aiming, and the
## mortar's landing circle. Asks the sim, so it never disagrees with it.

const GOLD := Color(1.0, 0.80, 0.36)
const PALE := Color(0.92, 0.97, 1.0)
const FIRE := Color(1.0, 0.42, 0.18)
const BLIND := Color(1.0, 0.16, 0.10)
const PATHS := 9 ## most paths drawn; bigger broadsides skip some guns
const RIM := Color(0.50, 0.86, 1.0)

var _flat := _material(0)
var _round := _material(1)
var _range: MeshInstance3D
var _range_shown := 0.0
var _targets: Array[MeshInstance3D] = []
var _mortar: MeshInstance3D
var _picked: MeshInstance3D
var _paths: MultiMeshInstance3D
var _ends: MultiMeshInstance3D
var _ribbon := ShaderMaterial.new()
var _sheet: MeshInstance3D
var _sheet_mat := ShaderMaterial.new()
const LOOKS := ["Separate lines", "Banner", "Stream", "Shadow on the water"]
var look := 1 ## which of LOOKS to draw; picked in the settings menu

func setup(ocean: Ocean, air: Atmosphere) -> void:
	_sheet_mat.shader = preload("res://client/shaders/path_sheet.gdshader")
	_sheet_mat.set_shader_parameter("arc", SimWorld.BALL_ARC)
	_sheet_mat.render_priority = 2
	for m: ShaderMaterial in [_flat, _round, _sheet_mat]:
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
	var strip := PlaneMesh.new() # x 0..1 along the path, y -1..1 across
	strip.orientation = PlaneMesh.FACE_Z
	strip.size = Vector2(1, 2)
	strip.center_offset = Vector3(0.5, 0, 0)
	strip.subdivide_width = 31
	_ribbon.shader = preload("res://client/shaders/path.gdshader")
	_ribbon.set_shader_parameter("arc", SimWorld.BALL_ARC)
	_ribbon.render_priority = 2
	strip.material = _ribbon
	_paths = _many(strip, true)
	var cloth := strip.duplicate() as PlaneMesh
	cloth.subdivide_width = 47
	cloth.subdivide_depth = 31
	cloth.material = null
	_sheet = _add(cloth, _sheet_mat)
	var dot := SphereMesh.new()
	dot.radius = 1.0
	dot.height = 2.0
	dot.radial_segments = 10
	dot.rings = 5
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.render_priority = 2
	dot.material = mat
	_ends = _many(dot, false)

## `cursor` is INF when there is no mouse.
func update(sim: SimWorld, p: ShipState, views: Dictionary, zoom: float, cursor: Vector2, guns: bool, mortar: bool) -> void:
	for n: GeometryInstance3D in get_children():
		n.visible = false
	if not p.alive:
		return
	for m: ShaderMaterial in [_flat, _round]:
		m.set_shader_parameter("width", clampf(zoom * 0.0042, 0.16, 0.7))
	var view: ShipView = views[p.id]
	_range_shown = move_toward(_range_shown, 1.0 if guns else 0.0, get_process_delta_time() * 6.0)
	if _range_shown > 0.0:
		_show(_range, view.flat_pos, Vector2.RIGHT, Vector2(p.def.range, 0.0), Color(RIM, 0.60 * _range_shown), 0.24)
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var loaded := p.in_guns_free and p.loaded(side) * 2 >= int(p.def.guns) # half the side or more
		var t := sim.auto_target(p, side)
		if t != null and views.has(t.id):
			_show(_targets[i], (views[t.id] as ShipView).flat_pos, t.forward(), Vector2(float(t.def.length) * 0.42, float(t.def.beam) * 0.5 + 2.2), Color(GOLD if loaded else PALE, 1.0 if loaded else 0.45), 0.14)
	if views.has(p.in_target): # a wider ring, so it reads together with the gold outline
		var v: ShipView = views[p.in_target]
		_show(_picked, v.flat_pos, v.state.forward(), Vector2(float(v.state.def.length) * 0.42, float(v.state.def.beam) * 0.5 + 4.0), FIRE, 0.0)
	if guns and not mortar and cursor != Vector2.INF:
		_draw_paths(sim, p, view.flat_pos - p.pos, zoom, cursor)
	if mortar:
		var at := sim.mortar_landing(p, cursor)
		if at != Vector2.INF:
			_show(_mortar, at, Vector2.RIGHT, Vector2(0.0, p.def.mortar.radius), Color(FIRE, 0.95) if p.ability_cd <= 0.0 else Color(PALE, 0.45), 0.22)

## One ribbon a gun, ending where the ball would. Gold: loaded. Pale: the volley is not ready yet.
## Orange: runs into an enemy. Red: this gun cannot swing that far and will not fire.
func _draw_paths(sim: SimWorld, p: ShipState, nudge: Vector2, zoom: float, cursor: Vector2) -> void:
	var side := sim.side_towards(p, cursor)
	var guns: int = p.def.guns
	var n := mini(guns, PATHS)
	_ribbon.set_shader_parameter("width", clampf(zoom * 0.0026, 0.10, 0.45))
	_paths.visible = look == 0
	_ends.visible = look == 0
	_sheet.visible = look > 0
	_sheet.position = Vector3(p.pos.x, 0, p.pos.y) # for sorting and culling only
	var shots: Array[Vector4] = []
	var more: Array[Vector4] = []
	var tones: Array[Vector4] = []
	_paths.multimesh.visible_instance_count = n
	_ends.multimesh.visible_instance_count = n
	for i in n:
		var gun := roundi(i * (guns - 1.0) / maxf(1.0, n - 1.0))
		var shot := sim.predict(p, side, cursor, sim.gun_place(p, gun))
		var paint := BLIND
		if shot.clear:
			paint = Color(PALE, 0.5) if p.volley_cd > 0.0 else (FIRE if shot.ship != 0 else GOLD)
		paint = paint.srgb_to_linear() # instance colours are not converted for us
		var from: Vector2 = shot.from + nudge
		shots.append(Vector4(from.x, from.y, (shot.dir as Vector2).angle(), shot.dist))
		more.append(Vector4(shot.h0, shot.end, 0, 0))
		tones.append(Vector4(paint.r, paint.g, paint.b, paint.a))
		_paths.multimesh.set_instance_transform(i, Transform3D(Basis(), Vector3(from.x, 0, from.y)))
		_paths.multimesh.set_instance_custom_data(i, Color((shot.dir as Vector2).angle(), shot.dist, shot.h0, shot.end))
		_paths.multimesh.set_instance_color(i, paint)
		var t: float = shot.end
		var at := from + (shot.dir as Vector2) * float(shot.dist) * t
		var h: float = float(shot.h0) * (1.0 - t) + 4.0 * float(shot.dist) * SimWorld.BALL_ARC * t * (1.0 - t)
		_ends.multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * (clampf(zoom * 0.005, 0.22, 0.8) if shot.clear else 0.001)), Vector3(at.x, h + 0.2, at.y)))
		_ends.multimesh.set_instance_color(i, paint)
	if look > 0:
		_drape(shots, more, tones, zoom)

func _drape(shots: Array[Vector4], more: Array[Vector4], tones: Array[Vector4], zoom: float) -> void:
	_sheet_mat.set_shader_parameter("count", shots.size())
	while shots.size() < PATHS: # shader arrays have a fixed length
		shots.append(shots[-1]); more.append(more[-1]); tones.append(tones[-1])
	_sheet_mat.set_shader_parameter("shot", shots)
	_sheet_mat.set_shader_parameter("more", more)
	_sheet_mat.set_shader_parameter("paint", tones)
	_sheet_mat.set_shader_parameter("look", look)
	_sheet_mat.set_shader_parameter("line", clampf(zoom * 0.0042, 0.16, 0.7))

func _many(mesh: Mesh, custom: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = custom
	mm.mesh = mesh
	mm.instance_count = PATHS
	mm.custom_aabb = AABB(Vector3(-900, -50, -900), Vector3(1800, 200, 1800))
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.visible = false
	add_child(n)
	return n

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
