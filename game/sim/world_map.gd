class_name WorldMap
extends RefCounted
## Islands as one seabed heightfield. The sim uses it for grounding, the client
## uses the same grid for the terrain mesh and the shallow-water colours, so what
## you see is exactly what you hit.

const SIZE := 1600.0
const CELL := 4.0
const N := 401 ## samples per side
const SEA_FLOOR := -12.0
const GOODS := ["Sugar", "Timber", "Spice"]
const BASE_PRICE := { "Sugar": 20, "Timber": 34, "Spice": 62 }

var seed_value := 7
var heights := PackedFloat32Array()
var islands: Array[Dictionary] = [] ## {pos, radius, height}
var ports: Array[Dictionary] = [] ## {name, pos (dock, on water), land, dir, prices}

func _init(p_seed := 7) -> void:
	seed_value = p_seed
	heights.resize(N * N)
	heights.fill(SEA_FLOOR)
	_layout()
	for isl in islands:
		_raise(isl)
	_place_ports()

func _layout() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	# The first four carry ports; the player starts between them.
	for p: Array in [[-190, -120, 95], [250, -210, 110], [170, 260, 100], [-330, 270, 120], [560, 80, 125], [-60, -540, 115]]:
		islands.append({ pos = Vector2(p[0], p[1]), radius = float(p[2]), height = rng.randf_range(20, 34) })
	var tries := 0
	while islands.size() < 24 and tries < 900:
		tries += 1
		var r := rng.randf_range(26, 80)
		var p := Vector2(rng.randf_range(-690, 690), rng.randf_range(-690, 690))
		if p.length() < 130.0:
			continue
		var ok := true
		for o in islands:
			if p.distance_to(o.pos) < r + float(o.radius) + 55.0:
				ok = false
				break
		if ok:
			islands.append({ pos = p, radius = r, height = rng.randf_range(0.18, 0.32) * r })

func _raise(isl: Dictionary) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value + int(isl.pos.x) * 31 + int(isl.pos.y)
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.15 / float(isl.radius)
	noise.fractal_octaves = 4
	var r: float = isl.radius
	var reach := r * 1.6
	var lo := _to_grid(isl.pos - Vector2(reach, reach))
	var hi := _to_grid(isl.pos + Vector2(reach, reach))
	for gy in range(maxi(0, int(lo.y)), mini(N - 1, int(hi.y)) + 1):
		for gx in range(maxi(0, int(lo.x)), mini(N - 1, int(hi.x)) + 1):
			var p := Vector2(gx, gy) * CELL - Vector2(SIZE, SIZE) / 2.0
			var d := p.distance_to(isl.pos) / r
			if d > 1.6:
				continue
			var n := noise.get_noise_2dv(p)
			var shape := 1.0 - d + n * 0.55 # > 0 inside the coast
			var h: float
			if shape > 0.0:
				var ridge := pow(clampf((shape - 0.18) / 0.8, 0.0, 1.0), 1.5)
				h = minf(shape * 14.0, 2.2) + ridge * float(isl.height) * (0.75 + n)
			else:
				h = maxf(SEA_FLOOR, shape * 22.0)
			var i := gy * N + gx
			heights[i] = maxf(heights[i], h)

func _place_ports() -> void:
	var names := ["Port Amity", "Saltmarsh", "Copperhook", "Fort Reverie", "Highwater", "Gull's Rest"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 99
	for i in names.size():
		var isl := islands[i]
		# Dock on the shore that faces the middle of the map.
		var dir: Vector2 = -(isl.pos as Vector2).normalized()
		var p: Vector2 = isl.pos
		while height_at(p) > 0.3 or height_at(p + dir * 14.0) > -1.0:
			p += dir * 2.0
		var prices := {}
		for g: String in GOODS:
			prices[g] = int(BASE_PRICE[g] * rng.randf_range(0.65, 1.4))
		ports.append({ name = names[i], land = p, pos = p + dir * 26.0, dir = dir, prices = prices })

func _to_grid(p: Vector2) -> Vector2:
	return (p + Vector2(SIZE, SIZE) / 2.0) / CELL

func height_at(p: Vector2) -> float:
	var g := _to_grid(p)
	if g.x < 0.0 or g.y < 0.0 or g.x >= N - 1 or g.y >= N - 1:
		return SEA_FLOOR
	var x := int(g.x)
	var y := int(g.y)
	var fx := g.x - x
	var fy := g.y - y
	var i := y * N + x
	return lerpf(lerpf(heights[i], heights[i + 1], fx), lerpf(heights[i + N], heights[i + N + 1], fx), fy)

## Direction towards deeper water.
func downhill(p: Vector2) -> Vector2:
	var e := CELL
	var g := Vector2(height_at(p - Vector2(e, 0)) - height_at(p + Vector2(e, 0)), height_at(p - Vector2(0, e)) - height_at(p + Vector2(0, e)))
	return g.normalized()

func nearest_port(p: Vector2) -> Dictionary:
	var best := ports[0]
	for port in ports:
		if p.distance_squared_to(port.pos) < p.distance_squared_to(best.pos):
			best = port
	return best
