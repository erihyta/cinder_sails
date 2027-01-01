class_name Terrain
extends Node3D
## Island meshes, trees and harbour towns, built from the sim's heightfield.

var _low := false
var _ridge := FastNoiseLite.new()
var _rng := RandomNumberGenerator.new()
var _beacons: Array[SpotLight3D] = []
var _flocks: Array[MultiMeshInstance3D] = []
var _lamps: Array[OmniLight3D] = []
var _quarters: Array[Array] = [] ## by port number: the houses each level adds

func build(map: WorldMap, low: bool) -> void:
	_low = low
	_rng.seed = map.seed_value
	var woods := FastNoiseLite.new() # where forest gives way to meadow
	woods.seed = map.seed_value
	woods.frequency = 0.027
	_ridge.seed = map.seed_value + 11
	_ridge.frequency = 0.068
	_ridge.fractal_octaves = 3
	var plants := {}
	for k: String in ["tree", "aspen", "pine", "palm", "bush", "grass", "rock", "crag"]:
		plants[k] = [] as Array[Transform3D]
	for isl in map.islands:
		var shade: Array[Vector2] = []
		_scatter(map, isl, woods, plants, shade)
		_island(map, isl, shade)
	ShipBuilder.sway = 0.10
	var meshes := {
		tree = _tree_mesh(preload("res://client/trees/oak.obj")),
		aspen = _tree_mesh(preload("res://client/trees/aspen.obj")),
		pine = _tree_mesh(preload("res://client/trees/pine.obj")),
		palm = _palm_mesh(), bush = _bush_mesh()
	}
	ShipBuilder.sway = 0.45
	meshes.grass = _grass_mesh()
	ShipBuilder.sway = 0.0
	meshes.rock = _rock_mesh()
	meshes.crag = _crag_mesh()
	for k: String in plants:
		_multimesh(meshes[k], plants[k], k != "grass", 150.0 if k in ["grass", "bush"] else 0.0, Look.foliage.get(k, Look.solid))
	for port in map.ports:
		_town(map, port)

## A town of level n shows its first n quarters.
func show_level(port: int, level: int) -> void:
	for i in _quarters[port].size():
		_quarters[port][i].visible = i < level

func update(night: float, near: Vector2, time: float, storm: float) -> void:
	for beam in _beacons:
		beam.visible = night > 0.02 and Vector2(beam.position.x, beam.position.z).distance_to(near) < 290.0
		beam.rotation = Vector3(-0.25, time * 0.69 + beam.position.x, 0.0)
		beam.light_energy = night * 36.0
	for flock in _flocks:
		flock.visible = night < 0.72 and storm < 0.65 and Vector2(flock.position.x, flock.position.z).distance_to(near) < 240.0
		if not flock.visible: continue
		for i in flock.multimesh.instance_count:
			# Offset orbits around the anchorage.
			var phase := time * (0.39 + 0.023 * i) + i * 0.51 + flock.position.x
			var at := Vector3(cos(phase) * (15 + i), sin(phase * 2.0) * 1.4 + i * 0.8, sin(phase) * (15 + i))
			var bank := Basis(Vector3.UP, -phase - PI * 0.5) * Basis(Vector3.RIGHT, -0.24)
			flock.multimesh.set_instance_transform(i, Transform3D(bank, at))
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
	# Weathering above the beach only. Keep the town foundations on the sim surface.
	if v < 3.0: return v
	var fold := absf(_ridge.get_noise_2dv(p))
	return v + smoothstep(3.0, 17.0, v) * ((0.33 - fold) * 5.5 + 0.68 * sin(v * 1.24 + fold))

func _island(map: WorldMap, isl: Dictionary, shade: Array[Vector2]) -> void:
	var c := WorldMap.CELL if _low else WorldMap.CELL * 0.5
	var reach: float = snappedf(float(isl.radius) * 1.6, WorldMap.CELL)
	var o := Vector2(snappedf(isl.pos.x, WorldMap.CELL), snappedf(isl.pos.y, WorldMap.CELL)) - Vector2(reach, reach)
	var n := int(reach * 2.0 / c) + 1
	var h := PackedFloat32Array()
	h.resize(n * n)
	for y in n:
		for x in n:
			h[y * n + x] = _height(map, o + Vector2(x, y) * c)
	# Paint the forest floor into the vertex grid. No per-pixel tree queries.
	var canopy := PackedFloat32Array()
	canopy.resize(n * n)
	for p in shade:
		var g := (p - o) / c
		for y in range(maxi(0, int(g.y) - 2), mini(n, int(g.y) + 4)):
			for x in range(maxi(0, int(g.x) - 2), mini(n, int(g.x) + 4)):
				var cover := 1.0 - smoothstep(0.0, 19.0, Vector2(x, y).distance_squared_to(g) * c * c)
				canopy[y * n + x] = maxf(canopy[y * n + x], cover)
	# Dirt lanes from the pier into the village and across the hillside.
	var lanes := PackedFloat32Array()
	lanes.resize(n * n)
	for port in map.ports:
		var grid: Vector2 = (port.land - o) / c
		var span := ceili(44.0 / c)
		for y in range(maxi(0, int(grid.y) - span), mini(n, int(grid.y) + span)):
			for x in range(maxi(0, int(grid.x) - span), mini(n, int(grid.x) + span)):
				var local := ((Vector2(x, y) - grid) * c).rotated(-port.dir.angle())
				var lane := absf(local.y + sin(local.x * 0.27) * 1.85)
				var crossroad := absf(local.x + 15.0 + cos(local.y * 0.2) * 2.4)
				var fade := 1.0 - smoothstep(21.0, 30.0, local.distance_to(Vector2(-12, 0)))
				lanes[y * n + x] = (1.0 - smoothstep(0.6, 3.3, minf(lane, crossroad))) * fade
	var colors := PackedColorArray()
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
					colors.append(Color(canopy[k], lanes[k], 0))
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
	arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.material_override = Look.terrain
	add_child(mi)

func _scatter(map: WorldMap, isl: Dictionary, woods: FastNoiseLite, plants: Dictionary, shade: Array[Vector2]) -> void:
	var r: float = isl.radius
	for i in int(r * r * (0.10 if _low else 0.24)):
		var p: Vector2 = isl.pos + Vector2.from_angle(_rng.randf() * TAU) * sqrt(_rng.randf()) * r * 1.35
		var h := _height(map, p)
		if h < -1.7:
			continue
		var gradient := Vector2(
			map.height_at(p + Vector2(2, 0)) - map.height_at(p - Vector2(2, 0)),
			map.height_at(p + Vector2(0, 2)) - map.height_at(p - Vector2(0, 2)))
		var slope := absf(gradient.x) + absf(gradient.y)
		var clear := false
		for port in map.ports:
			clear = clear or p.distance_to((port.land as Vector2) - (port.dir as Vector2) * 14.0) < 31.0
		var s := _rng.randf_range(0.68, 1.46)
		var xf := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.85, 1.2), s)), Vector3(p.x, h - 0.1, p.y))
		var wood := woods.get_noise_2dv(p) * 1.6 + 0.25 # > 0 in the forest
		var roll := _rng.randf()
		if h < 0.5:
			if roll < 0.08 and h > -0.85 and not clear: plants.rock.append(xf)
		elif h < 2.3:
			if clear: continue
			if roll < 0.22:
				plants.palm.append(xf)
				shade.append(p)
			elif roll < 0.34 and h > 1.5: plants.grass.append(xf)
			elif roll < 0.36: plants.rock.append(xf)
		elif not clear and slope > 3.6:
			if roll < 0.32 and h > 5.2:
				# The long axis runs along the contour, with the foot sunk into the slope.
				var tilt := Basis(Vector3.UP, PI * 0.5 - gradient.angle() + (roll - 0.16) * 2.5)
				xf.basis = tilt.scaled_local(Vector3(s * 1.48, s * (0.63 + roll), s * 0.87))
				xf.origin.y -= 0.85
				plants.crag.append(xf)
				shade.append(p)
			elif roll < 0.44: plants.rock.append(xf)
			elif roll > 0.86: plants.bush.append(xf)
		elif clear:
			if roll < 0.12: plants.bush.append(xf)
			elif roll < 0.4: plants.grass.append(xf)
		elif roll < 0.55 * clampf(wood * 2.0, 0.0, 1.0):
			shade.append(p)
			var climate := woods.get_noise_2d(p.y, p.x)
			if h > 7.7 + climate * 8.0: plants.pine.append(xf)
			elif climate > 0.22 or roll < 0.067: plants.aspen.append(xf)
			else: plants.tree.append(xf)
		elif roll > 0.94: plants.rock.append(xf)
		elif roll > 0.82: plants.bush.append(xf)
		elif roll > 0.46: plants.grass.append(xf)

## Generic simplification collapses the disconnected leaf cards. Instead share
## the full vertex stream and omit only narrow wood faces at distance. Godot
## chooses the index buffer by projected size for each forest block.
static func _tree_mesh(source: ArrayMesh) -> ArrayMesh:
	var arrays := source.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var far := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		# bake_trees.mjs reserves negative U for bark. Keep every leaf and
		# the wider trunk faces, even when the canopy is only a few pixels.
		if uv[a].x < 0.0:
			var width := minf(verts[a].distance_to(verts[b]), minf(
					verts[b].distance_to(verts[c]), verts[c].distance_to(verts[a])))
			if width < 0.085: continue
		far.append(a)
		far.append(b)
		far.append(c)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {0.14: far})
	return mesh

func _multimesh(mesh: Mesh, list: Array, shadow: bool, max_distance: float, material: Material) -> void:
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
		n.material_override = material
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

func _palm_mesh() -> ArrayMesh:
	var st := _begin()
	var path: Array[Vector3] = [Vector3.ZERO, Vector3(0.25, 1.4, 0), Vector3(0.75, 2.9, 0), Vector3(1.5, 4.5, 0)]
	for k in 3:
		ShipBuilder._cylinder(st, path[k], path[k + 1], 0.27 - k * 0.05, 0.22 - k * 0.045, Color(0.56, 0.43, 0.28).darkened(k % 2 * 0.1), 6)
	var top := path[3]
	for k in 3:
		_blob(st, top + Vector3(cos(k * 2.1) * 0.24, -0.15, sin(k * 2.1) * 0.24), Vector3(0.17, 0.2, 0.17), Color(0.42, 0.28, 0.12), 5)
	for i in 12:
		var a := TAU * i / 12.0 + 0.2
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-sin(a), 0, cos(a))
		var rise := 0.55 + (i % 3) * 0.55
		var rib: Array[Vector3] = [top, top + out * 1.1 + Vector3(0, rise, 0), top + out * 2.2 + Vector3(0, rise * 0.55, 0), top + out * 3.35 + Vector3(0, rise - 1.85, 0)]
		var wide: Array[float] = [0.08, 0.59, 0.51, 0.02]
		var col := Color("206748").lerp(Color("94b938"), (rise - 0.55) * 0.85)
		for k in 3:
			for s: float in [-1.0, 1.0]: # leaflets fold down on both sides of the rib
				var d0 := side * wide[k] * s - Vector3(0, wide[k] * 0.5, 0)
				var d1 := side * wide[k + 1] * s - Vector3(0, wide[k + 1] * 0.5, 0)
				# A deep notch between leaflets breaks the smooth silhouette.
				for j in 3:
					var u := float(j) / 3.0
					var v := float(j + 1) / 3.0
					var a0 := rib[k].lerp(rib[k + 1], u)
					var a1 := rib[k].lerp(rib[k + 1], v)
					ShipBuilder._quad(st, a0, a1, a1 + d0.lerp(d1, v) + out * 0.25, a0 + d0.lerp(d1, u) + out * 0.39, col.darkened(0.12 if s > 0 else 0.0), s > 0)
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

# Stepped basalt outcrops, with broken shelves catching light on the upper edges.
func _crag_mesh() -> ArrayMesh:
	var st := _begin()
	for k in 3:
		var centre := Vector3(k * 1.75 - 1.6, -0.7 * k, sin(k * 3.9))
		var rings: Array[PackedVector3Array] = []
		for layer: Vector2 in [Vector2(-8.6, 1.21), Vector2(-1.1, 1.05), Vector2(-0.6, 0.91), Vector2(-0.28, 1.02), Vector2(1.0, 0.94), Vector2(1.45, 0.85), Vector2(1.58, 0.91), Vector2(3.3, 0.79), Vector2(3.85, 0.52)]:
			var row := PackedVector3Array()
			for j in 7:
				var a := TAU * j / 7.0 + k
				var r := layer.y * (1.0 + 0.21 * sin(j * 3.8 + k + layer.x * 0.27))
				row.append(centre + Vector3(cos(a) * 3.15 * r + layer.x * 0.34, layer.x + sin(a + k) * 0.95, sin(a) * 3.25 * r))
			rings.append(row)
		var tones := ["665b56", "9e8972", "614f48", "8d7b6a", "ae967c", "6b5851", "93806d", "baa687"]
		for j in 7:
			var next := (j + 1) % 7
			for i in tones.size():
				var col := Color(tones[i]).darkened(0.11 * (j % 3))
				ShipBuilder._quad(st, rings[i][j], rings[i][next], rings[i+1][next], rings[i+1][j], col, false)
			ShipBuilder._quad(st, rings[-1][j], rings[-1][next], centre + Vector3.UP * 3.9, centre + Vector3.UP * 3.9, Color("959063"), false)
	return _commit(st)

func _town(map: WorldMap, port: Dictionary) -> void:
	var st := _begin()
	var dir: Vector2 = port.dir
	var side := dir.orthogonal()
	var at := func(p: Vector2, h: float) -> Vector3: return Vector3(p.x, h, p.y)
	var plank := Color("95613b")
	var iron := Color("28363a")
	var trim := Color(["22767a", "526680", "b45130", "356467", "955434", "436587"][port.number % 6])
	# Reserve the lighthouse plot before laying out the streets.
	var lp: Vector2 = port.land + side * 17.0
	for k in 14:
		if _height(map, lp) > 0.8: break
		lp -= dir * 2.0
	var lh := _height(map, lp)
	var a: Vector2 = port.land - dir * 5.0
	var inland := 0
	while inland < 24 and _height(map, a - dir * inland * 0.5) < 1.6:
		inland += 1
	for i in range(-inland, 48):
		var p := a + dir * i * 0.5
		var width := 3.55 if i >= 38 or (i >= 0 and i < 11) else 1.8
		_block(st, at.call(p, 1.55), Vector3(0.244, 0.14, width), dir, plank.darkened(0.05 * ((i * 7) % 5)))
		if posmod(i, 8) == 4:
			_block(st, at.call(p, 1.28), Vector3(0.20, 0.18, width + 0.18), dir, plank.darkened(0.4))
			for sign_: int in [-1, 1]:
				var foot := p + side * (width - 0.2) * sign_
				ShipBuilder._cylinder(st, at.call(foot, -5.0), at.call(foot, 2.26), 0.22, 0.20, plank.darkened(0.35), 7)
				ShipBuilder._cylinder(st, at.call(foot, 1.97), at.call(foot, 2.12), 0.23, 0.23, Color("d7b573"), 7)
				if i >= 20 and i <= 36:
					var end: Vector3 = at.call(foot, 2.03)
					var mid := end - Vector3(dir.x * 2, 0.26, dir.y * 2)
					ShipBuilder._cylinder(st, end, mid, 0.05, 0.05, iron, 4)
					ShipBuilder._cylinder(st, mid, end - Vector3(dir.x, 0, dir.y) * 4, 0.05, 0.05, iron, 4)
	for i in 3:
		var crate: Vector3 = at.call(a + dir * (20.1 + i * 1.17) - side * 2.4, 2.2)
		_block(st, crate, Vector3(0.53, 0.51, 0.5), dir, plank.lightened(0.19))
		for offset in [-0.33, 0.33]:
			_block(st, crate + Vector3(dir.x, 0, dir.y) * offset, Vector3(0.045, 0.53, 0.52), dir, iron)
	# Cargo on the quay, lamp posts, and boats drawn up alongside.
	for k in 9:
		var p: Vector2 = port.land - dir * _rng.randf_range(2.0, 6.5) + side * _rng.randf_range(2.5, 9.0) * (1.0 if k % 2 else -1.0)
		var h := _height(map, p)
		if h < 0.5: continue
		if k % 3: _block(st, at.call(p, h + 0.5), Vector3(0.6, 0.55, 0.6), dir.rotated(k), Color(0.62, 0.44, 0.25))
		else: ShipBuilder._cylinder(st, at.call(p, h - 0.1), at.call(p, h + 1.1), 0.48, 0.42, Color(0.46, 0.30, 0.18), 8)
	for i: int in [1, 6, 11]:
		var p := a + dir * i * 2.0 + side * 1.45
		ShipBuilder._cylinder(st, at.call(p, 1.6), at.call(p, 3.6), 0.07, 0.06, plank.darkened(0.4), 4)
		ShipBuilder._cylinder(st, at.call(p, 3.6), at.call(p, 4.1), 0.18, 0.22, Color(1.0, 0.85, 0.5, 0.0), 6)
	# Houses climbing the slope behind it.
	var walls := [Color(0.93, 0.88, 0.76), Color(0.88, 0.72, 0.52), Color(0.80, 0.84, 0.82), Color(0.90, 0.80, 0.62)]
	var roofs := [Color("c05831"), Color("983921"), trim, Color("d7713e")]
	var placed: Array[Vector2] = [lp]
	var quarters: Array[MeshInstance3D] = []
	var main := st
	st = _begin()
	for i in 600:
		if i in [150, 350]: # each quarter gets its share of tries
			quarters.append(_build_static(st))
			st = _begin()
			if i == 350: # a big town has a church
				_church(st, map, port, placed)
		if placed.size() >= [11, 19, 29][quarters.size()]:
			continue
		var p: Vector2 = port.land - dir * _rng.randf_range(5, 36) + side * _rng.randf_range(-29, 29)
		var h := _height(map, p)
		if h < 1.2 or h > 13.0 or placed.any(func(o: Vector2) -> bool: return o.distance_to(p) < (6.2 if quarters.is_empty() else 5.6)) or p.distance_to(port.land - dir * 14.0) > 30.0:
			continue
		var street := (p - (port.land as Vector2)).rotated(-dir.angle())
		if absf(street.y + sin(street.x * 0.27) * 1.85) < 3.5: continue
		placed.append(p)
		var facing := dir.rotated(_rng.randf_range(-0.35, 0.35))
		var s := Vector3(_rng.randf_range(1.7, 2.5), _rng.randf_range(1.5, 2.7), _rng.randf_range(2.0, 3.1))
		var base: Vector3 = at.call(p, h + s.y - 0.9)
		var roof: Color = roofs[_rng.randi() % roofs.size()]
		var forward := Vector3(facing.x, 0, facing.y)
		var along := Vector3(-facing.y, 0, facing.x)
		var wall: Color = walls[_rng.randi() % walls.size()]
		_block(st, base, s, facing, wall)
		_block(st, base - Vector3.UP * s.y, Vector3(s.x + 0.13, 1.05, s.z + 0.13), facing, Color("867563"))
		_block(st, base + Vector3.UP * (s.y - 0.13), Vector3(s.x + 0.12, 0.14, s.z + 0.12), facing, plank.darkened(0.44))
		_roof(st, base + Vector3.UP * s.y, s * 1.14, facing, roof)
		# Deep shutters and an overhanging lintel frame the front door.
		var door := base + forward * s.x - Vector3.UP * (s.y - 1.93)
		_block(st, door, Vector3(0.15, 1.0, 0.52), facing, trim.darkened(0.4))
		_block(st, door + Vector3.UP * 0.92, Vector3(0.27, 0.08, 0.67), facing, plank.darkened(0.38))
		for sign_: int in [-1, 1]:
			var window := base + forward * s.x + along * s.z * 0.62 * sign_ + Vector3.UP * 0.32
			_block(st, window, Vector3(0.12, 0.59, 0.66), facing, trim)
			_block(st, window + forward * 0.13, Vector3(0.03, 0.48, 0.34), facing, Color(0.13, 0.20, 0.23, 0.0))
			_block(st, window - Vector3.UP * 0.55, Vector3(0.22, 0.08, 0.53), facing, wall)
			_block(st, base + along * s.z * sign_ + Vector3.UP * s.y, Vector3(0.4, 0.55, 0.09), facing, trim.darkened(0.48))
		if placed.size() % 3 == 0:
			# Striped street awning.
			var eave := base + forward * (s.x + 0.1) + Vector3.UP * (s.y - 0.16)
			var fall := forward * 1.46 - Vector3.UP * 0.64
			for k in 9:
				var u := eave + along * (k - 4.5) * 0.44
				var v := u + along * 0.44
				var cloth := Color("ffedbf") if k % 2 else trim
				ShipBuilder._quad(st, u, u + fall, v + fall, v, cloth, false)
				ShipBuilder._quad(st, u + fall, u + fall - Vector3.UP * 0.26, v + fall - Vector3.UP * 0.26, v + fall, cloth, false)
		if s.y > 2.0: # chimney
			_block(st, base + Vector3(-facing.y, 0, facing.x) * s.z * 0.55 + Vector3(0, s.y + s.x * 0.75, 0), Vector3(0.24, 0.75, 0.24), facing, Color(0.55, 0.42, 0.36))
	quarters.append(_build_static(st))
	_quarters.append(quarters)
	st = main
	show_level(port.number, port.level)
	# Lighthouse on the shoulder of the harbour.
	ShipBuilder._cylinder(st, at.call(lp, lh - 2.5), at.call(lp, lh + 0.7), 2.6, 2.2, Color("75614d"), 12)
	for k in 5:
		ShipBuilder._cylinder(st, at.call(lp, lh - 1.0 + k * 2.2), at.call(lp, lh + 1.2 + k * 2.2), 1.7 - k * 0.16, 1.54 - k * 0.16, Color(0.93, 0.92, 0.88) if k % 2 == 0 else Color(0.76, 0.24, 0.20), 10)
	var lantern: Vector3 = at.call(lp, lh + 10.1)
	ShipBuilder._cylinder(st, lantern - Vector3.UP * 0.45, lantern, 1.15, 1.83, iron, 12)
	ShipBuilder._cylinder(st, lantern, lantern + Vector3.UP * 0.14, 1.83, 1.83, plank, 12)
	for j in 12:
		var angle := j * TAU / 12
		var start := lantern + Vector3(cos(angle), 0, sin(angle)) * 1.72
		var end := lantern + Vector3(cos(angle + TAU/12), 0, sin(angle + TAU/12)) * 1.72
		ShipBuilder._cylinder(st, start, start + Vector3.UP * 0.9, 0.056, 0.056, iron, 4)
		ShipBuilder._cylinder(st, start + Vector3.UP * 0.9, end + Vector3.UP * 0.9, 0.06, 0.06, iron, 4)
		if j % 2 == 0:
			var frame := start.lerp(lantern, 0.49)
			ShipBuilder._cylinder(st, frame, frame + Vector3.UP * 1.54, 0.08, 0.08, iron, 5)
	for j in 3:
		var inset: Vector3 = at.call(lp + dir * (1.48 - 0.23 * j), lh + 2.1 + j * 3.1)
		_block(st, inset, Vector3(0.15, 0.54, 0.23), dir, iron)
	ShipBuilder._cylinder(st, at.call(lp, lh + 10.2), at.call(lp, lh + 11.6), 0.7, 0.7, Color(1.0, 0.88, 0.5, 0.0), 8)
	ShipBuilder._cylinder(st, at.call(lp, lh + 11.6), at.call(lp, lh + 12.8), 1.2, 0.05, roofs[0], 8)
	_build_static(st)
	if not _low:
		var beam := SpotLight3D.new()
		beam.position = lantern + Vector3.UP * 0.77
		beam.spot_angle = 9.5
		beam.spot_range = 82.0
		beam.spot_attenuation = 0.58
		beam.light_color = Color("ffe3a0")
		beam.visible = false
		add_child(beam)
		_beacons.append(beam)
		_gulls(at.call(port.pos, 10.5))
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
	tag.pixel_size = 0.042
	tag.outline_size = 18
	tag.outline_modulate = Color(0.05, 0.12, 0.17, 0.85)
	tag.modulate = Color(1.0, 0.93, 0.74)
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.position = Vector3(port.land.x, 23.0, port.land.y)
	add_child(tag)

# A whole flock is a single draw. The wingtip weights live in UV2.
func _gulls(centre: Vector3) -> void:
	var flock := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = 5
	if _flocks.is_empty():
		var st := _begin()
		for side: float in [-1.0, 1.0]:
			var wrist := Vector3(0.12, 0.21, 0.54 * side)
			var tip := Vector3(-0.34, 0.03, 1.13 * side)
			for p: Vector3 in [Vector3(-0.49, 0, 0), Vector3(0.39, 0, 0), wrist,
					Vector3(-0.49, 0, 0), wrist, wrist - Vector3.RIGHT * 0.29,
					wrist - Vector3.RIGHT * 0.29, wrist, tip]:
				st.set_color(Color("424754") if p == tip else Color("fff7e9"))
				st.set_uv2(Vector2(0, absf(p.z)))
				st.add_vertex(p)
		mm.mesh = _commit(st)
	else:
		mm.mesh = _flocks[0].multimesh.mesh
	flock.multimesh = mm
	flock.position = centre
	flock.material_override = Look.gull
	flock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flock)
	_flocks.append(flock)

func _build_static(st: SurfaceTool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _commit(st)
	mi.material_override = Look.solid
	add_child(mi)
	return mi

func _church(st: SurfaceTool, map: WorldMap, port: Dictionary, placed: Array[Vector2]) -> void:
	var dir: Vector2 = port.dir
	for i in 200:
		var p: Vector2 = port.land - dir * _rng.randf_range(12, 38) + dir.orthogonal() * _rng.randf_range(-22, 22)
		var h := _height(map, p)
		if h < 1.4 or h > 14.0 or placed.any(func(o: Vector2) -> bool: return o.distance_to(p) < (7.5 if i < 120 else 5.8)):
			continue
		placed.append(p)
		var stone := Color(0.90, 0.88, 0.82)
		var base := Vector3(p.x, h + 1.8, p.y)
		_block(st, base, Vector3(2.0, 2.8, 3.6), dir, stone)
		_roof(st, base + Vector3(0, 2.8, 0), Vector3(2.3, 3.2, 3.9), dir, Color(0.26, 0.42, 0.50))
		var side := Vector3(-dir.y, 0, dir.x)
		var tower := base + side * 4.2
		var trim := Color("76645b")
		_block(st, base - Vector3.UP * 1.55, Vector3(2.15, 1.38, 3.75), dir, trim)
		for face: int in [-1, 1]:
			var wall := base + Vector3(dir.x, 0, dir.y) * 2.0 * face
			for k in range(-1, 2):
				var pane := wall + side * k * 2.08 + Vector3.UP * 1.04
				_block(st, pane, Vector3(0.15, 1.10, 0.56), dir, trim)
				_block(st, pane, Vector3(0.18, 0.98, 0.41), dir, Color(0.12, 0.19, 0.25, 0.0))
		for j in 4:
			var front := dir.rotated(j * PI / 2)
			var belfry := tower + Vector3(front.x, 0, front.y) * 1.31 + Vector3.UP * 6.76
			_block(st, belfry, Vector3(0.08, 0.94, 0.58), front, Color("302f34"))
			_block(st, belfry, Vector3(0.14, 0.96, 0.07), front, stone)
		for band: float in [5.53, 8.10]:
			_block(st, tower + Vector3.UP * band, Vector3(1.51, 0.16, 1.51), dir, trim)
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
	_block(st, c + r, Vector3(0.14, 0.14, h.z + 0.1), dir, col.lightened(0.16))
	if not _low:
		for k in range(1, 7):
			for face: int in [-1, 1]:
				var seam := c + r.lerp(x * face, k / 7.0)
				_block(st, seam, Vector3(0.059, 0.045, h.z), dir, col.darkened(0.15))
	ShipBuilder._quad(st, c + x - z, c + x + z, c + r + z, c + r - z, col, false)
	ShipBuilder._quad(st, c - x + z, c - x - z, c + r - z, c + r + z, col.darkened(0.08), false)
	for s: float in [-1.0, 1.0]:
		st.set_color(Color(0.85, 0.78, 0.64))
		for p: Vector3 in [c + x + z * s, c + r + z * s, c - x + z * s]:
			st.add_vertex(p)
