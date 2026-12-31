class_name Wonders
extends RefCounted
## What the sea does by itself: whirlpools (also out of a barrel), fog banks at dawn and the
## ghost ship. Decided once a second in SimWorld; currents every tick.

const PULL := 6.0 ## m/s towards the middle of a whirlpool, for a tier 1 ship
const SWIRL := 8.0 ## m/s round it, clockwise
const TWIST := 0.8 ## radians a second it turns a ship near the middle
const LIGHT_HULL := 700.0 ## hulls up to this feel all of it, a hull twice as big half
const SLING := 7.0 ## m/s gained each second by running with the stream along the rim
const SLING_TOP := 1.5 ## up to this many times the ship's own speed
const STORM_WHIRLS := 3
const STORM_RADIUS := 30.0
const STORM_POWER := 1.3
const BANKS := 4
const BANK_RADIUS := 42.0
const GHOST_NAME := "The Pale Lady"
const GHOST_SEEN := 75.0 ## metres; beyond that no gunner can make it out
const BOUNTY := 100 ## gold a tier for the pirate who sank you

## How far a whirlpool has opened, times its strength.
static func strength(z: Dictionary) -> float:
	return float(z.power) * minf(1.0, float(z.get("age", 9.0)) / 1.2) * clampf(float(z.left), 0.0, 1.0)

## The stream at a place, as it carries small things.
static func current(w: SimWorld, p: Vector2) -> Vector2:
	var sum := Vector2.ZERO
	for z in w.zones:
		if z.kind != "whirl":
			continue
		var rel: Vector2 = p - z.pos
		var d := rel.length()
		if d >= float(z.radius) or d < 0.01:
			continue
		var u := 1.0 - d / float(z.radius)
		var out := rel / d
		sum += (out.orthogonal() * -SWIRL * minf(1.0, u * 3.0) * minf(1.0, d / 4.0) - out * PULL * minf(1.0, u * 2.5) * minf(1.0, d / 3.0)) * strength(z)
	return sum

## Carries a ship along, turns it, and lets one that runs with the stream gather speed.
static func carry(w: SimWorld, s: ShipState, dt: float) -> void:
	var weight := minf(1.0, LIGHT_HULL / float(s.def.hp))
	for z in w.zones:
		if z.kind != "whirl":
			continue
		var rel: Vector2 = s.pos - z.pos
		var u := 1.0 - rel.length() / float(z.radius)
		if u <= 0.0:
			continue
		s.heading = wrapf(s.heading + TWIST * u * weight * strength(z) * dt, -PI, PI)
		var stream := -rel.normalized().orthogonal()
		var top := float(s.def.speed) * SLING_TOP
		if u < 0.5 and s.in_sail > 0 and s.speed < top and s.forward().dot(stream) > 0.6:
			s.speed = minf(top, s.speed + SLING * minf(1.0, strength(z)) * dt)
	s.pos += current(w, s.pos) * weight * dt

static func add_whirl(w: SimWorld, at: Vector2, left: float) -> void:
	_add(w, "whirl", at, STORM_RADIUS, left, STORM_POWER)

static func _add(w: SimWorld, kind: String, at: Vector2, radius: float, left: float, power: float) -> void:
	w.zones.append({ id = w._next_id, kind = kind, follow = 0, owner = 0, pirate = false, pos = at, prev = at, radius = radius, left = left, power = power, age = 0.0 })
	w._next_id += 1

## Once a second.
static func step(w: SimWorld) -> void:
	var captains := w.ships.values().filter(func(s: ShipState) -> bool: return not s.ai and s.alive)
	if captains.is_empty():
		return
	var near: ShipState = captains[w.trade_rng.randi_range(0, captains.size() - 1)]
	if w.storm > 0.6 and _wild(w, "whirl") < STORM_WHIRLS and w.trade_rng.randf() < 0.08:
		var at := _spot(w, near.pos, 110.0, 330.0, 9.5, STORM_RADIUS)
		if at != Vector2.INF:
			add_whirl(w, at, w.trade_rng.randf_range(35.0, 55.0))
			w.events.append({ type = "whirl", ship = near.id })
	if w.hour > 5.0 and w.hour < 7.0 and w.storm < 0.4 and _wild(w, "fog") < BANKS and w.trade_rng.randf() < 0.12:
		var at := _spot(w, near.pos, 90.0, 320.0, 4.0, 0.0)
		if at != Vector2.INF:
			_add(w, "fog", at, BANK_RADIUS, w.trade_rng.randf_range(50.0, 80.0), 0.0)
			w.events.append({ type = "dawn_fog", ship = near.id })
	_ghost(w, near)

## Zones nobody threw.
static func _wild(w: SimWorld, kind: String) -> int:
	return w.zones.filter(func(z: Dictionary) -> bool: return z.kind == kind and z.owner == 0).size()

static func _spot(w: SimWorld, around: Vector2, from: float, to: float, deep: float, room: float) -> Vector2:
	for i in 40:
		var p := around + Vector2.from_angle(w.trade_rng.randf() * TAU) * w.trade_rng.randf_range(from, to)
		if absf(p.x) > 700.0 or absf(p.y) > 700.0 or w.map.height_at(p) > -deep or p.distance_to(w.map.nearest_port(p).pos) < 130.0:
			continue
		if w.zones.any(func(z: Dictionary) -> bool: return z.pos.distance_to(p) < float(z.radius) + 60.0):
			continue
		var clear := true
		for k in 8: # no whirlpool on a beach
			clear = clear and w.map.height_at(p + Vector2.from_angle(TAU * k / 8.0) * room) < -4.0
		if clear:
			return p
	return Vector2.INF

static func ghost_time(w: SimWorld) -> bool:
	return w.storm > 0.5 and (w.hour > 20.5 or w.hour < 4.5)

static func _ghost(w: SimWorld, near: ShipState) -> void:
	var ghost: ShipState = null
	for s: ShipState in w.ships.values():
		if s.ghost:
			ghost = s
	if ghost_time(w):
		if ghost != null or w.ghost_done or w.in_safe_water(near):
			return
		var at := _spot(w, near.pos, 160.0, 260.0, 8.0, 0.0)
		if at == Vector2.INF:
			return
		var s := w.add_ship("valiant", ShipState.Faction.PIRATE, at, (near.pos - at).angle())
		s.captain = GHOST_NAME
		s.ghost = true
		s.guest = true
		s.gear = { Guns = "heavy_shot", Hull = "oak_ribs" }
		s.gear_owned = { heavy_shot = 2, oak_ribs = 2 }
		s.setup("valiant")
		w.carry(s, 0, SimWorld.Barrel.FOG)
		s.slots = 1
		w.ghost_done = true # one a night
		w.events.append({ type = "ghost", ship = near.id, id = s.id })
	else:
		if w.hour > 8.0 and w.hour < 20.0:
			w.ghost_done = false
		if ghost != null and ghost.alive:
			w.events.append({ type = "vanish", pos = ghost.pos })
			w.ships.erase(ghost.id)
			w.events.append({ type = "remove", ship = ghost.id })

# --- The one who sank you ---------------------------------------------------

## A pirate who sinks a captain takes half of what was aboard and becomes someone to look for.
## Returns the gold taken; the cargo is halved in place, the rest goes down with the ship.
static func rob(w: SimWorld, s: ShipState, gold: int) -> int:
	var by: ShipState = w.ships.get(s.last_hit_by)
	if by == null or not by.ai or not by.alive or by.ghost or by.faction != ShipState.Faction.PIRATE:
		return 0
	if by.captain == "":
		by.captain = Contracts.NAMES[w.trade_rng.randi_range(0, Contracts.NAMES.size() - 1)]
	by.loot.gold = int(by.loot.get("gold", 0)) + gold / 2
	var bag: Dictionary = by.loot.get_or_add("cargo", {})
	for g: String in s.cargo:
		var n := int(s.cargo[g]) / 2
		bag[g] = int(bag.get(g, 0)) + n
		s.cargo[g] = int(s.cargo[g]) - n
	s.rival = by.id
	w.events.append({ type = "robbed", ship = s.id, name = by.captain })
	return gold / 2

static func bounty(rival: ShipState) -> int:
	return BOUNTY * int(rival.def.tier)

## Called when any ship sinks: whoever was after it is paid if the hit was theirs.
static func settle(w: SimWorld, sunk: ShipState) -> void:
	for s: ShipState in w.ships.values():
		if s.rival == sunk.id:
			s.rival = 0
			var mine := sunk.last_hit_by == s.id
			if mine:
				s.gold += bounty(sunk)
			w.events.append({ type = "revenge", ship = s.id, name = sunk.captain, gold = bounty(sunk) if mine else 0 })
