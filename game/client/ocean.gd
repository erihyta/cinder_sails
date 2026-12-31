class_name Ocean
extends MeshInstance3D
## Draws the sea around the camera and answers "how high is the water here?".

const WAVES := [ # must match waves.gdshaderinc
	Vector4(0.80, 0.60, 74.0, 0.62), Vector4(0.98, 0.17, 47.0, 0.40), Vector4(0.45, 0.89, 31.0, 0.27),
	Vector4(0.99, -0.12, 19.0, 0.15), Vector4(0.20, 0.98, 13.0, 0.09)]
const LEVELS := 4

var time := 0.0
var sea_state := 1.0
var material := ShaderMaterial.new()
var _snap := 16.0
var _map: WorldMap
var _bed: ImageTexture

func setup(map: WorldMap, low_detail: bool) -> void:
	material.shader = preload("res://client/shaders/ocean.gdshader")
	material.set_shader_parameter("wave_tex", preload("res://client/textures/waves.png"))
	_map = map
	_bed = _seabed_texture(map)
	for m: ShaderMaterial in [material, Look.wake, Look.foam, Look.ripple]:
		share_seabed(m)
	var cell := 3.0 if low_detail else 2.0
	mesh = _build_clipmap(cell, 88 if low_detail else 128)
	_snap = cell * (1 << (LEVELS - 1))
	material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16.0

## Every material that includes waves.gdshaderinc needs this.
func share_seabed(m: ShaderMaterial) -> void:
	m.set_shader_parameter("seabed", _bed)
	m.set_shader_parameter("map_size", WorldMap.SIZE)

func advance(delta: float, around: Vector3) -> void:
	time += delta
	RenderingServer.global_shader_parameter_set("sea_time", time)
	RenderingServer.global_shader_parameter_set("sea_state", sea_state)
	# Moving by whole cells of the coarsest ring keeps every vertex on a fixed
	# world grid, so waves never shimmer as the camera travels.
	global_position = Vector3(snappedf(around.x, _snap), 0.0, snappedf(around.z, _snap))

func focus() -> Vector2:
	return Vector2(global_position.x, global_position.z)

## Height of the drawn surface above p; the same sum as sea_height() in the shader.
func height(p: Vector2) -> float:
	var scale_ := sea_state * lerpf(0.35, 1.0, smoothstep(0.0, -9.0, _map.height_at(p)))
	var q := p
	for pass_ in 2:
		var d := _wave(q)
		q = p - Vector2(d.x, d.z) * scale_
	return _wave(q).y * scale_

func _wave(p: Vector2) -> Vector3:
	var out := Vector3.ZERO
	var dist := p.distance_to(focus())
	for w: Vector4 in WAVES:
		var k := TAU / w.z
		var a := w.w * (1.0 - smoothstep(w.z * 6.0, w.z * 12.0, dist))
		var ph := k * (w.x * p.x + w.y * p.y) - sqrt(9.81 * k) * time * 0.8
		var c := cos(ph) * a * 0.85
		out += Vector3(w.x * c, sin(ph) * a, w.y * c)
	return out

## Square rings, each with cells twice the size of the one inside it. Where a ring
## meets finer cells its quads get the extra edge vertices, so there are no cracks.
func _build_clipmap(cell: float, n: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var idx := PackedInt32Array()
	var lookup := {}
	var vert := func(x: float, z: float) -> int:
		var key := Vector2i(roundi(x * 2.0), roundi(z * 2.0))
		if not lookup.has(key):
			lookup[key] = verts.size()
			verts.append(Vector3(x, 0.0, z))
		return lookup[key]
	for level in LEVELS:
		var c := cell * (1 << level)
		var half := n / 2
		var hole := n / 4 if level > 0 else 0
		for gz in range(-half, half):
			for gx in range(-half, half):
				if level > 0 and gx >= -hole and gx < hole and gz >= -hole and gz < hole:
					continue
				var x0 := gx * c
				var z0 := gz * c
				var x1 := x0 + c
				var z1 := z0 + c
				var in_x := gx >= -hole and gx < hole
				var in_z := gz >= -hole and gz < hole
				var north := level > 0 and in_x and gz == hole
				var south := level > 0 and in_x and gz == -hole - 1
				var west := level > 0 and in_z and gx == hole
				var east := level > 0 and in_z and gx == -hole - 1
				if not (north or south or west or east):
					var a: int = vert.call(x0, z0)
					var b: int = vert.call(x1, z0)
					var d: int = vert.call(x0, z1)
					var e: int = vert.call(x1, z1)
					idx.append_array([a, b, d, b, e, d])
					continue
				var rim: Array[int] = [vert.call(x0, z0)]
				if north: rim.append(vert.call(x0 + c * 0.5, z0))
				rim.append(vert.call(x1, z0))
				if east: rim.append(vert.call(x1, z0 + c * 0.5))
				rim.append(vert.call(x1, z1))
				if south: rim.append(vert.call(x0 + c * 0.5, z1))
				rim.append(vert.call(x0, z1))
				if west: rim.append(vert.call(x0, z0 + c * 0.5))
				var mid: int = vert.call(x0 + c * 0.5, z0 + c * 0.5)
				for i in rim.size():
					idx.append_array([mid, rim[i], rim[(i + 1) % rim.size()]])
	# Skirt out to the fog.
	var edge := cell * (1 << (LEVELS - 1)) * (n / 2)
	var far := 2600.0
	var base := verts.size()
	for v: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		verts.append(Vector3(v.x * edge, 0, v.y * edge))
		verts.append(Vector3(v.x * far, 0, v.y * far))
	for i in 4:
		var a := base + i * 2
		var b := base + ((i + 1) % 4) * 2
		idx.append_array([a + 1, b + 1, a, b + 1, b, a])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _seabed_texture(map: WorldMap) -> ImageTexture:
	var img := Image.create_from_data(WorldMap.N, WorldMap.N, false, Image.FORMAT_RF, map.heights.to_byte_array())
	img.convert(Image.FORMAT_RH) # half floats filter on every mobile GPU
	return ImageTexture.create_from_image(img)
