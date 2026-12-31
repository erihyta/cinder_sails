class_name SimWorld
extends RefCounted
## The whole game, in 2D, with no nodes, no physics server and no rendering.
## A client runs one in-process for single player; a dedicated server can run the
## same class headless and send snapshots. Visuals learn about one-off things
## through `events`, which the client drains after each step.

const TICK := 1.0 / 30.0
const HALF := WorldMap.SIZE / 2.0
const DAY := 780.0
const BALL_SPEED := 58.0
const BALL_ARC := 0.06 ## peak of the arc, as a share of the distance
const MORTAR_SPEED := 42.0
const TRAVERSE := 0.6 ## how far guns swing fore and aft of the beam, radians
const BATTERY := 0.62 ## length of the gun deck, as a share of the ship
const CREW := 0.12 ## how much faster or slower a gun may load each time
const SPREAD := 0.5 ## length of the line a broadside lands on, as a share of the gun deck
const SAFE_RADIUS := 85.0
const BACK_HULL := 1.0 / 3.0 ## of its hull a ship has when it is back from sinking
const DOCK_MEND := 0.01 ## of the hull a second, free, while lying in port
const BAR_CALM := 8.0 ## seconds without a hit before shield bars come back
const BAR_TIME := 6.0 ## seconds a bar takes, on both sides at once
const LOST_GOLD := 0.5 ## share of the gold aboard that goes down with the ship
const HARM_EVERY := 1.0 / 3.0 ## seconds
const PORT_REACH := 34.0 ## metres from the dock at which a ship can trade
const CELL := 32.0 ## size of the squares that sort ships for hit checks
const PIRATES := 11
const MERCHANTS := 7
const PATROLS := 3
const PATROL_NAME := "League patrol"
const FLAG_CALM := 5.0 ## seconds without a hit before the flag can change
const ABILITY_TIME := { press_sail = 6.0, rapid_fire = 8.0, repair_crew = 8.0, brace = 6.0, mortar = 0.0 }
const ABILITY_CD := { press_sail = 22.0, rapid_fire = 28.0, repair_crew = 40.0, brace = 26.0, mortar = 9.0 }

## What fits a slot. All but Ramming Speed are barrels, thrown in any direction. life = seconds a patch stays. power = damage in broadsides of
## the thrower (fire: a second, as a share of what the guns of one side can do; repair:
## share of the hull mended a second; ram: times the damage of an ordinary ram; whirl: strength of the stream). own = a throw without aim lands on the thrower.
const BARRELS: Array[Dictionary] = [
	{ id = "explosive", name = "Explosive", radius = 9.0, cd = 14.0, power = 1.5, life = 0.0, own = false },
	{ id = "fire", name = "Fire", radius = 11.0, cd = 18.0, power = 0.9, life = 8.0, own = false },
	{ id = "repair", name = "Repair", radius = 12.0, cd = 25.0, power = 0.04, life = 6.0, own = true },
	{ id = "fog", name = "Fog", radius = 22.0, cd = 25.0, power = 0.0, life = 10.0, own = true },
	{ id = "ram", name = "Ramming Speed", radius = 0.0, cd = 20.0, power = 2.0, life = 4.0, own = true },
	{ id = "whirl", name = "Whirlpool", radius = 20.0, cd = 30.0, power = 1.0, life = 7.0, own = false },
]
enum Barrel { EXPLOSIVE, FIRE, REPAIR, FOG, RAM, WHIRL }
const THROW_RANGE := 60.0
const THROW_MIN := 8.0
const THROW_SPEED := 45.0
const THROW_TIME := 0.5 ## seconds, the shortest flight
const SHOVE := 9.0 ## m/s an explosion gives a tier 1 ship at its middle
const BURN_AFTER := 3.0 ## seconds a ship burns on after leaving the fire
const DRIFT := 1.3 ## m/s fire and fog move downwind
const DASH_SPEED := 1.5 ## Ramming Speed: times the top speed
const DASH_WIND := 0.7 ## the least drive it gives, whatever the wind
const DASH_HELM := 0.4 ## share of the rudder that still answers
const SHIVER := 3.0 ## seconds of slow sailing after a miss
const RAM := 0.0006 ## damage = this * hull of the rammer * closing speed squared
const RAM_MOST := 0.6 ## one ram never takes more than this share of a hull
const RAM_BACK := 0.5 ## share of the damage the rammer takes (without a ram fitted)
const RAM_AGAIN := 2.0 ## seconds before the same two ships can ram again
const LINE_GAP := 12.0 ## Fire chain: metres between its three patches
const LINE_RADIUS := 7.0
const FOLLOW := 16.0 ## m/s, how fast fog keeps up with a Fog bell
const SEE_CLOSE := 15.0 ## metres of water between two ships at which fog no longer hides them

var map: WorldMap
var rng := RandomNumberGenerator.new()
var trade_rng := RandomNumberGenerator.new() ## for prices and contracts, so they do not change how fights go
var news := {} ## the last shortage: {port, good}
var last_contract := 0
var time := 0.0
var wind_to := 0.6 ## direction the wind blows towards
var wind_strength := 1.0
var hour := 9.0 ## time of day; a full day lasts DAY seconds, nights run twice as fast
var storm := 0.0 ## 0 fair .. 1 full storm
var ships := {} ## id -> ShipState
var shots: Array[Dictionary] = []
var crates: Array[Dictionary] = []
var harm := {} ## hull lost since it was last told: Vector2i(ship, by) -> (hull, stopped by the bars)
var ghost_done := false ## the ghost ship has shown itself tonight
var bottles: Array[Dictionary] = [] ## see Salvage, as are the wrecks
var wrecks: Array[Dictionary] = []
var zones: Array[Dictionary] = [] ## patches on the water: {id, kind, owner, pirate, pos, prev, radius, left, power}
var events: Array[Dictionary] = []
var _bumps := {} ## pair of ship ids -> time until which they cannot ram again
var _queue: Array[Dictionary] = [] ## guns of a rolling broadside still to go off
var _next_id := 1

func _init(p_seed := 7) -> void:
	map = WorldMap.new(p_seed)
	rng.seed = p_seed
	trade_rng.seed = p_seed + 99
	for port in map.ports:
		Contracts.fill(self, port)
	Salvage.stock(self)

func add_ship(ship_id: String, faction: ShipState.Faction, pos: Vector2, heading := 0.0, ai := true) -> ShipState:
	var s := ShipState.new()
	s.id = _next_id
	_next_id += 1
	s.setup(ship_id)
	s.faction = faction
	s.pos = pos
	s.prev_pos = pos
	s.heading = heading
	s.prev_heading = heading
	s.ai = ai
	if ai:
		s.slots = 0 # _spawn_npc hands out barrels
	ships[s.id] = s
	events.append({ type = "spawn", ship = s.id })
	return s

func populate() -> void:
	for i in PIRATES:
		_spawn_npc(ShipState.Faction.PIRATE)
	for i in MERCHANTS:
		_spawn_npc(ShipState.Faction.MERCHANT)
	for i in PATROLS:
		_spawn_npc(ShipState.Faction.PATROL)

func _spawn_npc(faction: ShipState.Faction) -> void:
	for i in 60:
		var p := Vector2(rng.randf_range(-680, 680), rng.randf_range(-680, 680))
		if map.height_at(p) > -9.0:
			continue
		var clear := true
		for s: ShipState in ships.values():
			if s.pos.distance_to(p) < (220.0 if s.faction == ShipState.Faction.PLAYER else 60.0):
				clear = false
		if faction == ShipState.Faction.PIRATE and p.distance_to(map.nearest_port(p).pos) < SAFE_RADIUS * 1.6:
			clear = false
		if not clear:
			continue
		# Waters get rougher away from the middle of the map.
		var danger := clampf(p.length() / 620.0 + rng.randf_range(-0.25, 0.2), 0.0, 1.0)
		var tier := 1 if danger < 0.5 else (2 if danger < 0.88 else 3)
		if faction == ShipState.Faction.PATROL:
			tier = maxi(tier, 2)
		var s := add_ship(pick_ship(tier, faction == ShipState.Faction.MERCHANT, rng), faction, p, rng.randf() * TAU)
		s.ai_side = 1.0 if rng.randf() < 0.5 else -1.0
		if faction == ShipState.Faction.PATROL:
			s.captain = PATROL_NAME
		if faction == ShipState.Faction.MERCHANT:
			carry(s, 0, Barrel.FOG)
			s.slots = 1
		elif tier > 1 and rng.randf() < 0.6:
			carry(s, 0, [Barrel.EXPLOSIVE, Barrel.FIRE, Barrel.REPAIR, Barrel.RAM, Barrel.WHIRL][rng.randi_range(0, 4)])
			s.slots = 1
		return

## A ship of this tier for the computer to sail.
func pick_ship(tier: int, trader: bool, dice := trade_rng) -> String:
	var pick: Array[Dictionary] = ShipCatalog.playable().filter(func(d: Dictionary) -> bool:
		return int(d.tier) == tier and (d.cls == "trader") == trader)
	return pick[dice.randi_range(0, pick.size() - 1)].id if not pick.is_empty() else ("harvest" if trader else "valiant")

## Nobody is attacked near a port, but a League port shelters no raider.
func in_safe_water(s: ShipState) -> bool:
	if s.faction == ShipState.Faction.PLAYER and (s.black or s.outlaw()) and Towns.side(map.nearest_port(s.pos)) == Towns.LEAGUE:
		return false
	return s.pos.distance_to(map.nearest_port(s.pos).pos) < SAFE_RADIUS and s.since_hit > 4.0

func step() -> void:
	var dt := TICK
	time += dt
	wind_to = 0.6 + sin(time * 0.011) * 1.1 + sin(time * 0.037 + 1.3) * 0.3
	hour = fposmod(hour + dt * 24.0 / DAY * (2.0 if hour > 20.0 or hour < 5.0 else 0.85), 24.0)
	storm = smoothstep(0.55, 0.92, 0.5 + 0.5 * sin(time * 0.0105 - 1.9))
	wind_strength = 1.0 + sin(time * 0.05) * 0.15 + sin(time * 0.31) * 0.05 + storm * 0.35
	for s: ShipState in ships.values():
		s.prev_pos = s.pos
		s.prev_heading = s.heading
		if not s.alive:
			s.dead_time += dt
			s.vel *= 0.96
			s.pos += s.vel * dt
			continue
		if s.ai:
			ShipAI.think(s, self, dt)
		_move(s, dt)
		_timers(s, dt)
		_guns(s)
	_collide_ships()
	_fire_queue(dt)
	_move_shots(dt)
	_zones(dt)
	_crates(dt)
	_trade_winds()
	Contracts.step(self, dt)
	Salvage.step(self, dt)
	if int(time / HARM_EVERY) != int((time - dt) / HARM_EVERY):
		_tell_harm()
	_cleanup()

# --- Movement ---------------------------------------------------------------

## What the ship would reach on this heading. At Ramming Speed all sail is set.
func top_speed(s: ShipState, dashing: bool) -> float:
	var d := s.def
	var off := Sailing.off_wind_degrees(s.heading, wind_to)
	var eff := Sailing.efficiency(off, Sailing.square_share(d.rig))
	eff *= 1.0 + float(d.downwind) * smoothstep(100.0, 130.0, off) + float(d.upwind) * (1.0 - smoothstep(60.0, 85.0, off))
	if dashing:
		eff = maxf(eff, DASH_WIND) * DASH_SPEED
	var load_factor := 1.0 - 0.12 * float(s.cargo_used()) / maxf(1.0, d.cargo)
	var top: float = float(d.speed) * eff * Sailing.SAIL_POWER[3 if dashing else clampi(s.in_sail, 0, 3)] * lerpf(1.0, wind_strength, 0.6) * lerpf(0.45, 1.0, s.sail_hp) * load_factor
	if s.ability_time > 0.0 and d.ability == "press_sail":
		top *= 1.45
	return top * (0.5 if s.shiver > 0.0 else 1.0)

func _move(s: ShipState, dt: float) -> void:
	var d := s.def
	var dashing := s.dash > 0.0
	var sail := 3 if dashing else clampi(s.in_sail, 0, 3)
	var top := top_speed(s, dashing)
	if sail == 0 and s.in_reverse:
		top = -1.8
	var small := (ShipCatalog.MAX_TIER - float(d.tier)) / 6.0 # 1 for tier 1, 0 for tier 7
	var accel := lerpf(1.6, 3.6, small)
	if top < s.speed:
		accel *= 0.75
	elif dashing:
		accel *= 2.5
	s.speed = move_toward(s.speed, top, accel * dt)
	s.rudder = move_toward(s.rudder, clampf(s.in_rudder, -1.0, 1.0) * (DASH_HELM if dashing else 1.0), lerpf(1.6, 3.2, small) * dt)
	# Ships need way on to answer the helm, and turn a little tighter under less sail.
	var way := 0.32 + 0.68 * clampf(absf(s.speed) / (float(d.speed) * 0.5), 0.0, 1.0)
	var turn := deg_to_rad(float(d.turn)) * way * (0.82 if sail == 3 else 1.0)
	var hooked := s.in_anchor and float(d.anchor) > 0.0 and s.speed > 2.0 and absf(s.rudder) > 0.2 and not dashing
	if hooked:
		turn *= 1.0 + float(d.anchor)
		s.speed *= 1.0 - 0.55 * dt
		if not s.anchored:
			events.append({ type = "anchor", ship = s.id })
	s.anchored = hooked
	s.heading = wrapf(s.heading + (s.rudder * turn + s.spin) * dt, -PI, PI)
	s.spin *= exp(-2.0 * dt)
	s.speed *= 1.0 - 0.22 * absf(s.rudder) * dt
	# Momentum: forward follows sail power, sideways slip bleeds off slowly.
	var side := s.starboard()
	var slip := s.vel.dot(side) * exp(-1.9 * dt)
	s.vel = s.forward() * s.speed + side * slip
	s.pos += s.vel * dt
	# Edge of the map: a current that carries you back.
	for axis in 2:
		var over := absf(s.pos[axis]) - (HALF - 60.0)
		if over > 0.0:
			s.pos[axis] -= signf(s.pos[axis]) * minf(over, 30.0) * 0.6 * dt
			s.pos[axis] = clampf(s.pos[axis], -HALF + 5.0, HALF - 5.0)
	_ground(s, dt)

func _ground(s: ShipState, dt: float) -> void:
	s.ground_cd = maxf(0.0, s.ground_cd - dt)
	var draft: float = 0.7 + float(s.def.length) * 0.03
	var half: float = float(s.def.length) * 0.45
	for along: float in [half, 0.0, -half]:
		var p := s.pos + s.forward() * along
		var depth := map.height_at(p) + draft
		if depth > 0.0:
			s.pos += map.downhill(p) * minf(depth * 4.0 + 2.0, 14.0) * dt
			if absf(s.speed) > 3.0 and s.ground_cd <= 0.0:
				s.ground_cd = 1.5
				_damage(s, absf(s.speed) * 4.0, 0.0, 0)
				events.append({ type = "ground", ship = s.id, pos = p })
			s.speed = move_toward(s.speed, 0.0, 20.0 * dt)

func _collide_ships() -> void:
	var list: Array = ships.values()
	for i in list.size():
		var a: ShipState = list[i]
		if not a.alive:
			continue
		for j in range(i + 1, list.size()):
			var b: ShipState = list[j]
			if not b.alive:
				continue
			var reach: float = (float(a.def.length) + float(b.def.length)) * 0.5
			if a.pos.distance_squared_to(b.pos) > reach * reach:
				continue
			var ha: Vector2 = a.forward() * float(a.def.length) * 0.38
			var hb: Vector2 = b.forward() * float(b.def.length) * 0.38
			var c := Geometry2D.get_closest_points_between_segments(a.pos - ha, a.pos + ha, b.pos - hb, b.pos + hb)
			var gap := c[0].distance_to(c[1])
			var min_gap: float = (float(a.def.beam) + float(b.def.beam)) * 0.5
			if gap >= min_gap:
				continue
			var n := (c[1] - c[0]) / gap if gap > 0.01 else (b.pos - a.pos).normalized()
			var ma: float = a.def.hp
			var mb: float = b.def.hp
			var push := (min_gap - gap) * 0.5
			a.pos -= n * push * mb / (ma + mb) * 2.0
			b.pos += n * push * ma / (ma + mb) * 2.0
			var closing := (a.vel - b.vel).dot(n)
			var pair := Vector2i(a.id, b.id)
			if closing > 2.5 and float(_bumps.get(pair, 0.0)) <= time:
				_bumps[pair] = time + RAM_AGAIN
				_bump(a, b, c[0], c[1], n, closing)
	if _bumps.size() > 64:
		for pair: Vector2i in _bumps.keys():
			if float(_bumps[pair]) <= time:
				_bumps.erase(pair)

## How well a ship strikes another with its bow, 0 not at all .. 1 squarely into the side.
## `at` = where it is touched, `n` = direction towards the other.
func ram_square(s: ShipState, o: ShipState, at: Vector2, n: Vector2) -> float:
	if (at - s.pos).dot(s.forward()) < float(s.def.length) * 0.28 or s.vel.dot(n) < 2.0:
		return 0.0
	return smoothstep(0.45, 0.92, s.forward().dot(n)) * lerpf(0.6, 1.0, absf(o.starboard().dot(n)))

## Two hulls meet. Only a bow does harm; bow to bow both do. Friends just bump.
func _bump(a: ShipState, b: ShipState, at_a: Vector2, at_b: Vector2, n: Vector2, closing: float) -> void:
	var foes := a.hostile_to(b)
	var qa := ram_square(a, b, at_a, n) if foes else 0.0
	var qb := ram_square(b, a, at_b, -n) if foes else 0.0
	var ha := RAM * float(a.def.hp) * closing * closing * qa * (1.0 + float(a.def.ram))
	var hb := RAM * float(b.def.hp) * closing * closing * qb * (1.0 + float(b.def.ram))
	var dash_a := float(BARRELS[Barrel.RAM].power) if a.dash > 0.0 else 1.0
	var dash_b := float(BARRELS[Barrel.RAM].power) if b.dash > 0.0 else 1.0
	a.speed *= lerpf(0.75, 0.3, qa)
	b.speed *= lerpf(0.75, 0.3, qb)
	if qa > 0.0: a.dash = 0.0 # it struck home, so no shivering sails
	if qb > 0.0: b.dash = 0.0
	if qa > 0.0: _knock(a, b, at_b, n, closing * qa)
	if qb > 0.0: _knock(b, a, at_a, -n, closing * qb)
	var to_b := minf(ha * dash_a + hb * float(b.def.ram_back), float(b.def.hp) * RAM_MOST)
	var to_a := minf(hb * dash_b + ha * float(a.def.ram_back), float(a.def.hp) * RAM_MOST)
	var was_a := a.hp
	var was_b := b.hp
	if to_b > 0.0: _damage(b, to_b, 0.06 * qa, a.id, false, a.pos)
	if to_a > 0.0: _damage(a, to_a, 0.06 * qb, b.id, false, b.pos)
	if qa + qb > 0.0:
		events.append({ type = "ram", pos = (at_a + at_b) * 0.5, ship = a.id if qa >= qb else b.id, other = b.id if qa >= qb else a.id, damage = was_b - b.hp if qa >= qb else was_a - a.hp })
	else:
		events.append({ type = "bump", pos = (at_a + at_b) * 0.5 })

## A ram shoves the other ship along and swings it round the point that was struck.
func _knock(by: ShipState, s: ShipState, at: Vector2, n: Vector2, force: float) -> void:
	var weight := minf(1.5, float(by.def.hp) / float(s.def.hp))
	var push := n * force * 0.7 * weight
	s.vel += push
	s.speed = s.speed * 0.6 + push.dot(s.forward())
	var lever := (at - s.pos).cross(n) / (float(s.def.length) * 0.5)
	s.spin = clampf(lever * force * 0.12 * weight, -1.4, 1.4)

# --- Guns -------------------------------------------------------------------

func _timers(s: ShipState, dt: float) -> void:
	var rapid := 2.0 if s.ability_time > 0.0 and s.def.ability == "rapid_fire" else 1.0
	s.gun_clock += dt * rapid
	s.ability_cd = maxf(0.0, s.ability_cd - dt)
	s.since_hit += dt
	if s.in_black != s.black and s.since_hit > FLAG_CALM:
		s.black = s.in_black
		events.append({ type = "flag", ship = s.id })
	for i in BARRELS.size():
		s.barrel_cd[i] = maxf(0.0, s.barrel_cd[i] - dt)
	if s.in_barrel >= 0 and s.carries(s.in_barrel) and s.barrel_cd[s.in_barrel] <= 0.0:
		_throw(s, s.in_barrel)
	if s.dash > 0.0:
		s.dash -= dt
		if s.dash <= 0.0: # nobody was hit
			s.dash = 0.0
			s.shiver = SHIVER
			events.append({ type = "shiver", ship = s.id })
	else:
		s.shiver = maxf(0.0, s.shiver - dt)
	if s.ability_time > 0.0:
		s.ability_time = maxf(0.0, s.ability_time - dt)
		if s.def.ability == "repair_crew":
			s.hp = minf(s.def.hp, s.hp + float(s.def.hp) * 0.25 / 8.0 * dt)
	s.hp = minf(s.def.hp, s.hp + float(s.def.hp) * float(s.def.mend) / 60.0 * dt)
	if s.def.bars > 0 and s.since_hit > BAR_CALM:
		for i in 2:
			s.shield[i] = minf(s.full_shield(), s.shield[i] + float(s.def.bar) * float(s.def.knit) / BAR_TIME * dt)
	if not s.ai and s.since_hit > BAR_CALM and s.hp < float(s.def.hp) and s.vel.length() < 2.0 and not port_in_reach(s).is_empty():
		s.hp = minf(s.def.hp, s.hp + float(s.def.hp) * DOCK_MEND * dt)
	if s.since_hit > 8.0 and not s.stricken:
		s.sail_hp = minf(1.0, s.sail_hp + 0.03 * dt)
		s.hp = minf(s.def.hp, s.hp + float(s.def.hp) * 0.004 * float(s.def.tend) * dt)
	if s.in_ability and s.ability_cd <= 0.0:
		if s.def.ability == "mortar":
			_fire_mortar(s)
		else:
			s.ability_time = ABILITY_TIME[s.def.ability]
			s.ability_cd = ABILITY_CD[s.def.ability] * float(s.def.haste)
			events.append({ type = "ability", ship = s.id, ability = s.def.ability })

## Firing is per gun: while a side's fire input is on, every gun that is loaded and
## bears goes off, the rest wait. One tick of input is a broadside, holding it is fire
## at will. With `in_guns_free` a side fires at will whenever it has a target, so a
## player's client sends nothing at all for the ordinary guns.
func _guns(s: ShipState) -> void:
	if s.in_guns_free:
		for side: float in [-1.0, 1.0]:
			if s.loaded(side) > 0:
				var t := auto_target(s, side)
				if t != null:
					_fire_side(s, side, auto_aim(s, t), t.id)
		return
	if s.in_fire_port:
		_fire_input(s, -1.0)
	if s.in_fire_starboard:
		_fire_input(s, 1.0)

func _fire_input(s: ShipState, side: float) -> void:
	if s.loaded(side) == 0:
		return
	var aim := s.in_aim
	var target := 0
	if aim == Vector2.INF:
		var t := auto_target(s, side)
		aim = s.pos + s.starboard() * side * float(s.def.range) * 0.8 # nobody there: straight abeam
		if t != null:
			target = t.id
			aim = auto_aim(s, t)
	_fire_side(s, side, aim, target)

func _fire_side(s: ShipState, side: float, aim: Vector2, target: int) -> void:
	var ready: Array = s.ready_at[int(side > 0.0)]
	var n := ready.size()
	var wait := 0.0
	for i in n:
		if float(ready[i]) > s.gun_clock or not gun_bears(s, side, gun_place(s, i), aim):
			continue
		var t := wait + rng.randf() * 0.03
		wait += minf(0.07, 0.8 / n) # guns that go together roll along the side
		# No two crews load alike, so fire at will soon turns from volleys into steady fire.
		ready[i] = s.gun_clock + t + float(s.def.reload) * rng.randf_range(1.0 - CREW, 1.0 + CREW)
		_queue.append({ t = t, ship = s.id, side = side, gun = i, along = gun_place(s, i), aim = aim, target = target, ammo = s.in_ammo })

## Where a gun stands along its side, -0.5 stern .. 0.5 bow.
func gun_place(s: ShipState, gun: int) -> float:
	return (gun + 0.5) / float(s.def.guns) - 0.5

## The enemy this side would shoot at by itself: the one the captain picked
## if it is in range, arc and sight, otherwise the nearest that is.
func auto_target(s: ShipState, side: float) -> ShipState:
	var beam := s.starboard() * side
	var best := float(s.def.range)
	var found: ShipState = null
	for o: ShipState in ships.values():
		if o.alive and s.hostile_to(o):
			var to := o.pos - s.pos
			var dist := to.length()
			if dist > float(s.def.range) or absf(beam.angle_to(to)) >= float(s.def.traverse) or not can_see(s, o):
				continue
			if o.id == s.in_target:
				return o
			if dist < best:
				best = dist
				found = o
	return found

## Gunners lead a moving target. How well a shot goes is up to range and to the captain,
## who chooses when and from where the guns bear.
func auto_aim(s: ShipState, t: ShipState) -> Vector2:
	var drift := s.vel * 0.3 if s.ai else Vector2.ZERO # AI gunners misjudge it a little
	return t.pos + (t.vel - drift) * (t.pos.distance_to(s.pos) / BALL_SPEED)

## How one gun lies on an aim point: x = angle off the beam, y = distance. Each gun
## aims for itself. They close in on the point only part way, so a broadside lands as
## a short line and not all on one plank.
func _lay(s: ShipState, side: float, along: float, aim: Vector2) -> Vector2:
	var to := aim + s.forward() * along * float(s.def.length) * BATTERY * SPREAD - _muzzle(s, side, along)
	return Vector2((s.starboard() * side).angle_to(to), clampf(to.length(), 14.0, s.def.range))

## Whether this gun can swing far enough to fire at this point.
func gun_bears(s: ShipState, side: float, along: float, aim: Vector2) -> bool:
	return absf(_lay(s, side, along, aim).x) <= float(s.def.traverse)

func _muzzle(s: ShipState, side: float, along: float) -> Vector2:
	return s.pos + s.forward() * along * float(s.def.length) * BATTERY + s.starboard() * side * float(s.def.beam) * 0.5

func _muzzle_height(s: ShipState) -> float:
	return 1.4 + float(s.def.length) * 0.05

func _fire_queue(dt: float) -> void:
	for i in range(_queue.size() - 1, -1, -1):
		var q := _queue[i]
		q.t -= dt
		if q.t > 0.0:
			continue
		_queue.remove_at(i)
		var s: ShipState = ships.get(q.ship)
		if s == null or not s.alive:
			continue
		var beam: Vector2 = s.starboard() * float(q.side)
		var from := _muzzle(s, q.side, q.along)
		var target: ShipState = ships.get(q.target)
		if target != null and target.alive and not s.ai and can_see(s, target):
			q.aim = auto_aim(s, target) # each gun of the roll is laid as it fires
		elif target == null and s.in_aim != Vector2.INF and (s.in_fire_starboard if q.side > 0.0 else s.in_fire_port):
			q.aim = s.in_aim # fire at will follows the cursor
		var lay := _lay(s, q.side, q.along, q.aim)
		var dir := beam.rotated(clampf(lay.x, -float(s.def.traverse), float(s.def.traverse)) + rng.randfn(0.0, 0.022))
		var dist := clampf(lay.y * rng.randf_range(0.94, 1.06), 14.0, s.def.range)
		var height := _muzzle_height(s)
		_shoot(s, from, dir, dist, BALL_SPEED, height, dist * BALL_ARC, s.def.ball, 0.0, int(q.ammo))
		events.append({ type = "cannon", ship = s.id, side = int(q.side > 0.0), gun = q.gun, pos = from, dir = dir, height = height })

func _fire_mortar(s: ShipState) -> void:
	var m: Dictionary = s.def.mortar
	var at := mortar_landing(s, s.in_aim)
	if at == Vector2.INF:
		return
	var to := at - s.pos
	var dist := to.length()
	s.ability_cd = float(m.reload) * float(s.def.haste)
	_shoot(s, s.pos, to.normalized(), dist, MORTAR_SPEED, 3.0, dist * 0.42, m.damage, m.radius, ShipState.Ammo.ROUND)
	events.append({ type = "mortar", ship = s.id, pos = s.pos, target = at, time = dist / MORTAR_SPEED, radius = m.radius })

## Where the mortar shell comes down for this aim (INF = lead the nearest enemy).
## INF when there is nothing to shoot at.
func mortar_landing(s: ShipState, aim: Vector2) -> Vector2:
	var m: Dictionary = s.def.mortar
	if aim == Vector2.INF:
		var t := nearest_enemy(s, m.range)
		if t == null:
			return Vector2.INF
		aim = t.pos + t.vel * (t.pos.distance_to(s.pos) / MORTAR_SPEED)
	return _within(s, aim, m.min_range, m.range)

func _within(s: ShipState, aim: Vector2, near: float, far: float) -> Vector2:
	var to := aim - s.pos
	var dir := to.normalized() if to.length() > 0.1 else s.forward()
	return s.pos + dir * clampf(to.length(), near, far)

## Siege crews throw as far as their mortar reaches.
func throw_range(s: ShipState) -> float:
	return s.def.mortar.range if s.def.ability == "mortar" else THROW_RANGE

func throw_time(dist: float) -> float:
	return maxf(dist / THROW_SPEED, THROW_TIME)

## Where a barrel comes down for this aim. INF asks the crew: repairs and fog go just
## ahead of the own bow (or to the ship a contract is about), the others lead the picked ship, or else the nearest enemy.
## INF back when there is nobody in reach.
func throw_landing(s: ShipState, kind: int, aim: Vector2) -> Vector2:
	var far := throw_range(s)
	if kind == Barrel.REPAIR and aim == Vector2.INF and s.contract.get("kind") == "help":
		var hurt: ShipState = ships.get(s.contract.ship)
		if hurt != null and hurt.pos.distance_to(s.pos) < far:
			return hurt.pos
	if BARRELS[kind].own:
		return _within(s, s.pos + s.vel * 1.2 if aim == Vector2.INF else aim, 1.0, far)
	if aim == Vector2.INF:
		var t: ShipState = ships.get(s.in_target)
		if t == null or not t.alive or t.pos.distance_to(s.pos) > far or not can_see(s, t):
			t = nearest_enemy(s, far)
		if t == null:
			return Vector2.INF
		aim = t.pos + t.vel * throw_time(t.pos.distance_to(s.pos))
	return _within(s, aim, THROW_MIN, far)

## About how far Ramming Speed carries the ship if it holds its course.
func dash_reach(s: ShipState) -> float:
	return top_speed(s, true) * float(BARRELS[Barrel.RAM].life) * 0.85

func _throw(s: ShipState, kind: int) -> void:
	if kind == Barrel.RAM:
		s.dash = BARRELS[kind].life
		s.shiver = 0.0
		s.barrel_cd[kind] = float(BARRELS[kind].cd) * float(s.def.haste)
		events.append({ type = "dash", ship = s.id })
		return
	var at := throw_landing(s, kind, s.in_throw)
	if at == Vector2.INF:
		return
	var b := BARRELS[kind]
	var broadside: float = float(s.def.ball) * int(s.def.guns)
	var power: float = b.power
	match kind:
		Barrel.EXPLOSIVE: power *= broadside
		Barrel.FIRE: power *= broadside / float(s.def.reload)
	var dist := at.distance_to(s.pos)
	var flight := throw_time(dist)
	s.barrel_cd[kind] = float(b.cd) * float(s.def.haste)
	_shoot(s, s.pos, (at - s.pos).normalized(), dist, dist / flight, 3.0, maxf(dist * 0.32, 4.0), power, b.radius, ShipState.Ammo.ROUND)
	shots[-1].barrel = kind
	events.append({ type = "throw", ship = s.id, pos = s.pos, target = at, time = flight, radius = b.radius, barrel = kind })

func nearest_enemy(s: ShipState, within: float) -> ShipState:
	var best: ShipState = null
	for o: ShipState in ships.values():
		if o.alive and s.hostile_to(o):
			var d := o.pos.distance_to(s.pos)
			if d < within and can_see(s, o):
				within = d
				best = o
	return best

func _shoot(s: ShipState, from: Vector2, dir: Vector2, dist: float, speed: float, h0: float, arc: float, dmg: float, radius: float, ammo: int) -> void:
	shots.append({ id = _next_id, owner = s.id, from = from, pos = from, prev = from, dir = dir, dist = dist, speed = speed, h0 = h0, arc = arc, h = h0, prev_h = h0, t = 0.0, dmg = dmg, radius = radius, ammo = ammo, barrel = -1 })
	_next_id += 1

## Living ships by map square. A ship is listed in every square it touches, so a ball
## only has to look at the ships in its own.
func _ship_grid() -> Dictionary:
	var grid := {}
	for s: ShipState in ships.values():
		if not s.alive:
			continue
		var half := Vector2.ONE * float(s.def.length) * 0.5
		var a := Vector2i(((s.pos - half) / CELL).floor())
		var b := Vector2i(((s.pos + half) / CELL).floor())
		for x in range(a.x, b.x + 1):
			for y in range(a.y, b.y + 1):
				var key := Vector2i(x, y)
				if grid.has(key):
					grid[key].append(s)
				else:
					var list: Array[ShipState] = [s]
					grid[key] = list
	return grid

func _move_shots(dt: float) -> void:
	if shots.is_empty():
		return
	var grid := _ship_grid()
	var nobody: Array[ShipState] = []
	for i in range(shots.size() - 1, -1, -1):
		var b := shots[i]
		b.t += dt * b.speed / b.dist
		b.prev = b.pos
		b.prev_h = b.h
		b.pos = b.from + b.dir * b.dist * b.t
		b.h = b.h0 * (1.0 - b.t) + 4.0 * b.arc * b.t * (1.0 - b.t)
		var gone := false
		if b.radius > 0.0:
			if b.t >= 1.0:
				if b.barrel >= 0 and float(BARRELS[b.barrel].life) > 0.0:
					_light(b)
				else:
					_blast(b)
				gone = true
		else:
			var near: Array[ShipState] = grid.get(Vector2i(((b.pos as Vector2) / CELL).floor()), nobody)
			var hit: ShipState = null
			if not near.is_empty():
				hit = _ball_hit(b.pos, b.h, ships.get(b.owner), near)
			if hit != null:
				var chain: bool = b.ammo == ShipState.Ammo.CHAIN
				_damage(hit, float(b.dmg) * (0.3 if chain else 1.0), 0.028 * 1600.0 / float(hit.def.hp) if chain else 0.004, b.owner, false, (b.pos as Vector2) - (b.dir as Vector2) * 10.0)
				events.append({ type = "hit", pos = b.pos, height = b.h, dir = b.dir, ship = hit.id, by = b.owner })
				gone = true
			elif b.t >= 1.0 or map.height_at(b.pos) > b.h:
				events.append({ type = "splash" if map.height_at(b.pos) < 0.0 else "dust", pos = b.pos, size = 1.0 })
				gone = true
		if gone:
			shots.remove_at(i)

func _ball_hit(at: Vector2, h: float, shooter: ShipState, near: Array[ShipState]) -> ShipState:
	for s in near:
		if not s.alive or s == shooter:
			continue
		var rel := at - s.pos
		var half: float = float(s.def.length) * 0.5
		if rel.length_squared() > half * half or h > 2.4 + float(s.def.length) * 0.09:
			continue
		if shooter != null and not shooter.hostile_to(s):
			continue # no friendly fire
		if absf(rel.dot(s.starboard())) < float(s.def.beam) * 0.5 + 0.6:
			return s
	return null

func _blast(b: Dictionary) -> void:
	events.append({ type = "blast", pos = b.pos, radius = b.radius, water = map.height_at(b.pos) < 0.0 })
	for z in zones: # an explosion blows fog away
		if z.kind == "fog" and (z.pos as Vector2).distance_to(b.pos) < float(z.radius) + float(b.radius):
			z.left = minf(z.left, 0.8)
	var shooter: ShipState = ships.get(b.owner)
	for s: ShipState in ships.values():
		if not s.alive or shooter == null or not shooter.hostile_to(s):
			continue
		var d := maxf(0.0, s.pos.distance_to(b.pos) - float(s.def.beam) * 0.5)
		if d < b.radius:
			_damage(s, float(b.dmg) * lerpf(1.0, 0.4, d / b.radius), 0.08, b.owner, false, b.pos)
			if b.barrel >= 0:
				_shove(s, b.pos, 1.0 - 0.6 * d / b.radius)

## Pushes a ship away from a point. Big hulls hardly notice.
func _shove(s: ShipState, from: Vector2, how: float) -> void:
	var push := (s.pos - from).normalized() * SHOVE * how * minf(1.0, 700.0 / float(s.def.hp))
	s.vel += push
	s.speed += push.dot(s.forward())

# --- Patches on the water ---------------------------------------------------

func _light(b: Dictionary) -> void:
	var kind: String = BARRELS[b.barrel].id
	events.append({ type = "light", kind = kind, pos = b.pos })
	var thrower: ShipState = ships.get(b.owner)
	if thrower == null:
		return
	var life := float(BARRELS[b.barrel].life) * (1.0 + float(thrower.def.brew))
	var follow: int = thrower.id if kind == "fog" and thrower.def.fog_follows > 0.0 else 0
	var line: bool = kind == "fire" and thrower.def.fire_line > 0.0
	for along: float in ([-LINE_GAP, 0.0, LINE_GAP] if line else [0.0]):
		var at: Vector2 = b.pos + (b.dir as Vector2).orthogonal() * along
		if map.height_at(at) >= 0.0:
			continue
		zones.append({ id = _next_id, kind = kind, follow = follow, owner = b.owner, pirate = thrower.faction == ShipState.Faction.PIRATE, pos = at, prev = at, radius = LINE_RADIUS if line else float(b.radius), left = life, power = b.dmg, age = 0.0 })
		_next_id += 1

## Whether any part of the hull is in the patch.
func _touches(s: ShipState, z: Dictionary) -> bool:
	if s.pos.distance_to(z.pos) > float(z.radius) + float(s.def.length):
		return false
	var half: Vector2 = s.forward() * float(s.def.length) * 0.45
	var near := Geometry2D.get_closest_point_to_segment(z.pos, s.pos - half, s.pos + half)
	return near.distance_to(z.pos) < float(z.radius) + float(s.def.beam) * 0.4

## Patches act on each other: repair puts fire out, fire burns fog off, a storm thins fog.
## (Explosions blow fog away in _blast.) Nothing else.
func _mix_zones(dt: float) -> void:
	for z in zones:
		if z.kind == "fog":
			z.left -= storm * dt
		for o in zones:
			var melts: bool = z.kind == "fire" and o.kind == "repair" or z.kind == "fog" and o.kind == "fire"
			if melts and (z.pos as Vector2).distance_to(o.pos) < float(z.radius) + float(o.radius):
				z.left -= 4.0 * dt

func _zones(dt: float) -> void:
	_mix_zones(dt)
	for i in range(zones.size() - 1, -1, -1):
		var z := zones[i]
		z.left -= dt
		z.age = float(z.get("age", 9.0)) + dt
		z.prev = z.pos
		var leader: ShipState = ships.get(z.get("follow", 0))
		if leader != null and leader.alive:
			z.pos = (z.pos as Vector2).move_toward(leader.pos, FOLLOW * dt)
		elif z.kind == "fire" or z.kind == "fog":
			z.pos += Vector2.from_angle(wind_to) * wind_strength * DRIFT * dt
		if z.kind != "whirl" and leader == null:
			z.pos += Wonders.current(self, z.pos) * dt
		if z.left <= 0.0 or z.kind == "fire" and map.height_at(z.pos) > 0.0:
			zones.remove_at(i)
	for s: ShipState in ships.values():
		s.mending = false
		if not s.alive:
			continue
		if not s.stricken:
			Wonders.carry(self, s, dt)
		var mend := 0.0
		for z in zones:
			if z.kind == "fog" or z.kind == "whirl" or not _touches(s, z):
				continue
			if z.kind == "fire": # knows no friends, not even who threw it
				s.burn = BURN_AFTER
				s.burn_rate = z.power
				s.burn_by = z.owner
				if s.def.douses > 0.0:
					z.left -= 5.0 * dt
			elif not ships[z.owner].hostile_to(s) if ships.has(z.owner) else z.pirate == (s.faction == ShipState.Faction.PIRATE):
				mend = maxf(mend, z.power) # two patches mend no faster than one
		if mend > 0.0:
			s.mending = true
			s.burn = 0.0
			s.hp = minf(s.def.hp, s.hp + float(s.def.hp) * mend * dt)
		if s.burn > 0.0:
			s.burn -= dt
			_damage(s, s.burn_rate * dt, 0.03 * dt, s.burn_by, true)

## Whether one ship can make out another. Fog hides whatever is in it or behind it, both
## ways, except from close by.
func can_see(a: ShipState, b: ShipState) -> bool:
	if b.ghost and a.pos.distance_to(b.pos) > Wonders.GHOST_SEEN:
		return false
	for z in zones:
		if z.kind == "fog" and Geometry2D.get_closest_point_to_segment(z.pos, a.pos, b.pos).distance_to(z.pos) < float(z.radius):
			return a.pos.distance_to(b.pos) - (float(a.def.length) + float(b.def.length)) * 0.25 < SEE_CLOSE
	return true

## Whether sailing straight between two points means crossing a fire or a whirlpool. One the ship is
## already in does not count: straight on is as good a way out as any.
func danger_between(a: Vector2, b: Vector2, room: float) -> bool:
	for z in zones:
		if z.kind in ["fire", "whirl"] and a.distance_to(z.pos) > float(z.radius) + room:
			if Geometry2D.get_closest_point_to_segment(z.pos, a, b).distance_to(z.pos) < float(z.radius) + room:
				return true
	return false

## `from` = where it comes from, so the bars of that side can stop it. Fire and rocks get past them.
func _damage(s: ShipState, amount: float, sail: float, by: int, burning := false, from := Vector2.INF) -> void:
	if not s.alive:
		return
	if s.stricken: # strays from the fight around it should not undo the captain's work
		amount *= 0.25
	if by != 0:
		if not burning: # armour stops iron, not fire
			amount = maxf(amount * 0.35, amount - float(s.def.armor))
		if by != s.id: # burning in your own fire does not clear whoever drove you into it
			s.last_hit_by = by
		s.since_hit = 0.0
	if s.ability_time > 0.0 and s.def.ability == "brace":
		amount *= 0.4
	if burning:
		amount *= 1.0 - float(s.def.fire_guard)
	var pair := Vector2i(s.id, by)
	var stopped := 0.0
	if s.def.bars > 0 and from != Vector2.INF:
		var side := int((from - s.pos).dot(s.starboard()) > 0.0)
		stopped = minf(amount, s.shield[side])
		s.shield[side] -= stopped
		amount -= stopped
	harm[pair] = (harm.get(pair, Vector2.ZERO) as Vector2) + Vector2(minf(amount, s.hp), stopped)
	s.hp -= amount
	s.sail_hp = maxf(0.0, s.sail_hp - sail * (1.0 - float(s.def.sail_guard)))
	if s.hp <= 0.0:
		_sink(s)

## Damage as one event for each pair of ships, three times a second, however many balls hit.
func _tell_harm() -> void:
	for pair: Vector2i in harm:
		if ships.has(pair.x):
			events.append({ type = "harm", ship = pair.x, by = pair.y, amount = harm[pair].x, stopped = harm[pair].y, pos = ships[pair.x].pos })
	harm.clear()

func _sink(s: ShipState) -> void:
	s.hp = 0.0
	s.alive = false
	s.in_sail = 0
	s.dead_time = 0.0
	var killer: ShipState = ships.get(s.last_hit_by)
	var xp := 30 + (int(s.def.tier) - 1) * 45
	var betrayed := killer != null and not killer.hostile_to(s) # burnt a friend: no reward
	if betrayed:
		xp = 0
	if killer != null and s.since_hit < 20.0 and not killer.ai:
		killer.xp += xp
		Towns.judge(self, killer, s, betrayed)
	Wonders.settle(self, s)
	events.append({ type = "sink", ship = s.id, pos = s.pos, by = s.last_hit_by, xp = xp })
	if s.ai and (not betrayed or killer.ai):
		Salvage.leave_wreck(self, s)
		for i in 1 + int(s.def.tier):
			crates.append({ id = _next_id, pos = s.pos + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(2, 9), gold = rng.randi_range(25, 60), good = "", n = 0, life = 90.0 })
			_next_id += 1
		for good: String in s.cargo: # half of a merchant's goods float, in two crates
			for i in 2:
				crates.append({ id = _next_id, pos = s.pos + Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(4, 11), gold = 0, good = good, n = maxi(1, int(s.cargo[good]) / 4), life = 90.0 })
				_next_id += 1

# --- Loot, ports, upkeep ----------------------------------------------------

func _crates(dt: float) -> void:
	for i in range(crates.size() - 1, -1, -1):
		var c := crates[i]
		c.life -= dt
		c.pos += Wonders.current(self, c.pos) * dt
		var taken := false
		for s: ShipState in ships.values():
			if s.alive and not s.ai and (c.good == "" or s.cargo_used() < int(s.def.cargo)):
				var d: float = s.pos.distance_to(c.pos)
				if d < 22.0:
					c.pos = (c.pos as Vector2).move_toward(s.pos, 16.0 * dt)
				if d < float(s.def.beam) * 0.5 + 3.0:
					s.gold += int(c.gold)
					var n := mini(c.n, int(s.def.cargo) - s.cargo_used())
					if c.good != "":
						s.cargo[c.good] = int(s.cargo.get(c.good, 0)) + n
					events.append({ type = "loot", ship = s.id, pos = c.pos, gold = c.gold, good = c.good, n = n })
					taken = true
					break
		if taken or c.life <= 0.0:
			crates.remove_at(i)

## Prices settle and boards change. Once a second is plenty.
func _trade_winds() -> void:
	var tick := roundi(time / TICK)
	if tick % 30 != 0:
		return
	Wonders.step(self)
	var second := tick / 30
	for port in map.ports:
		Market.fade(port, 1.0, storm)
		if port.level < Towns.level_for(port.growth):
			port.level += 1
			events.append({ type = "town", port = port.number, level = port.level })
		if (second + int(port.number) * 15) % int(Contracts.RENEW) == 0:
			if (port.board as Array).size() >= Contracts.BOARD:
				port.board.pop_front()
			port.board.append(Contracts._make(self, port))
	if second % int(Market.NEWS_EVERY) == 0:
		var port := map.ports[trade_rng.randi_range(0, map.ports.size() - 1)]
		var scarce := Market.GOODS.filter(func(g: String) -> bool: return not Market.makes(port, g))
		var good: String = scarce[trade_rng.randi_range(0, scarce.size() - 1)]
		port.glut[good] = minf(port.glut[good], 0.0) - Market.depth(good) * Market.SHORT
		news = { port = port.number, good = good }
		events.append({ type = "news", port = port.number, good = good })

func _cleanup() -> void:
	for s: ShipState in ships.values():
		if not s.ai:
			continue
		if not s.alive and s.dead_time > 8.0 or s.guest and s.alive and _forgotten(s):
			ships.erase(s.id)
			events.append({ type = "remove", ship = s.id })
			if not s.guest:
				_spawn_npc(s.faction)

## No captain has a contract about this guest, or is near enough to see it vanish.
func _forgotten(s: ShipState) -> bool:
	for o: ShipState in ships.values():
		if not o.ai and (s.id in [o.rival, o.contract.get("ship", 0), o.contract.get("guard", 0)] or o.pos.distance_to(s.pos) < 320.0):
			return false
	return true

## The port this ship may trade with right now, or an empty dictionary.
func port_in_reach(s: ShipState) -> Dictionary:
	var p := map.nearest_port(s.pos)
	return p if s.alive and s.pos.distance_to(p.pos) < PORT_REACH else {}

func trade(s: ShipState, good: String, amount: int) -> bool:
	var port := port_in_reach(s)
	if port.is_empty() or not Market.GOODS.has(good) or Towns.refuses(s, port):
		return false
	return Market.deal(port, s, good, amount) > 0

func repair_cost(s: ShipState) -> int:
	return ceili((float(s.def.hp) - s.hp) * 0.12 + (1.0 - s.sail_hp) * 40.0)

func repair(s: ShipState) -> bool:
	var cost := repair_cost(s)
	if port_in_reach(s).is_empty() or cost <= 0 or s.purse() < cost:
		return false
	s.pay(cost)
	s.hp = s.def.hp
	s.sail_hp = 1.0
	return true

## Puts a kind of barrel in a slot. What was there takes the other's place, so no kind is
## aboard twice. Each kind keeps its own cooldown, so swapping gains nothing.
func carry(s: ShipState, slot: int, kind: int) -> void:
	var from := s.barrels.find(kind)
	s.barrels[from] = s.barrels[slot]
	s.barrels[slot] = kind

func pick_barrel(s: ShipState, slot: int, kind: int) -> bool:
	if port_in_reach(s).is_empty() or slot < 0 or slot >= s.slots or kind < 0 or kind >= BARRELS.size():
		return false
	carry(s, slot, kind)
	return true

func port_number(port: Dictionary) -> int:
	return map.ports.find_custom(func(p: Dictionary) -> bool: return p.name == port.name)

## The next grade of an item costs its price less that of the one you have, and replaces it.
func gear_cost(s: ShipState, id: String) -> int:
	var have := int(s.gear_owned.get(id, 0))
	var port := port_in_reach(s)
	return roundi((Gear.price(id, have + 1) - Gear.price(id, have)) * (Towns.price_factor(s, port) if not port.is_empty() else 1.0))

func buy_gear(s: ShipState, id: String) -> bool:
	var port := port_in_reach(s)
	var have := int(s.gear_owned.get(id, 0))
	if port.is_empty() or not Gear.ITEMS.has(id) or Towns.refuses(s, port) or have >= Gear.sold_at(port_number(port), id, port.level) or s.purse() < gear_cost(s, id):
		return false
	s.pay(gear_cost(s, id))
	gain_gear(s, id, have + 1)
	return true

## Gives a found item, or if the captain has as good a one, returns what it fetches instead.
func award_gear(s: ShipState, id: String, grade: int) -> int:
	if int(s.gear_owned.get(id, 0)) >= grade:
		return Gear.price(id, grade) / 2
	gain_gear(s, id, grade)
	return 0

## Buys off the League's anger, just enough to be served again.
func pay_fine(s: ShipState) -> bool:
	if port_in_reach(s).is_empty() or not s.outlaw() or s.purse() < Towns.fine(s):
		return false
	s.pay(Towns.fine(s))
	Towns.think(self, s, Towns.LEAGUE, Towns.OUTLAW + 1.0 - s.standing[Towns.LEAGUE])
	return true

func gain_gear(s: ShipState, id: String, grade: int) -> void:
	s.gear_owned[id] = grade
	if not s.gear.has(Gear.ITEMS[id].place): # an empty place gets it at once
		s.gear[Gear.ITEMS[id].place] = id
	s.refit()

## Fits an item the captain owns, or takes it off if it is fitted. Free, in port. Refused
## when the cargo would no longer fit.
func fit_gear(s: ShipState, id: String) -> bool:
	if port_in_reach(s).is_empty() or not s.gear_owned.has(id):
		return false
	var before := s.gear.duplicate()
	var place: String = Gear.ITEMS[id].place
	if s.gear.get(place, "") == id:
		s.gear.erase(place)
	else:
		s.gear[place] = id
	s.refit()
	if s.cargo_used() > int(s.def.cargo):
		s.gear = before
		s.refit()
		return false
	return true

## Admin only: every item in its best grade.
func grant_gear(s: ShipState) -> void:
	for id: String in Gear.ITEMS:
		s.gear_owned[id] = Gear.top_grade(id)
	s.refit()

## Every port has the same bank, and it asks no questions of outlaws.
func bank_gold(s: ShipState) -> bool:
	if port_in_reach(s).is_empty() or s.gold <= 0:
		return false
	s.bank += s.gold
	s.gold = 0
	return true

func upgrade_cost(s: ShipState) -> int:
	var port := port_in_reach(s)
	return roundi(Upgrades.cost(s.def.tier, Upgrades.total(s.upgrades)) * (Towns.price_factor(s, port) if not port.is_empty() else 1.0))

func upgrade(s: ShipState, part: String) -> bool:
	var port := port_in_reach(s)
	var have := int(s.upgrades.get(part, 0))
	if port.is_empty() or Towns.refuses(s, port) or part not in Upgrades.PARTS or have >= Upgrades.top(s.def.tier) or s.purse() < upgrade_cost(s):
		return false
	s.pay(upgrade_cost(s))
	s.upgrades[part] = have + 1
	s.refit()
	events.append({ type = "refit", ship = s.id })
	return true

func ship_cost(s: ShipState, d: Dictionary) -> int:
	var port := port_in_reach(s)
	return roundi(int(d.cost) * (Towns.price_factor(s, port) if not port.is_empty() else 1.0) / 10.0) * 10

func buy_ship(s: ShipState, ship_id: String) -> bool:
	var port := port_in_reach(s)
	if port.is_empty() or Towns.refuses(s, port) or not ShipCatalog.has(ship_id) or s.def.id == ship_id:
		return false
	var d := ShipCatalog.by_id(ship_id)
	if d.status != "playable" or s.purse() < ship_cost(s, d) or s.xp < int(d.xp) or s.cargo_used() > int(d.cargo):
		return false
	s.pay(ship_cost(s, d))
	s.upgrades = {} # they stay with the old ship
	s.setup(ship_id)
	events.append({ type = "refit", ship = s.id })
	return true

## Admin only: a server must check who is asking. Neither can drop below nothing.
func grant(s: ShipState, gold: int, xp: int) -> void:
	s.gold = maxi(0, s.gold + gold)
	s.xp = maxi(0, s.xp + xp)

func respawn(s: ShipState) -> void:
	var port := map.nearest_port(s.pos)
	var lost := int(s.gold * LOST_GOLD)
	var robbed := Wonders.rob(self, s, lost) if s.since_hit < 20.0 else 0
	Salvage.leave_own(self, s, lost - robbed)
	s.upgrades = Upgrades.after_sinking(s.def.tier, s.upgrades)
	s.setup(s.def.id)
	s.hp = float(s.def.hp) * BACK_HULL
	s.shield = [0.0, 0.0]
	s.gold -= lost
	s.cargo.clear()
	s.paid.clear()
	s.pos = port.pos
	s.prev_pos = s.pos
	s.vel = Vector2.ZERO
	s.speed = 0.0
	s.heading = (port.dir as Vector2).angle()
	s.prev_heading = s.heading
	events.append({ type = "refit", ship = s.id })
