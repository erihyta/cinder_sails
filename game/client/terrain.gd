class_name Terrain
extends Node3D
## Island meshes, trees and harbour towns, built from the sim's heightfield.

var _low := false
var _rng := RandomNumberGenerator.new()
var _lamps: Array[OmniLight3D] = []
var _quarters: Array[Array] = [] ## by port number: the houses each level adds

func build(map: WorldMap, low: bool) -> void:
	_low = low
	_rng.seed = map.seed_value
	var woods := FastNoiseLite.new() # where forest gives way to meadow
	woods.seed = map.seed_value
	woods.frequency = 0.022
	var plants := {}
	for k: String in ["tree", "pine", "palm", "bush", "grass", "rock"]:
		plants[k] = [] as Array[Transform3D]
	for isl in map.islands:
		_island(map, isl)
		_scatter(map, isl, woods, plants)
	ShipBuilder.sway = 0.10
	var meshes := { tree = _tree_mesh(), pine = _pine_mesh(), palm = _palm_mesh(), bush = _bush_mesh() }
	ShipBuilder.sway = 0.45
	meshes.grass = _grass_mesh()
	ShipBuilder.sway = 0.0
	meshes.rock = _rock_mesh()
	for k: String in plants:
		_multimesh(meshes[k], plants[k], k != "grass", 150.0 if k in ["grass", "bush"] else 0.0)
	for port in map.ports:
		_town(map, port)

## A town of level n shows its first n quarters.
func show_level(port: int, level: int) -> void:
	for i in _quarters[port].size():
		_quarters[port][i].visible = i < level

func update(night: float, near: Vector2) -> void:
	for l in _lamps:
		l.visible = night > 0.05 and Vector2(l.position.x, l.position.z).distance_to(near) < 260.0
		l.light_energy = night * 3.0

## The sim's grid, smoothed (Catmull-Rom) so 4 m cells do not show, with some
## roughness on high ground. At the waterline it matches what ships collide with.
func _height(map: WorldMap, p: Vector2) -> float:
	if _low:
		return map.height_at(p)
	var g := (p + Vector2(WorldMap.SIZE, WorldMap.SIZE) / 2.0) / WorldMap.CELL
	var x := clampi(int(g.x), 1, WorldMap.N - 3)
	var y := clampi(int(g.y), 1, WorldMap.N - 3)
	var f := g - Vector2(x, y)
	var h := map.heights
	var c: Array[float] = [0, 0, 0, 0]
	for j in 4:
		var i := (y - 1 + j) * WorldMap.N + x
		c[j] = cubic_interpolate(h[i], h[i + 1], h[i - 1], h[i + 2], f.x)
	var v := cubic_interpolate(c[1], c[2], c[0], c[3], f.y)
	return v + sin(p.x * 0.9 + sin(p.y * 0.55) * 2.0) * sin(p.y * 0.8) * 0.055 * clampf(v - 2.5, 0.0, 9.0)

func _island(map: WorldMap, isl: Dictionary) -> void:
	var c := WorldMap.CELL if _low else WorldMap.CELL * 0.5
	var reach: float = snappedf(float(isl.radius) * 1.6, WorldMap.CELL)
	var o := Vector2(snappedf(isl.pos.x, WorldMap.CELL), snappedf(isl.pos.y, WorldMap.CELL)) - Vector2(reach, reach)
	var n := int(reach * 2.0 / c) + 1
	var h := PackedFloat32Array()
	h.resize(n * n)
	for y in n:
		for x in n:
			h[y * n + x] = _height(map, o + Vector2(x, y) * c)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var slot := PackedInt32Array()
	slot.resize(n * n)
	slot.fill(-1)
	for y in n - 1:
		for x in n - 1:
			var q: Array[int] = [y * n + x, y * n + x + 1, (y + 1) * n + x + 1, (y + 1) * n + x]
			if maxf(maxf(h[q[0]], h[q[1]]), maxf(h[q[2]], h[q[3]])) < -3.2:
				continue # far under water: the sea is opaque
			for k in q:
				if slot[k] < 0:
					slot[k] = verts.size()
					var gx := k % n
					var gy := k / n
					verts.append(Vector3(o.x + gx * c, h[k], o.y + gy * c))
					var l := h[gy * n + maxi(gx - 1, 0)]
					var r := h[gy * n + mini(gx + 1, n - 1)]
					var u := h[maxi(gy - 1, 0) * n + gx]
					var d := h[mini(gy + 1, n - 1) * n + gx]
					normals.append(Vector3(l - r, c * 2.0, u - d).normalized())
			if absf(h[q[0]] - h[q[2]]) < absf(h[q[1]] - h[q[3]]):
				idx.append_array([slot[q[0]], slot[q[1]], slot[q[2]], slot[q[0]], slot[q[2]], slot[q[3]]])
			else:
				idx.append_array([slot[q[0]], slot[q[1]], slot[q[3]], slot[q[1]], slot[q[2]], slot[q[3]]])
	if idx.is_empty():
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = Look.terrain
	add_child(mi)

func _scatter(map: WorldMap, isl: Dictionary, woods: FastNoiseLite, plants: Dictionary) -> void:
	var r: float = isl.radius
	for i in int(r * r * (0.09 if _low else 0.20)):
		var p: Vector2 = isl.pos + Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf()) * r * 1.35
		var h := _height(map, p)
		if h < -1.7:
			continue
		var slope := absf(map.height_at(p + Vector2(2, 0)) - map.height_at(p - Vector2(2, 0))) + absf(map.height_at(p + Vector2(0, 2)) - map.height_at(p - Vector2(0, 2)))
		var clear := false
		for port in map.ports:
			clear = clear or p.distance_to((port.land as Vector2) - (port.dir as Vector2) * 14.0) < 31.0
		var s := _rng.randf_range(0.75, 1.35)
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.85, 1.2), s)), Vector3(p.x, h - 0.1, p.y))
		var wood := woods.get_noise_2dv(p) * 1.6 + 0.25 # > 0 in the forest
		var roll := _rng.randf()
		if h < 0.5:
			if roll < 0.10: plants.rock.append(xf)
		elif h < 2.3:
			if clear: continue
			if roll < 0.17: plants.palm.append(xf)
			elif roll < 0.34 and h > 1.5: plants.grass.append(xf)
			elif roll < 0.36: plants.rock.append(xf)
		elif slope > 4.4:
			if roll < 0.10: plants.rock.append(xf)
		elif clear:
			if roll < 0.12: plants.bush.append(xf)
			elif roll < 0.4: plants.grass.append(xf)
		elif roll < 0.42 * clampf(wood * 2.0, 0.0, 1.0):
			(plants.pine if h > 9.0 + woods.get_noise_2d(p.y, p.x) * 8.0 else plants.tree).append(xf)
		elif roll > 0.94: plants.rock.append(xf)
		elif roll > 0.82: plants.bush.append(xf)
		elif roll > 0.46: plants.grass.append(xf)

func _multimesh(mesh: Mesh, list: Array, shadow: bool, max_distance: float) -> void:
	# One batch per block of map, so off-screen islands are culled.
	var blocks := {}
	for xf: Transform3D in list:
		blocks.get_or_add(Vector2i((Vector2(xf.origin.x, xf.origin.z) / 130.0).floor()), []).append(xf)
	for key: Vector2i in blocks:
		var centre := Vector3((key.x + 0.5) * 130.0, 0, (key.y + 0.5) * 130.0)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh
		mm.instance_count = blocks[key].size()
		for i in mm.instance_count:
			var xf: Transform3D = blocks[key][i]
			xf.origin -= centre
			mm.set_instance_transform(i, xf)
			var v := _rng.randf_range(0.82, 1.12)
			mm.set_instance_color(i, Color(v * _rng.randf_range(0.94, 1.12), v, v * _rng.randf_range(0.85, 1.0)))
		var n := MultiMeshInstance3D.new()
		n.multimesh = mm
		n.position = centre
		n.material_override = Look.solid
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if max_distance > 0.0:
			n.visibility_range_end = max_distance + 90.0
		add_child(n)

func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	return st

func _commit(st: SurfaceTool) -> ArrayMesh:
	st.generate_normals()
	return st.commit()

func _blob(st: SurfaceTool, c: Vector3, r: Vector3, col: Color, sides := 7, lumps := 0.0) -> void:
	var rows := 5 if sides > 7 else 4
	var at := func(i: int, j: int) -> Vector3:
		var a := TAU * (i % sides) / sides + j * 0.4
		var b := PI * j / rows
		var k := 1.0 + lumps * sin(float(i % sides) * 2.7 + j * 1.9 + c.x * 3.0)
		return c + Vector3(cos(a) * sin(b) * r.x * k, cos(b) * r.y, sin(a) * sin(b) * r.z * k)
	for j in rows:
		var shade := col.lightened(0.16 - j * 0.03) if j < rows / 2 else col.darkened(0.10 + 0.08 * (j - rows / 2))
		for i in sides:
			ShipBuilder._quad(st, at.call(i, j), at.call(i + 1, j), at.call(i + 1, j + 1), at.call(i, j + 1), shade, false)

func _tree_mesh() -> ArrayMesh:
	var st := _begin()
	var bark := Color(0.36, 0.25, 0.16)
	ShipBuilder._cylinder(st, Vector3.ZERO, Vector3(0.1, 2.3, 0), 0.34, 0.2, bark, 5)
	ShipBuilder._cylinder(st, Vector3(0.05, 1.5, 0), Vector3(1.0, 2.8, 0.5), 0.14, 0.08, bark, 4)
	_blob(st, Vector3(0, 4.0, 0), Vector3(1.85, 1.55, 1.85), Color(0.25, 0.47, 0.19), 8, 0.10)
	_blob(st, Vector3(1.15, 3.2, 0.6), Vector3(1.25, 1.0, 1.25), Color(0.29, 0.52, 0.20), 7, 0.10)
	_blob(st, Vector3(-0.9, 3.1, -0.7), Vector3(1.30, 1.0, 1.25), Color(0.22, 0.42, 0.18), 7, 0.10)
	return _commit(st)

func _pine_mesh() -> ArrayMesh:
	var st := _begin()
	ShipBuilder._cylinder(st, Vector3.ZERO, Vector3(0, 1.6, 0), 0.26, 0.2, Color(0.32, 0.22, 0.15), 5)
	for k in 4:
		var y := 1.0 + k * 1.15
		ShipBuilder._cylinder(st, Vector3(0, y, 0), Vector3(0, y + 1.75, 0), 1.65 - k * 0.36, 0.05, Color(0.13, 0.33, 0.20).lightened(k * 0.05), 8)
	return _commit(st)

func _palm_mesh() -> ArrayMesh:
	var st := _begin()
	var path: Array[Vector3] = [Vector3.ZERO, Vector3(0.25, 1.4, 0), Vector3(0.75, 2.9, 0), Vector3(1.5, 4.5, 0)]
	for k in 3:
		ShipBuilder._cylinder(st, path[k], path[k + 1], 0.27 - k * 0.05, 0.22 - k * 0.045, Color(0.56, 0.43, 0.28).darkened(k % 2 * 0.1), 6)
	var top := path[3]
	for k in 3:
		_blob(st, top + Vector3(cos(k * 2.1) * 0.24, -0.15, sin(k * 2.1) * 0.24), Vector3(0.17, 0.2, 0.17), Color(0.42, 0.28, 0.12), 5)
	for i in 9:
		var a := TAU * i / 9.0 + 0.2
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a))
		var rise := 0.55 if i % 3 else 0.9
		var rib: Array[Vector3] = [top, top + out * 1.1 + Vector3(0, rise, 0), top + out * 2.2 + Vector3(0, rise * 0.55, 0), top + out * 3.0 + Vector3(0, -0.75, 0)]
		var wide: Array[float] = [0.08, 0.46, 0.38, 0.02]
		var col := Color(0.35, 0.57, 0.19) if i % 2 else Color(0.27, 0.49, 0.18)
		for k in 3:
			for s: float in [-1.0, 1.0]: # leaflets fold down on both sides of the rib
				var d0 := side * wide[k] * s - Vector3(0, wide[k] * 0.5, 0)
				var d1 := side * wide[k + 1] * s - Vector3(0, wide[k + 1] * 0.5, 0)
				ShipBuilder._quad(st, rib[k], rib[k + 1], rib[k + 1] + d1, rib[k] + d0, col.darkened(0.12 if s > 0 else 0.0), s > 0)
	return _commit(st)

func _bush_mesh() -> ArrayMesh:
	var st := _begin()
	_blob(st, Vector3(0, 0.5, 0), Vector3(0.95, 0.75, 0.9), Color(0.25, 0.45, 0.17), 7, 0.12)
	_blob(st, Vector3(0.75, 0.35, 0.3), Vector3(0.6, 0.5, 0.6), Color(0.33, 0.52, 0.20), 6, 0.12)
	for k in 5:
		_blob(st, Vector3(cos(k * 1.9) * 0.7, 0.75 + sin(k * 3.0) * 0.2, sin(k * 1.9) * 0.65), Vector3(0.10, 0.10, 0.10), Color(0.93, 0.50, 0.42), 5)
	return _commit(st)

func _grass_mesh() -> ArrayMesh:
	var st := _begin()
	for i in 9:
		var a := i * 2.4
		var at := Vector3(cos(a), 0, sin(a)) * (0.12 + i * 0.085)
		var side := Vector3(-sin(a * 1.7), 0, cos(a * 1.7)) * 0.10
		var tip := at + Vector3(cos(a) * 0.28, 0.65 + (i % 3) * 0.18, sin(a) * 0.28)
		ShipBuilder._quad(st, at - side, at + side, tip, tip, Color(0.42, 0.56, 0.20) if i % 2 else Color(0.34, 0.49, 0.17), false)
	return _commit(st)

func _rock_mesh() -> ArrayMesh:
	var st := _begin()
	_blob(st, Vector3(0, 0.3, 0), Vector3(1.7, 1.25, 1.3), Color(0.47, 0.44, 0.40), 7, 0.13)
	_blob(st, Vector3(1.4, 0.1, 0.7), Vector3(0.8, 0.6, 0.7), Color(0.42, 0.40, 0.37), 6, 0.13)
	return _commit(st)

func _town(map: WorldMap, port: Dictionary) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var dir: Vector2 = port.dir
	var side := dir.orthogonal()
	var at := func(p: Vector2, h: float) -> Vector3: return Vector3(p.x, h, p.y)
	var plank := Color(0.52, 0.37, 0.23)
	# Pier from the beach to just short of the anchorage.
	var a: Vector2 = port.land - dir * 5.0
	for i in 12:
		var p := a + dir * i * 2.0
		_block(st, at.call(p, 1.55), Vector3(0.92, 0.12, 1.7), dir, plank if i % 2 else plank.darkened(0.10))
		if i % 2:
			for s: float in [-1.5, 1.5]:
				ShipBuilder._cylinder(st, at.call(p + side * s, -5.0), at.call(p + side * s, 2.0), 0.16, 0.16, plank.darkened(0.35), 5)
	# Cargo on the quay, lamp posts, and boats drawn up alongside.
	for k in 9:
		var p: Vector2 = port.land - dir * _rng.randf_range(2.0, 6.5) + side * _rng.randf_range(2.5, 9.0) * (1.0 if k % 2 else -1.0)
		var h := map.height_at(p)
		if h < 0.5: continue
		if k % 3: _block(st, at.call(p, h + 0.5), Vector3(0.6, 0.55, 0.6), dir.rotated(k), Color(0.62, 0.44, 0.25))
		else: ShipBuilder._cylinder(st, at.call(p, h - 0.1), at.call(p, h + 1.1), 0.48, 0.42, Color(0.46, 0.30, 0.18), 8)
	for i: int in [1, 6, 11]:
		var p := a + dir * i * 2.0 + side * 1.45
		ShipBuilder._cylinder(st, at.call(p, 1.6), at.call(p, 3.6), 0.07, 0.06, plank.darkened(0.4), 4)
		ShipBuilder._cylinder(st, at.call(p, 3.6), at.call(p, 4.1), 0.18, 0.22, Color(1.0, 0.85, 0.5, 0.0), 6)
	# Houses climbing the slope behind it.
	var walls := [Color(0.93, 0.88, 0.76), Color(0.88, 0.72, 0.52), Color(0.80, 0.84, 0.82), Color(0.90, 0.80, 0.62)]
	var roofs := [Color(0.72, 0.30, 0.20), Color(0.60, 0.25, 0.20), Color(0.26, 0.42, 0.50)]
	var placed: Array[Vector2] = []
	var quarters: Array[MeshInstance3D] = []
	var main := st
	st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 600:
		if i in [150, 350]: # each quarter gets its share of tries
			quarters.append(_quarter(st))
			st = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			if i == 350: # a big town has a church
				_church(st, map, port, placed)
		if placed.size() >= [11, 19, 29][quarters.size()]:
			continue
		var p: Vector2 = port.land - dir * _rng.randf_range(5, 36) + side * _rng.randf_range(-29, 29)
		var h := map.height_at(p)
		if h < 1.2 or h > 13.0 or placed.any(func(o: Vector2) -> bool: return o.distance_to(p) < (6.2 if quarters.is_empty() else 5.6)) or p.distance_to(port.land - dir * 14.0) > 30.0:
			continue
		placed.append(p)
		var facing := dir.rotated(_rng.randf_range(-0.35, 0.35))
		var s := Vector3(_rng.randf_range(1.7, 2.5), _rng.randf_range(1.5, 2.7), _rng.randf_range(2.0, 3.1))
		var base: Vector3 = at.call(p, h + s.y - 0.9)
		_block(st, base, s, facing, walls[_rng.randi() % walls.size()])
		_roof(st, base + Vector3(0, s.y, 0), s * 1.14, facing, roofs[_rng.randi() % roofs.size()])
		for w: float in [-0.5, 0.5]:
			_block(st, base + Vector3(facing.x, 0, facing.y) * s.x + Vector3(-facing.y, 0, facing.x) * s.z * w + Vector3(0, 0.3, 0), Vector3(0.06, 0.42, 0.32), facing, Color(0.22, 0.26, 0.32, 0.0))
		if s.y > 2.0: # chimney
			_block(st, base + Vector3(-facing.y, 0, facing.x) * s.z * 0.55 + Vector3(0, s.y + s.x * 0.75, 0), Vector3(0.24, 0.75, 0.24), facing, Color(0.55, 0.42, 0.36))
	quarters.append(_quarter(st))
	_quarters.append(quarters)
	st = main
	show_level(port.number, port.level)
	# Lighthouse on the shoulder of the harbour.
	var lp: Vector2 = port.land + side * 17.0
	for k in 14:
		if map.height_at(lp) > 0.8:
			break
		lp -= dir * 2.0
	var lh := map.height_at(lp)
	for k in 5:
		ShipBuilder._cylinder(st, at.call(lp, lh - 1.0 + k * 2.2), at.call(lp, lh + 1.2 + k * 2.2), 1.7 - k * 0.16, 1.54 - k * 0.16, Color(0.93, 0.92, 0.88) if k % 2 == 0 else Color(0.76, 0.24, 0.20), 10)
	ShipBuilder._cylinder(st, at.call(lp, lh + 10.2), at.call(lp, lh + 11.6), 0.7, 0.7, Color(1.0, 0.88, 0.5, 0.0), 8)
	ShipBuilder._cylinder(st, at.call(lp, lh + 11.6), at.call(lp, lh + 12.8), 1.2, 0.05, roofs[0], 8)
	var mi := MeshInstance3D.new()
	mi.mesh = _commit(st)
	mi.material_override = Look.solid
	add_child(mi)
	var lamp := OmniLight3D.new()
	lamp.position = at.call((port.land as Vector2) - dir * 9.0, 9.0)
	lamp.omni_range = 42.0
	lamp.light_color = Color(1.0, 0.68, 0.36)
	lamp.visible = false
	add_child(lamp)
	_lamps.append(lamp)
	var tag := Label3D.new()
	tag.text = port.name
	tag.font = preload("res://client/ui/fonts/Rajdhani-Bold.ttf")
	tag.font_size = 64
	tag.pixel_size = 0.055
	tag.outline_size = 18
	tag.outline_modulate = Color(0.05, 0.12, 0.17, 0.85)
	tag.modulate = Color(1.0, 0.93, 0.74)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.position = Vector3(port.land.x, 23.0, port.land.y)
	add_child(tag)

func _quarter(st: SurfaceTool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _commit(st)
	mi.material_override = Look.solid
	add_child(mi)
	return mi

func _church(st: SurfaceTool, map: WorldMap, port: Dictionary, placed: Array[Vector2]) -> void:
	var dir: Vector2 = port.dir
	for i in 200:
		var p: Vector2 = port.land - dir * _rng.randf_range(12, 38) + dir.orthogonal() * _rng.randf_range(-22, 22)
		var h := map.height_at(p)
		if h < 1.4 or h > 14.0 or placed.any(func(o: Vector2) -> bool: return o.distance_to(p) < (7.5 if i < 120 else 5.8)):
			continue
		placed.append(p)
		var stone := Color(0.90, 0.88, 0.82)
		var base := Vector3(p.x, h + 1.8, p.y)
		_block(st, base, Vector3(2.0, 2.8, 3.6), dir, stone)
		_roof(st, base + Vector3(0, 2.8, 0), Vector3(2.3, 3.2, 3.9), dir, Color(0.26, 0.42, 0.50))
		var tower := base + Vector3(-dir.y, 0, dir.x) * 4.2
		_block(st, tower + Vector3(0, 2.6, 0), Vector3(1.3, 5.6, 1.3), dir, stone.darkened(0.05))
		ShipBuilder._cylinder(st, tower + Vector3(0, 8.2, 0), tower + Vector3(0, 12.6, 0), 1.9, 0.05, Color(0.26, 0.42, 0.50), 8)
		return

func _block(st: SurfaceTool, c: Vector3, h: Vector3, dir: Vector2, col: Color) -> void:
	var x := Vector3(dir.x, 0, dir.y) * h.x
	var y := Vector3(0, h.y, 0)
	var z := Vector3(-dir.y, 0, dir.x) * h.z
	for f: Array in [[x, y, z], [-x, y, -z], [z, y, -x], [-z, y, x]]:
		ShipBuilder._quad(st, c + f[0] - f[1] - f[2], c + f[0] - f[1] + f[2], c + f[0] + f[1] + f[2], c + f[0] + f[1] - f[2], col, false)
	ShipBuilder._quad(st, c + y - x - z, c + y + x - z, c + y + x + z, c + y - x + z, col, false)

func _roof(st: SurfaceTool, c: Vector3, h: Vector3, dir: Vector2, col: Color) -> void:
	var x := Vector3(dir.x, 0, dir.y) * h.x
	var z := Vector3(-dir.y, 0, dir.x) * h.z
	var r := Vector3(0, h.x * 0.85, 0)
	ShipBuilder._quad(st, c + x - z, c + x + z, c + r + z, c + r - z, col, false)
	ShipBuilder._quad(st, c - x + z, c - x - z, c + r - z, c + r + z, col.darkened(0.08), false)
	for s: float in [-1.0, 1.0]:
		st.set_color(Color(0.85, 0.78, 0.64))
		for p: Vector3 in [c + x + z * s, c + r + z * s, c - x + z * s]:
			st.add_vertex(p)
