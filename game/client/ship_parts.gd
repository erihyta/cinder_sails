class_name ShipParts
extends RefCounted
## The loose parts of a ship: cannon, shut gun port, iron strap, figurehead, lantern. A hull
## only says where they go (its mounts), so any hull takes any part, and an upgrade never
## needs another hull. Parts are looks: no rule and no number of the sim depends on them.
##
## A mount is {at: Transform3D, size: float}. At a mount +Z points away from the ship and Y up.
## Our own parts are built in metres for the ship they go on. A part from `stock` is made for
## size 1 and scaled.

const KINDS: Array[String] = ["cannon", "shut", "strap", "figurehead", "lantern"]

## Hand-made parts and hulls, id -> Mesh or PackedScene. A captain's look names them:
## {hull = id, cannon = id, .., paint = "#rrggbb", sails = {canvas, device, index, bands, border}}.
## A hull scene holds its meshes, and Marker3D nodes named Gun*, Strap*, Lantern*, Figurehead*,
## Mast* and Flag* (+Z outboard for guns and straps, the node's scale is the size). Sides are
## told apart by z, and guns are counted from the stern. Whatever has no marker goes
## where the hull we would have built has it.
static var stock := {}

## Joins meshes into one with a surface for each material, so a ship stays one draw call
## however many parts it has.
class Assembly:
	var _by_material := {}

	func add(part: Variant, at := Transform3D.IDENTITY) -> void:
		if part is Mesh:
			_join(part, at, [])
		elif part is PackedScene:
			var scene: Node = part.instantiate()
			_walk(scene, at)
			scene.free()

	func _walk(n: Node, at: Transform3D) -> void:
		if n is Node3D:
			at *= n.transform
		if n is MeshInstance3D and n.mesh != null:
			_join(n.mesh, at, range(n.mesh.get_surface_count()).map(func(i: int) -> Material: return n.get_active_material(i)))
		for c in n.get_children():
			_walk(c, at)

	func _join(mesh: Mesh, at: Transform3D, given: Array) -> void:
		for i in mesh.get_surface_count():
			var m: Material = given[i] if i < given.size() else mesh.surface_get_material(i)
			if m == null:
				m = Look.hull
			var st: SurfaceTool = _by_material.get(m)
			if st == null:
				st = SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				_by_material[m] = st
			st.append_from(mesh, i, at)

	func commit() -> ArrayMesh:
		var out := ArrayMesh.new()
		for m: Material in _by_material:
			_by_material[m].set_material(m)
			_by_material[m].commit(out)
		return out

static func mount(at: Vector3, turn := 0.0, size := 1.0) -> Dictionary:
	return { at = Transform3D(Basis(Vector3.UP, turn), at), size = size }

## Puts one kind of part on some mounts.
static func put(all: Assembly, kind: String, mounts: Array, d: Dictionary, look: Dictionary) -> void:
	if mounts.is_empty():
		return
	var made: Variant = stock.get(look.get(kind, ""))
	var ours: Mesh = _make(kind, d) if made == null else null
	for m: Dictionary in mounts:
		if made != null:
			all.add(made, (m.at as Transform3D) * Transform3D(Basis.from_scale(Vector3.ONE * float(m.size))))
		else:
			all.add(ours, m.at)

## The mounts a hull scene marks, in the form ShipBuilder.mounts gives them.
static func marked(scene: PackedScene) -> Dictionary:
	var out := {}
	var root := scene.instantiate()
	for n: Node in root.find_children("*", "Marker3D", true, false):
		var t := Transform3D.IDENTITY
		var up := n
		while up is Node3D:
			t = (up as Node3D).transform * t
			up = up.get_parent()
		var m := { at = Transform3D(t.basis.orthonormalized(), t.origin), size = t.basis.get_scale().x }
		for kind: String in ["Gun", "Strap", "Lantern", "Figurehead", "Mast", "Flag"]:
			if n.name.begins_with(kind):
				if kind == "Gun":
					(out.get_or_add("guns", [[], []]) as Array)[int(t.origin.z > 0.0)].append(m)
				else:
					(out.get_or_add(kind.to_lower() + "s", []) as Array).append(m)
	root.free()
	var from_stern := func(a: Dictionary, b: Dictionary) -> bool: return a.at.origin.x < b.at.origin.x
	for side: Array in out.get("guns", []):
		side.sort_custom(from_stern)
	if out.has("masts"): # rigged from bow to stern
		out.masts.sort_custom(from_stern)
		out.masts.reverse()
	return out

# --- Our own parts ----------------------------------------------------------

## How far a cannon's mouth is from its mount.
static func reach(d: Dictionary) -> float:
	return 0.46 + float(d.length) * 0.008

static func _make(kind: String, d: Dictionary) -> Mesh:
	var L: float = d.length
	var paint := Color(d.paint as String)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var s := 0.20 + L * 0.007 # half a gun port
	match kind:
		"cannon":
			ShipBuilder._box(st, Vector3.ZERO, Vector3(s * 1.18, s * 1.18, 0.05), ShipBuilder.TRIM.darkened(0.1))
			ShipBuilder._box(st, Vector3.ZERO, Vector3(s, s, 0.09), Color(0.05, 0.04, 0.04))
			# Raised port lid.
			var hinge := Vector3(0, s * 1.2, 0.04)
			var lip := hinge + Vector3(0, s * 0.75, s * 1.5)
			for k: float in [0.0, 0.05]:
				ShipBuilder._quad(st, hinge + Vector3(-s, k, 0), hinge + Vector3(s, k, 0), lip + Vector3(s, k, 0), lip + Vector3(-s, k, 0), paint.lightened(0.10) if k > 0.0 else Color(0.62, 0.16, 0.12), k > 0.0)
			var tip := reach(d)
			ShipBuilder._cylinder(st, Vector3(0, 0, -0.3), Vector3(0, 0.03, tip - 0.04), s * 0.50, s * 0.38, ShipBuilder.IRON, 7)
			ShipBuilder._cylinder(st, Vector3(0, 0.03, tip - 0.10), Vector3(0, 0.03, tip), s * 0.50, s * 0.50, ShipBuilder.IRON, 7)
		"shut":
			ShipBuilder._box(st, Vector3.ZERO, Vector3(s * 1.18, s * 1.18, 0.05), ShipBuilder.TRIM.darkened(0.1))
			ShipBuilder._box(st, Vector3.ZERO, Vector3(s, s, 0.09), paint.lightened(0.10))
			for side: float in [-0.55, 0.55]:
				ShipBuilder._box(st, Vector3(s * side, s * 0.35, 0.10), Vector3(s * 0.10, s * 0.75, 0.02), ShipBuilder.IRON)
		"strap":
			ShipBuilder._box(st, Vector3.ZERO, Vector3(0.10 + L * 0.004, ShipBuilder.deck_height(d) * 0.25, 0.12), ShipBuilder.IRON.lightened(0.28))
		"figurehead": # +Z is ahead
			var bow := ShipBuilder.deck_height(d) + ShipBuilder._sheer(1.0, L)
			ShipBuilder._cylinder(st, Vector3.ZERO, Vector3(0, bow * 0.33, L * 0.05), 0.05 + L * 0.004, 0.10 + L * 0.008, ShipBuilder.TRIM, 7)
		"lantern":
			var r := 0.13 + L * 0.0045
			ShipBuilder._cylinder(st, Vector3.ZERO, Vector3(0, r * 1.6, 0), 0.05, 0.05, ShipBuilder.IRON, 4)
			ShipBuilder._cylinder(st, Vector3(0, r * 1.6, 0), Vector3(0, r * 4.0, 0), r * 0.8, r, ShipBuilder.LAMP, 6)
			ShipBuilder._cylinder(st, Vector3(0, r * 4.0, 0), Vector3(0, r * 5.0, 0), r * 1.25, 0.03, ShipBuilder.TRIM, 6)
	st.generate_normals()
	return st.commit()
