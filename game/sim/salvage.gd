class_name Salvage
extends RefCounted
## Bottles, the treasure they lead to, and wrecks. All by one action: lie still over the
## place and hold. Lists live in SimWorld: bottles {id, pos}, wrecks {id, pos, left, gold,
## cargo, gear, grade, name}. A captain's sketch is ShipState.chart {pos, near (port number)}.

const BOTTLES := 5
const APART := 150.0 ## metres between bottles
const REACH := 20.0
const CHEST_REACH := 22.0
const CLOSE := 60.0 ## metres at which the crew sees where the sketch means
const STILL := 1.5 ## m/s
const DIVE := 4.0 ## seconds
const WRECK_LIFE := 150.0
const OWN_WRECK_LIFE := 300.0

static func stock(w: SimWorld) -> void:
	for i in 500:
		if w.bottles.size() >= BOTTLES:
			return
		# On the ways between ports, where ships pass.
		var ports := w.map.ports
		var a: Vector2 = ports[w.trade_rng.randi_range(0, ports.size() - 1)].pos
		var b: Vector2 = ports[w.trade_rng.randi_range(0, ports.size() - 1)].pos
		var p := a.lerp(b, w.trade_rng.randf()) + Vector2.from_angle(w.trade_rng.randf() * TAU) * w.trade_rng.randf_range(20, 140)
		if absf(p.x) > 700.0 or absf(p.y) > 700.0 or w.map.height_at(p) > -5.0 or w.bottles.any(func(old: Dictionary) -> bool: return old.pos.distance_to(p) < APART):
			continue
		w.bottles.append({ id = w._next_id, pos = p })
		w._next_id += 1

## Somewhere just off a coast, deep enough to lie there and away from the docks.
static func chart(w: SimWorld) -> Dictionary:
	for i in 500:
		var isl := w.map.islands[w.trade_rng.randi_range(0, w.map.islands.size() - 1)]
		var dir := Vector2.from_angle(w.trade_rng.randf() * TAU)
		var p: Vector2 = isl.pos
		while w.map.height_at(p) > -5.0:
			p += dir * 2.0
		if absf(p.x) < 700.0 and absf(p.y) < 700.0 and p.distance_to(w.map.nearest_port(p).pos) > 70.0 and w.map.height_at(p) > -9.0:
			return { pos = p, near = w.map.nearest_port(p).number }
	return { pos = Vector2.ZERO, near = 0 } # only on a map without coasts

static func leave_wreck(w: SimWorld, s: ShipState) -> void:
	var tier := int(s.def.tier)
	var wreck := { id = w._next_id, pos = s.pos, left = WRECK_LIFE, gold = 40 * tier + w.trade_rng.randi_range(0, 40 * tier), cargo = {}, gear = "", grade = 0, name = s.def.name }
	w._next_id += 1
	for g: String in s.cargo: # the other half floats
		wreck.cargo[g] = int(s.cargo[g]) / 2
	for g: String in s.loot.get("cargo", {}): # what it took off a captain
		wreck.cargo[g] = int(wreck.cargo.get(g, 0)) + int(s.loot.cargo[g])
	wreck.gold += int(s.loot.get("gold", 0))
	if not s.loot.is_empty():
		wreck.left = OWN_WRECK_LIFE
	if s.ghost:
		_prize(w, wreck, 1, true)
		wreck.gold += 300
	elif w.trade_rng.randf() < 0.12:
		_prize(w, wreck, 1 if tier < 3 else 2, false)
	w.wrecks.append(wreck)

## A captain's own loss lies there for five minutes.
static func leave_own(w: SimWorld, s: ShipState, gold: int) -> void:
	if gold > 0 or not s.cargo.is_empty():
		w.wrecks.append({ id = w._next_id, pos = s.pos, left = OWN_WRECK_LIFE, gold = gold, cargo = s.cargo.duplicate(), gear = "", grade = 0, name = s.def.name })
		w._next_id += 1

static func _prize(w: SimWorld, find: Dictionary, grade: int, charm: bool) -> void:
	var some := Gear.ITEMS.keys().filter(func(id: String) -> bool: return (Gear.ITEMS[id].place == "Charm") == charm)
	find.gear = some[w.trade_rng.randi_range(0, some.size() - 1)]
	find.grade = mini(grade, Gear.top_grade(find.gear))

## What this ship lies over: {} or {chest} or {wreck}.
static func site(w: SimWorld, s: ShipState) -> Dictionary:
	if not s.chart.is_empty() and s.pos.distance_to(s.chart.pos) < CHEST_REACH:
		return { chest = true }
	for x in w.wrecks:
		if s.pos.distance_to(x.pos) < REACH:
			return { wreck = x }
	return {}

static func step(w: SimWorld, dt: float) -> void:
	for i in range(w.wrecks.size() - 1, -1, -1):
		w.wrecks[i].left -= dt
		if w.wrecks[i].left <= 0.0:
			w.wrecks.remove_at(i)
	for s: ShipState in w.ships.values():
		if s.ai or not s.alive:
			continue
		for b in w.bottles:
			if s.pos.distance_to(b.pos) < float(s.def.length) * 0.5 + 4.0:
				if not s.chart.is_empty():
					if s.passed_bottle != b.id: # say it once
						s.passed_bottle = b.id
						w.events.append({ type = "chart_full", ship = s.id })
					break
				w.bottles.erase(b)
				s.chart = chart(w)
				stock(w)
				w.events.append({ type = "bottle", ship = s.id, pos = b.pos, near = s.chart.near })
				break
		if not s.in_dive or s.vel.length() > STILL or s.since_hit < 1.0:
			s.dive = 0.0
			continue
		var at := site(w, s)
		if at.is_empty():
			s.dive = 0.0
			continue
		s.dive += dt / DIVE
		if s.dive >= 1.0:
			s.dive = 0.0
			_raise(w, s, at)

## The captain gives up on the sketch, to be free for another bottle.
static func throw_away(s: ShipState) -> void:
	s.chart = {}
	s.passed_bottle = 0
	s.dive = 0.0

static func _raise(w: SimWorld, s: ShipState, at: Dictionary) -> void:
	var find: Dictionary
	if at.has("chest"):
		var rough := (s.chart.pos as Vector2).length() / 700.0
		find = { gold = roundi((200.0 + 250.0 * rough) * w.trade_rng.randf_range(0.8, 1.2)), cargo = {}, gear = "", grade = 0 }
		var luck := w.trade_rng.randf()
		if luck < 0.35:
			_prize(w, find, 2, luck < 0.05)
		s.chart = {}
		s.xp += 40
	else:
		find = at.wreck
		w.wrecks.erase(find)
	var goods := 0
	for g: String in find.cargo:
		var n := mini(int(find.cargo[g]), int(s.def.cargo) - s.cargo_used())
		if n > 0:
			s.cargo[g] = int(s.cargo.get(g, 0)) + n
			goods += n
	var gold: int = find.gold
	var prize := ""
	if find.gear != "":
		var worth := w.award_gear(s, find.gear, find.grade)
		gold += worth
		if worth == 0: prize = Gear.title(find.gear, find.grade)
	s.gold += gold
	w.events.append({ type = "salvage", ship = s.id, pos = s.pos, chest = at.has("chest"), gold = gold, goods = goods, prize = prize })
