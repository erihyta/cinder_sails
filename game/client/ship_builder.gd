class_name ShipBuilder
extends RefCounted
## Builds a ship model from its catalog row: length, beam, gun decks, rig, paint.
## Bow points along +X. A hull, the parts on its mounts (see ShipParts) and the standing
## rigging are joined into one mesh; each mast's sails are a node, so the yards can be
## braced to the wind.

const WOOD := Color(0.36, 0.22, 0.12)
const WOOD_DARK := Color(0.20, 0.12, 0.075)
const DECK := Color(0.72, 0.54, 0.34)
const TRIM := Color(0.90, 0.70, 0.32)
const IRON := Color(0.10, 0.10, 0.11)
const ROPE := Color(0.16, 0.12, 0.09)

const LAMP := Color(1.0, 0.80, 0.42, 0.0) # alpha 0 = lit at night, see solid.gdshader
const FLAT_UV := Vector2(0.1, 0.03) # middle of a plank: no seam on small parts

static var sway := 0.0 ## set while building plants: how far wind moves them per metre of height
static var _meshes := {} ## ship and what is built on -> {hull, sails, jibs, flag}, shared by sister ships

class Model:
	var root: Node3D
	var masts: Array[Node3D] = [] ## yard assemblies: rotate around Y
	var square: Array[bool] = []
	var sails: Array[MeshInstance3D] = []
	var mast_height := 0.0
	var flag: MeshInstance3D
	var muzzles: Array = [[], []] ## mouth of each gun, by side and from the stern

## paint = {canvas, flag, device, index}; look = the captain's own parts and colours, see ShipParts.stock
static func build(d: Dictionary, paint: Dictionary, look := {}) -> Model:
	# Class-specific cloth borders share the same material across the fleet.
	var bands: int = {"scout": 0, "warship": 1, "heavy": 2, "trader": 3, "siege": 4}.get(d.cls, 1)
	paint = paint.merged({bands = bands, border = Color(look.get("paint", d.paint))}).merged(look.get("sails", {}), true)
	var m := Model.new()
	m.root = Node3D.new()
	var set_: Dictionary = _meshes.get_or_add("%s %d %s %s" % [d.id, d.guns, d.get("built", ""), look], {})
	if set_.is_empty():
		_bake(d.merged({ paint = look.get("paint", d.paint) }, true), look, set_)
	m.mast_height = set_.mast_height
	m.muzzles = set_.muzzles
	for i in d.rig.length():
		var yards := Node3D.new()
		yards.position = set_.masts[i]
		m.root.add_child(yards)
		yards.add_child(_canvas(m, set_.sails[i], paint))
		m.masts.append(yards)
		m.square.append(d.rig[i] == "s")
	for mesh: ArrayMesh in set_.jibs:
		m.root.add_child(_canvas(m, mesh, paint))
	var hull := MeshInstance3D.new()
	hull.mesh = set_.hull
	m.root.add_child(hull)
	m.flag = MeshInstance3D.new()
	m.flag.mesh = set_.flag
	m.flag.set_surface_override_material(0, Look.sail)
	m.flag.set_instance_shader_parameter("canvas", paint.flag)
	m.flag.position = set_.flag_at
	m.root.add_child(m.flag)
	return m

static func _canvas(m: Model, mesh: ArrayMesh, paint: Dictionary) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.set_surface_override_material(0, Look.sail)
	if mesh.get_surface_count() > 1:
		mi.set_surface_override_material(1, Look.solid)
	mi.set_instance_shader_parameter("canvas", paint.canvas)
	mi.set_instance_shader_parameter("device", paint.device)
	mi.set_instance_shader_parameter("device_index", float(paint.index))
	mi.set_instance_shader_parameter("bands", float(paint.bands))
	mi.set_instance_shader_parameter("border_color", paint.border)
	m.sails.append(mi)
	return mi

static func _bake(d: Dictionary, look: Dictionary, out: Dictionary) -> void:
	var L: float = d.length
	var B: float = d.beam
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var all := ShipParts.Assembly.new()
	var where := mounts(d)
	var shell: PackedScene = ShipParts.stock.get(look.get("hull", ""))
	if shell != null:
		all.add(shell)
		where.merge(ShipParts.marked(shell), true)
	else:
		_hull(st, d, L, B)
		_fittings(st, d, L, B)
	out.muzzles = [[], []]
	for side in 2:
		var row: Array = where.guns[side]
		ShipParts.put(all, "cannon", row.slice(0, int(d.guns)), d, look)
		ShipParts.put(all, "shut", row.slice(int(d.guns)), d, look)
		for m: Dictionary in row.slice(0, int(d.guns)):
			out.muzzles[side].append((m.at as Transform3D) * Vector3(0, 0, ShipParts.reach(d)))
	ShipParts.put(all, "strap", where.straps, d, look)
	ShipParts.put(all, "figurehead", where.figureheads, d, look)
	ShipParts.put(all, "lantern", where.lanterns, d, look)
	out.flag_at = where.flags[0].at.origin
	var built: Array = d.get("built", [0, 0])
	var wide := 1.0 + 0.035 * int(built[1]) # better sails are bigger
	var y := deck_height(d)
	var n: int = d.rig.length()
	out.sails = []
	out.masts = []
	out.jibs = []
	out.mast_height = 0.0
	# Masts from bow to stern, main mast tallest.
	for i in n:
		var t := (float(i) + 0.5) / n
		var foot_at: Vector3 = (where.masts[mini(i, where.masts.size() - 1)].at as Transform3D).origin
		var x := foot_at.x
		y = foot_at.y
		var h := L * 0.86 * (1.0 - absf(t - 0.45) * 0.55) / (1.0 + 0.10 * n)
		out.mast_height = maxf(out.mast_height, h)
		out.masts.append(foot_at)
		var kind: String = d.rig[i]
		var r := 0.013 * L + 0.06
		# Lower mast, then a thinner topmast doubled in front of it.
		_cylinder(st, Vector3(x, y * 0.5, 0), Vector3(x - h * 0.018, y + h * 0.58, 0), r, r * 0.72, WOOD, 8)
		_cylinder(st, Vector3(x - h * 0.012 + r, y + h * 0.48, 0), Vector3(x - h * 0.03, y + h * 1.04, 0), r * 0.66, r * 0.25, WOOD.lightened(0.08), 7)
		if kind == "s":
			_cylinder(st, Vector3(x, y + h * 0.545, 0), Vector3(x, y + h * 0.57, 0), 0.030 * L, 0.042 * L, WOOD_DARK, 10)
			_box(st, Vector3(x - h * 0.02, y + h * 0.80, 0), Vector3(0.06, 0.05, L * 0.022), WOOD_DARK)
		# Shrouds with ratlines, and a backstay.
		var foot := _half_beam(0.5 + x / L, B) * 0.97
		for side: float in [-1.0, 1.0]:
			var top := Vector3(x - h * 0.015, y + h * 0.56, side * L * 0.02)
			var a := Vector3(x + L * 0.012, y + 0.35, side * foot)
			var b := Vector3(x - L * 0.045, y + 0.35, side * foot)
			for k in 4:
				_cylinder(st, a.lerp(b, k / 3.0), top, 0.028, 0.022, ROPE, 3)
			for k in range(1, 8):
				var f := k / 8.0 * 0.92
				_cylinder(st, a.lerp(top, f), b.lerp(top, f), 0.018, 0.018, ROPE, 3)
			_cylinder(st, Vector3(x - L * 0.10, y + 0.4, side * _half_beam(clampf(0.4 + x / L, 0.0, 1.0), B) * 0.97), Vector3(x - h * 0.028, y + h * 0.98, 0), 0.02, 0.016, ROPE, 3)
		out.sails.append(_square_sails(L, B, h, n, i == (n - 1) / 2, wide) if kind == "s" else _fore_aft_sail(L / maxf(n, 1.6) * wide, h, kind == "l", i == (n - 1) / 2))
	y = deck_height(d)
	out.jibs.append(_jib(L, y, out.mast_height, n, 1.0))
	if n > 1:
		out.jibs.append(_jib(L, y, out.mast_height, n, 0.62))
	st.generate_normals()
	all.add(st.commit())
	out.hull = all.commit()
	out.flag = _flag(1.1 + L * 0.055)

static func deck_height(d: Dictionary) -> float:
	return 0.75 + float(d.length) * 0.052 + (int(d.decks) - 1) * 1.15

## Half width at t = 0 (stern) .. 1 (bow).
static func _half_beam(t: float, B: float) -> float:
	var bow := sqrt(clampf((1.0 - t) / 0.42, 0.0, 1.0))
	var stern := lerpf(0.66, 1.0, smoothstep(0.0, 0.35, t))
	return B * 0.5 * minf(bow, 1.0) * stern

## Height of the deck line above its midships level: sweeps up at the ends, with
## a step for the quarterdeck.
static func _sheer(t: float, L: float) -> float:
	return pow(absf(t - 0.42) * 1.75, 2.0) * L * 0.045 + (L * 0.045 if t < 0.24 else 0.0)

static func _hull(st: SurfaceTool, d: Dictionary, L: float, B: float) -> void:
	var paint := Color(d.paint as String)
	var top := deck_height(d)
	const S := 32
	var rail := 0.35 + L * 0.014
	# Keel to rail: height, width fraction (fullest at the wale, tumbling home above), strake colour, plank rows.
	var rows: Array = [
		[-0.9 - L * 0.02, 0.10, WOOD_DARK], [-0.45, 0.58, WOOD_DARK], [0.10, 0.84, WOOD_DARK.lightened(0.05)], [top * 0.26, 0.96, WOOD],
		[top * 0.42, 1.03, WOOD_DARK], [top * 0.50, 1.0, paint], [top * 0.86, 0.96, TRIM], [top * 0.93, 0.965, paint.darkened(0.35)], [top + rail, 0.90, WOOD_DARK]]
	const DECK_ROW := 7
	var pt := func(i: int, r: int) -> Vector3:
		var t := float(i) / S
		var y: float = rows[r][0]
		var f := clampf(y / top, 0.0, 1.0)
		var x := (t - 0.5) * L
		x += f * L * 0.035 * smoothstep(0.75, 1.0, t) - (1.0 - f) * L * 0.06 * smoothstep(0.78, 1.0, t)
		x -= f * L * 0.02 * smoothstep(0.12, 0.0, t) # raked transom
		var narrow := lerpf(0.55, 1.0, clampf(f + smoothstep(0.0, 0.3, t), 0.0, 1.0)) # hull fines away under the stern
		return Vector3(x, y + _sheer(t, L) * f, _half_beam(t, B) * float(rows[r][1]) * narrow + 0.02)
	for r in rows.size() - 1:
		var c: Color = rows[r][2]
		for i in S:
			for side: float in [-1.0, 1.0]:
				var f := Vector3(1, 1, side)
				_plank_quad(st, pt.call(i, r) * f, pt.call(i + 1, r) * f, pt.call(i + 1, r + 1) * f, pt.call(i, r + 1) * f, c, side > 0.0, 1, false)
				if r == rows.size() - 2: # inside of the bulwark, set in a little so it does not fight the outside
					var o := Vector3(0, 0, -side * 0.12)
					_plank_quad(st, pt.call(i, r) * f + o, pt.call(i + 1, r) * f + o, pt.call(i + 1, r + 1) * f + o, pt.call(i, r + 1) * f + o, paint.lerp(WOOD, 0.6), side < 0.0, 2, false)
		# Transom.
		var a: Vector3 = pt.call(0, r)
		var b: Vector3 = pt.call(0, r + 1)
		_quad(st, a * Vector3(1, 1, -1), a, b, b * Vector3(1, 1, -1), paint.darkened(0.20) if r >= 4 else c, true)
	for i in S:
		var a: Vector3 = pt.call(i, DECK_ROW)
		var b: Vector3 = pt.call(i + 1, DECK_ROW)
		_plank_quad(st, a * Vector3(1, 1, -1), b * Vector3(1, 1, -1), b, a, DECK, false, 0, true)
		for side: float in [-1.0, 1.0]:
			var e: Vector3 = pt.call(i, rows.size() - 1) * Vector3(1, 1, side)
			var g: Vector3 = pt.call(i + 1, rows.size() - 1) * Vector3(1, 1, side)
			var o := Vector3(0, 0, 0.11 + L * 0.004) * side
			_quad(st, e - o, g - o, g + o, e + o, TRIM.darkened(0.12), true)

## Where the loose parts go on the hull we build: guns [port, starboard] from stern to bow, with
## a place for every gun the ship can ever have, the last ones towards the bow.
static func mounts(d: Dictionary) -> Dictionary:
	var L: float = d.length
	var B: float = d.beam
	var decks: int = d.decks
	var top := deck_height(d)
	var size := (0.20 + L * 0.007) / 0.3 # 1 for a gun port 0.6 m wide
	var ports := maxi(int(d.get("ports", 0)), int(d.guns))
	var per := ceili(float(ports) / decks)
	var out := { guns = [[], []], straps = [], lanterns = [], masts = [] }
	for side in 2:
		var way := side * 2.0 - 1.0
		var turn := 0.0 if side == 1 else PI
		for g in ports:
			var t := lerpf(0.20, 0.80, (float(g / decks) + 0.5) / per)
			var f := 0.68 if decks == 1 else lerpf(0.34, 0.82, float(g % decks) / (decks - 1))
			out.guns[side].append(ShipParts.mount(Vector3((t - 0.5) * L, top * f + _sheer(t, L) * f, way * _half_beam(t, B) * 0.99), turn, size))
		# Two straps for every level of the hull, between gun ports.
		var straps: int = d.get("built", [0, 0])[0] * 2
		for k in straps:
			var t := lerpf(0.20, 0.80, roundf((k + 0.5) / straps * per) / per)
			out.straps.append(ShipParts.mount(Vector3((t - 0.5) * L, top * 0.68 + _sheer(t, L) * 0.7, way * _half_beam(t, B)), turn, size))
	var bow := top + _sheer(1.0, L)
	out.figureheads = [ShipParts.mount(Vector3(L * 0.505, bow * 0.62, 0), PI / 2.0, size)]
	for k: float in ([0.0] if L < 22.0 else ([-0.6, 0.6] if L < 40.0 else [-0.7, 0.0, 0.7])):
		out.lanterns.append(ShipParts.mount(Vector3(-L * 0.525, top + _sheer(0.0, L) + 0.35 + L * 0.014, k * _half_beam(0.0, B) * 0.86), 0.0, size))
	var n: int = d.rig.length()
	for i in n: # bow to stern
		out.masts.append(ShipParts.mount(Vector3(lerpf(L * 0.33, -L * 0.36, (float(i) + 0.5) / n) if n > 1 else L * 0.06, top, 0)))
	out.flags = [ShipParts.mount(Vector3(-L * 0.5, top + L * 0.17, 0))]
	return out

## Everything standing on or hung from the hull.
static func _fittings(st: SurfaceTool, d: Dictionary, L: float, B: float) -> void:
	var paint := Color(d.paint as String)
	var top := deck_height(d)
	var rail := 0.35 + L * 0.014
	var deck := top * 0.93
	var stern_y := top + _sheer(0.0, L)
	# Bowsprit with jib-boom, figurehead, head rails.
	var bow := top + _sheer(1.0, L)
	_cylinder(st, Vector3(L * 0.40, bow + 0.1, 0), Vector3(L * 0.60, bow + L * 0.055, 0), 0.010 * L + 0.05, 0.007 * L + 0.04, WOOD, 7)
	_cylinder(st, Vector3(L * 0.56, bow + L * 0.047, 0), Vector3(L * 0.72, bow + L * 0.10, 0), 0.005 * L + 0.04, 0.03, WOOD.lightened(0.08), 6)
	for side: float in [-1.0, 1.0]:
		_cylinder(st, Vector3(L * 0.44, bow * 0.86, side * _half_beam(0.93, B)), Vector3(L * 0.55, bow * 0.80, 0), 0.05, 0.05, TRIM, 4)
		# Anchor at the cathead.
		var cat := Vector3(L * 0.37, bow * 0.86, side * (_half_beam(0.88, B) + 0.12))
		_box(st, cat + Vector3(0, 0.18, side * 0.12), Vector3(0.07, 0.07, 0.32), WOOD_DARK)
		_cylinder(st, cat + Vector3(0, 0.1, side * 0.2), cat + Vector3(0, -0.7 - L * 0.012, side * 0.16), 0.05, 0.05, IRON, 4)
		_box(st, cat + Vector3(0, -0.7 - L * 0.012, side * 0.16), Vector3(0.28 + L * 0.006, 0.05, 0.05), IRON)
	# Visible at anchor when the canvas is furled. Keep all fittings in the hull batch.
	if d.cls == "trader":
		for side: float in [-1.0, 1.0]:
			for i in 3:
				var cargo := Vector3((i - 1) * L * 0.055, deck + B * 0.09, side * B * 0.29)
				_box(st, cargo, Vector3(L * 0.025, B * 0.09, B * 0.087), DECK.darkened(0.15 * i))
				_box(st, cargo, Vector3(0.06, B * 0.095, B * 0.092), WOOD_DARK)
	elif d.cls == "heavy":
		for side: float in [-1.0, 1.0]:
			for k in 8:
				var t := 0.30 + 0.066 * k
				var rim := Vector3((t - 0.5) * L, top + _sheer(t, L) + rail, side * _half_beam(t, B) * 0.89)
				_box(st, rim, Vector3(L * 0.029, 0.18, 0.13), paint)
				_box(st, rim + Vector3.UP * 0.2, Vector3(L * 0.03, 0.036, 0.15), TRIM)
	# Stern gallery: lit window lights between gilt mullions, one row per deck.
	var tz := _half_beam(0.0, B) * 0.86
	var rows := maxi(1, int(d.decks))
	for r in rows:
		var y := lerpf(top * 0.62, stern_y * 0.90, (r + 1.0) / rows)
		var x := -L * 0.5 - L * 0.021
		var n := 4 + int(B * 0.35)
		_box(st, Vector3(x, y - 0.24 - L * 0.008, 0), Vector3(0.09, 0.05, tz), TRIM)
		_box(st, Vector3(x, y + 0.24 + L * 0.008, 0), Vector3(0.09, 0.05, tz), TRIM)
		for w in n:
			_box(st, Vector3(x, y, (float(w) + 0.5 - n * 0.5) / n * tz * 1.9), Vector3(0.05, 0.20 + L * 0.007, tz / n * 0.70), LAMP)
	# Taffrail and flagstaff.
	_box(st, Vector3(-L * 0.515, stern_y + rail, 0), Vector3(0.10, 0.10, tz), TRIM)
	_cylinder(st, Vector3(-L * 0.5, stern_y, 0), Vector3(-L * 0.5, top + L * 0.18 + 0.9, 0), 0.05, 0.03, WOOD, 5)
	_box(st, Vector3(-L * 0.52, top * 0.28, 0), Vector3(L * 0.020, top * 0.55, 0.09), WOOD_DARK)
	# Quarterdeck front with doors, rail and steps; wheel.
	var qx := -L * 0.262
	var qh := L * 0.045 * 0.93
	var qz := _half_beam(0.24, B) * 0.90
	_box(st, Vector3(qx, deck + qh * 0.5 + 0.1, 0), Vector3(0.08, qh * 0.5, qz), paint.lerp(WOOD, 0.45))
	_box(st, Vector3(qx + 0.09, deck + qh * 0.42 + 0.1, 0), Vector3(0.03, qh * 0.36, 0.35 + B * 0.03), WOOD_DARK)
	for side: float in [-1.0, 1.0]:
		_box(st, Vector3(qx + 0.09, deck + qh * 0.55 + 0.1, side * qz * 0.45), Vector3(0.03, qh * 0.16, qz * 0.10), LAMP)
		for k in 4:
			_box(st, Vector3(qx + 0.25 + k * 0.24, deck + qh * (0.85 - k * 0.22), side * qz * 0.80), Vector3(0.14, 0.05, qz * 0.13), DECK.darkened(0.15))
	for k in 9:
		_cylinder(st, Vector3(qx, deck + qh, (k / 4.0 - 1.0) * qz), Vector3(qx, deck + qh + 0.62, (k / 4.0 - 1.0) * qz), 0.045, 0.045, TRIM, 4)
	_box(st, Vector3(qx, deck + qh + 0.66, 0), Vector3(0.07, 0.05, qz), WOOD)
	var wheel := Vector3(qx - L * 0.045, deck + qh + 0.65 + L * 0.004, 0)
	for k in 8:
		var a := TAU * k / 8.0
		var s := 0.42 + L * 0.006
		_cylinder(st, wheel, wheel + Vector3(0, cos(a), sin(a)) * s * 1.2, 0.03, 0.025, WOOD, 3)
		_cylinder(st, wheel + Vector3(0, cos(a), sin(a)) * s, wheel + Vector3(0, cos(a + TAU / 8), sin(a + TAU / 8)) * s, 0.04, 0.04, WOOD_DARK, 4)
	# Grated hatches, capstan, and a boat amidships on anything big enough to carry one.
	for hx: float in [L * 0.20, -L * 0.14]:
		_box(st, Vector3(hx, deck + 0.10, 0), Vector3(L * 0.042, 0.14, B * 0.13), WOOD)
		for k in 5:
			_box(st, Vector3(hx + (k - 2) * L * 0.015, deck + 0.25, 0), Vector3(L * 0.004, 0.02, B * 0.115), WOOD_DARK)
	_cylinder(st, Vector3(-L * 0.20, deck, 0), Vector3(-L * 0.20, deck + 0.75, 0), 0.24 + L * 0.004, 0.32 + L * 0.004, WOOD, 8)
	if L >= 18.0 and not d.has("mortar"):
		_boat(st, Vector3(L * 0.045, deck + 0.42, B * 0.14), L * 0.15, B * 0.13)
	if d.has("mortar"):
		_cylinder(st, Vector3(L * 0.01, deck, 0), Vector3(L * 0.01, deck + 0.35, 0), B * 0.24, B * 0.22, WOOD_DARK, 12)
		_cylinder(st, Vector3(0, deck + 0.3, 0), Vector3(L * 0.05, deck + 0.5 + L * 0.055, 0), B * 0.13, B * 0.15, IRON, 12)

static func _boat(st: SurfaceTool, c: Vector3, span: float, w: float, col := Color(0.80, 0.74, 0.62)) -> void:
	const S := 8
	for i in S:
		var t0 := float(i) / S
		var t1 := float(i + 1) / S
		var p := func(t: float, y: float, k: float) -> Vector3: return c + Vector3((t - 0.5) * span, y * w + pow(absf(t - 0.5) * 2.0, 2.0) * w * 0.25, sqrt(maxf(0.0, 1.0 - pow(absf(t * 1.9 - 0.85) / 1.06, 2.6))) * w * k)
		for side: float in [-1.0, 1.0]:
			_quad(st, p.call(t0, 0.35, side), p.call(t1, 0.35, side), p.call(t1, -0.45, side * 0.35), p.call(t0, -0.45, side * 0.35), col, side < 0.0)
		_quad(st, p.call(t0, 0.05, -0.9), p.call(t1, 0.05, -0.9), p.call(t1, 0.05, 0.9), p.call(t0, 0.05, 0.9), WOOD, false)
	for t: float in [0.3, 0.5, 0.7]:
		_box(st, c + Vector3((t - 0.5) * span, w * 0.18, 0), Vector3(span * 0.025, 0.03, w * 0.8), DECK)

# --- Sails ------------------------------------------------------------------

## Three tapering courses on yards. Surface 0 = canvas, 1 = spars.
static func _square_sails(L: float, B: float, h: float, n: int, marked: bool, wide := 1.0) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sp := SurfaceTool.new()
	sp.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w0 := (minf(B * 1.25, L * 0.36) + 0.4 / n) * wide
	var bands := [[0.50, 0.16, 1.0], [0.79, 0.53, 0.82], [0.97, 0.81, 0.58]]
	for b: Array in bands:
		var y1: float = h * b[0]
		var y0: float = h * b[1]
		var w: float = w0 * b[2]
		var wl := w * 1.10
		var off := 0.10 + L * 0.012
		var top_l := Vector3(off, y1, -w)
		var top_r := Vector3(off, y1, w)
		_sheet(st, top_l, top_r, Vector3(off, y0, -wl), Vector3(off, y0, wl), w * 0.58, true, marked and y1 < h * 0.8)
		_cylinder(sp, Vector3(off, y1 + 0.05, -w * 1.08), Vector3(off, y1 + 0.05, w * 1.08), 0.05 + L * 0.004, 0.05 + L * 0.004, WOOD, 6)
	var m := st.commit()
	sp.generate_normals()
	return sp.commit(m)

static func _fore_aft_sail(span: float, h: float, lateen: bool, marked: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sp := SurfaceTool.new()
	sp.begin(Mesh.PRIMITIVE_TRIANGLES)
	var foot := span * 0.72
	if lateen:
		var a := Vector3(span * 0.30, h * 0.26, 0.12)
		var b := Vector3(-span * 0.52, h * 1.02, 0.12)
		_sheet(st, a, b, Vector3(span * 0.22, h * 0.20, 0.12), Vector3(-foot, h * 0.18, 0.12), span * 0.18, false, marked)
		_cylinder(sp, a, b, 0.07, 0.05, WOOD, 5)
	else:
		var throat := Vector3(-0.15, h * 0.70, 0)
		var peak := Vector3(-foot * 0.72, h * 0.98, 0)
		_sheet(st, throat, peak, Vector3(-0.15, h * 0.13, 0), Vector3(-foot, h * 0.15, 0), span * 0.17, false, marked)
		_cylinder(sp, throat, peak, 0.08, 0.05, WOOD, 5)
		_cylinder(sp, Vector3(0, h * 0.12, 0), Vector3(-foot * 1.04, h * 0.14, 0), 0.09, 0.06, WOOD, 5)
	var m := st.commit()
	sp.generate_normals()
	return sp.commit(m)

static func _jib(L: float, y: float, h: float, n: int, reach: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mast_x := L * (0.06 if n == 1 else lerpf(0.33, -0.36, 0.5 / n))
	var head := Vector3(mast_x + 0.2, y + h * lerpf(0.52, 0.80, (reach - 0.62) / 0.38), 0)
	var tack := Vector3(mast_x, 0, 0).lerp(Vector3(L * 0.70, 0, 0), reach) + Vector3(0, y + L * lerpf(0.05, 0.13, (reach - 0.62) / 0.38), 0)
	_sheet(st, head, head + Vector3(0.05, 0, 0), Vector3(mast_x + L * 0.05, y + h * 0.16, 0), tack, L * 0.05, false, false)
	return st.commit()

static func _flag(s: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_sheet(st, Vector3(0, s * 0.35, 0), Vector3(-s * 1.7, s * 0.35, 0), Vector3(0, -s * 0.5, 0), Vector3(-s * 1.7, -s * 0.5, 0), s * 0.35, false, false)
	return st.commit()

## A subdivided four-corner sheet carrying the data sail.gdshader needs.
static func _sheet(st: SurfaceTool, top_left: Vector3, top_right: Vector3, bl: Vector3, br: Vector3, depth: float, square: bool, marked: bool) -> void:
	const U := 8
	const V := 6
	var at := func(u: float, v: float) -> void:
		var top := top_left.lerp(top_right, u)
		var p := top.lerp(bl.lerp(br, u), v)
		# Square sails have a hollow foot.
		if square: p.y += sin(u * PI) * v * v * (top_left.y - bl.y) * 0.14
		st.set_uv(Vector2(u, v))
		st.set_uv2(Vector2(depth, top.y - p.y))
		st.set_color(Color(1.0 if marked else 0.0, 0, 0, 1.0 if square else 0.0))
		st.set_normal(Vector3.RIGHT if square else Vector3.BACK)
		st.add_vertex(p)
	for j in V:
		for i in U:
			var u0 := float(i) / U
			var u1 := float(i + 1) / U
			var v0 := float(j) / V
			var v1 := float(j + 1) / V
			for c: Vector2 in [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v0), Vector2(u1, v1), Vector2(u0, v1)]:
				at.call(c.x, c.y)

# --- Primitives (flat shaded) -----------------------------------------------

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, flip: bool) -> void:
	st.set_smooth_group(-1)
	st.set_color(col)
	st.set_uv(FLAT_UV)
	for p: Vector3 in ([a, c, b, a, d, c] if flip else [a, b, c, a, c, d]):
		st.set_uv2(Vector2(maxf(0.0, p.y) * sway, 0.0))
		st.add_vertex(p)

## Smooth-shaded and planked: strakes run along x; `flat_` lays them on a deck.
static func _plank_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, flip: bool, group: int, flat_: bool) -> void:
	st.set_smooth_group(group)
	st.set_color(col)
	st.set_uv2(Vector2.ZERO)
	for p: Vector3 in ([a, c, b, a, d, c] if flip else [a, b, c, a, c, d]):
		st.set_uv(Vector2(p.x / 9.0, (p.z if flat_ else p.y) / 4.6))
		st.add_vertex(p)

static func _box(st: SurfaceTool, c: Vector3, h: Vector3, col: Color) -> void:
	for ax in 3:
		var u := Vector3.ZERO
		var v := Vector3.ZERO
		var n := Vector3.ZERO
		n[ax] = h[ax]
		u[(ax + 1) % 3] = h[(ax + 1) % 3]
		v[(ax + 2) % 3] = h[(ax + 2) % 3]
		_quad(st, c + n - u - v, c + n + u - v, c + n + u + v, c + n - u + v, col, true)
		_quad(st, c - n - u - v, c - n + u - v, c - n + u + v, c - n - u + v, col, false)

static func _cylinder(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, col: Color, sides := 7) -> void:
	var axis := (b - a).normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	for i in sides:
		var r0 := u * cos(TAU * i / sides) + v * sin(TAU * i / sides)
		var r1 := u * cos(TAU * (i + 1) / sides) + v * sin(TAU * (i + 1) / sides)
		_quad(st, a + r0 * ra, a + r1 * ra, b + r1 * rb, b + r0 * rb, col, true)
		st.set_color(col)
		st.add_vertex(b); st.add_vertex(b + r0 * rb); st.add_vertex(b + r1 * rb)
