class_name Contracts
extends RefCounted
## The boards in port and what becomes of a contract. Lives in SimWorld, so a server decides
## what is done and paid. A captain has one contract at a time, in ShipState.contract:
## {id, kind, from, to (port numbers), pay, xp, left (seconds)} and, by kind,
## load + good, tier + name + gear + grade, ship (id once at sea), sprung (ambush done), guard (id
## of the patrol in a smuggler's way), seen (seconds one has looked).

const KINDS: Array[Array] = [["deliver", "escort", "hunt", "help"], ["deliver", "smuggle", "raid", "help"]] ## by side
const BOARD := 3
const RENEW := 90.0 ## seconds between changes to a board
const NAMES: Array[String] = ["Black Meg", "One-Eyed Tobias", "Red Annick", "The Vicar", "Salt Moreau", "Hollow Jack", "Widow Crane", "Bram the Quiet", "Lady Cinder", "Old Pike"]
const NEAR := 200.0 ## metres within which the captain must be to have had a hand in it
const SPOTTED := 55.0 ## metres at which a patrol smells a smuggler
const SEARCH := 3.0 ## seconds it needs
const HULL_START := 0.25
const HULL_DONE := 0.65 ## two repair barrels

static func fill(w: SimWorld, port: Dictionary) -> void:
	while (port.board as Array).size() < BOARD:
		port.board.append(_make(w, port))

static func _make(w: SimWorld, port: Dictionary) -> Dictionary:
	var rng := w.trade_rng
	var kinds := KINDS[Towns.side(port)].filter(func(k: String) -> bool:
		return not (port.board as Array).any(func(old: Dictionary) -> bool: return old.kind == k))
	var others: Array[Dictionary] = w.map.ports.filter(func(p: Dictionary) -> bool: return p.number != port.number)
	var kind: String = kinds[rng.randi_range(0, kinds.size() - 1)]
	if kind == "smuggle": # only the League has laws to break
		others = others.filter(func(p: Dictionary) -> bool: return Towns.side(p) == Towns.LEAGUE)
	var to: Dictionary = others[rng.randi_range(0, others.size() - 1)]
	var way: float = (port.pos as Vector2).distance_to(to.pos)
	w.last_contract += 1
	var c := { id = w.last_contract, kind = kind, from = port.number, to = to.number, left = 600.0 }
	match c.kind:
		"deliver":
			c.load = [6, 10, 14, 20, 30][rng.randi_range(0, 4)]
			c.good = Market.WANTS[to.number % Market.WANTS.size()][rng.randi_range(0, 2)]
			c.pay = _round(50.0 + way * 0.25 + c.load * 5.0)
			c.xp = 15
			c.left = roundf(60.0 + way / 4.0)
		"escort":
			c.pay = _round(140.0 + way * 0.4)
			c.xp = 35
		"hunt":
			# Rougher away from the middle of the map, whoever is asking.
			var danger: float = (to.pos as Vector2).length() / 620.0 + rng.randf_range(-0.35, 0.1)
			c.tier = 1 if danger < 0.45 else (2 if danger < 0.8 else 3)
			c.name = NAMES[rng.randi_range(0, NAMES.size() - 1)]
			var prizes := Gear.ITEMS.keys().filter(func(id: String) -> bool: return (Gear.ITEMS[id].place == "Charm") == (c.tier == 3 and danger > 0.92))
			c.gear = prizes[rng.randi_range(0, prizes.size() - 1)]
			c.grade = mini(Gear.top_grade(c.gear), 1 if c.tier == 1 else 2)
			c.pay = [200, 400, 700][c.tier - 1]
			c.xp = 40 * int(c.tier)
		"smuggle":
			c.load = [6, 10, 14][rng.randi_range(0, 2)]
			c.pay = _round(120.0 + way * 0.4 + c.load * 8.0)
			c.xp = 35
			c.left = roundf(120.0 + way / 3.0)
		"raid":
			c.tier = 1 + rng.randi_range(0, 1)
			c.pay = 250 * int(c.tier)
			c.xp = 30 * int(c.tier)
		"help":
			c.pay = _round(200.0 + way * 0.1)
			c.xp = 30
			c.left = 360.0
	return c

static func _round(gold: float) -> int:
	return roundi(gold / 10.0) * 10

## Why this captain cannot take it now, or "".
static func refusal(s: ShipState, c: Dictionary) -> String:
	if not s.contract.is_empty():
		return "One at a time"
	if s.cargo_used() + int(c.get("load", 0)) > int(s.def.cargo):
		return "Needs %d hold" % c.load
	if s.black and c.kind in ["escort", "hunt", "help"]:
		return "Strike the black flag"
	if c.kind == "help" and not s.carries(SimWorld.Barrel.REPAIR):
		return "Needs Repair barrel"
	return ""

static func take(w: SimWorld, s: ShipState, id: int) -> bool:
	var port := w.port_in_reach(s)
	if port.is_empty() or Towns.refuses(s, port):
		return false
	for c: Dictionary in port.board:
		if c.id != id or refusal(s, c) != "":
			continue
		var to: Vector2 = w.map.ports[c.to].pos
		var o: ShipState = null
		match c.kind:
			"escort":
				o = _guest(w, w.pick_ship(1 + w.trade_rng.randi_range(0, 1), true), ShipState.Faction.MERCHANT, port.pos, 30.0, 75.0)
				o.errand = c.to
			"hunt":
				o = _guest(w, w.pick_ship(c.tier, false), ShipState.Faction.PIRATE, to, 170.0, 330.0)
				o.captain = c.name
				for item: String in ["oak_ribs", c.gear]:
					o.gear[Gear.ITEMS[item].place] = item
					o.gear_owned[item] = c.grade if item == c.gear else 1
				o.setup(o.def.id)
				o.slots = 1
				w.carry(o, 0, [SimWorld.Barrel.EXPLOSIVE, SimWorld.Barrel.FIRE, SimWorld.Barrel.RAM][w.trade_rng.randi_range(0, 2)])
			"raid":
				o = _guest(w, w.pick_ship(c.tier, true), ShipState.Faction.MERCHANT, to, 170.0, 330.0)
			"smuggle":
				var guard := _guest(w, w.pick_ship(2, false), ShipState.Faction.PATROL, to, 90.0, 190.0)
				guard.captain = SimWorld.PATROL_NAME
				guard.errand = c.to
				c.guard = guard.id
				c.seen = 0.0
			"help":
				o = _guest(w, w.pick_ship(1 + w.trade_rng.randi_range(0, 1), true), ShipState.Faction.MERCHANT, to, 130.0, 260.0)
				o.stricken = true
				o.hp = float(o.def.hp) * HULL_START
				o.sail_hp = 0.3
		if o != null:
			c.ship = o.id
			if c.kind == "escort":
				c.way = o.pos.distance_to(to)
		port.board.erase(c)
		s.contract = c
		return true
	return false

## A ship that is there for a contract only: nobody takes its place when it goes.
static func _guest(w: SimWorld, ship: String, faction: ShipState.Faction, around: Vector2, from: float, to: float) -> ShipState:
	var at := around
	for i in 300:
		var p := around + Vector2.from_angle(w.trade_rng.randf() * TAU) * w.trade_rng.randf_range(from, to)
		if absf(p.x) > 700.0 or absf(p.y) > 700.0 or w.map.height_at(p) > -7.0 or w.ships.values().any(func(o: ShipState) -> bool: return o.pos.distance_to(p) < 30.0):
			continue
		at = p
		if from < SimWorld.SAFE_RADIUS or p.distance_to(w.map.nearest_port(p).pos) > SimWorld.SAFE_RADIUS * 1.3:
			break
	var s := w.add_ship(ship, faction, at, (w.map.ports[0].pos - at).angle())
	s.guest = true
	return s

static func step(w: SimWorld, dt: float) -> void:
	for s: ShipState in w.ships.values():
		if not s.ai and not s.contract.is_empty():
			_follow(w, s, s.contract, dt)

static func _follow(w: SimWorld, s: ShipState, c: Dictionary, dt: float) -> void:
	c.left -= dt
	if not s.alive:
		return end(w, s, false, "lost with your ship")
	if c.left <= 0.0:
		return end(w, s, false, "too late")
	var to: Vector2 = w.map.ports[c.to].pos
	if c.kind == "deliver":
		if s.pos.distance_to(to) < SimWorld.PORT_REACH:
			end(w, s, true)
		return
	if c.kind == "smuggle":
		var watched := false
		for x: ShipState in w.ships.values():
			if x.faction == ShipState.Faction.PATROL and x.alive and x.pos.distance_to(s.pos) < SPOTTED and w.can_see(x, s):
				watched = true
		if watched and c.seen <= 0.0:
			w.events.append({ type = "watched", ship = s.id })
		c.seen = maxf(0.0, c.seen + (dt if watched else -dt * 0.5))
		if s.pos.distance_to(to) < SimWorld.PORT_REACH:
			end(w, s, true)
		elif c.seen > SEARCH:
			Towns.think(w, s, Towns.LEAGUE, -8.0)
			end(w, s, false, "a patrol seized the goods")
		return
	var o: ShipState = w.ships.get(c.ship)
	var near := o != null and s.pos.distance_to(o.pos) < NEAR
	var gone := o == null or not o.alive
	match c.kind:
		"hunt", "raid":
			if gone:
				var mine := o != null and (o.last_hit_by == s.id or near)
				end(w, s, mine, "someone else sank %s" % c.get("name", "the merchant"))
		"escort":
			if gone:
				end(w, s, false, "the merchant was sunk")
			elif o.pos.distance_to(to) < 62.0:
				end(w, s, near, "the merchant arrived alone")
			elif near and o.pos.distance_to(to) < float(c.way) * 0.6:
				_ambush(w, s, c, o)
		"help":
			if gone:
				end(w, s, false, "the ship was sunk")
			elif o.hp >= float(o.def.hp) * HULL_DONE:
				end(w, s, true)
			elif s.pos.distance_to(o.pos) < 90.0:
				_ambush(w, s, c, s)

## One pirate of the captain's size, once per contract.
static func _ambush(w: SimWorld, s: ShipState, c: Dictionary, prey: ShipState) -> void:
	if c.has("sprung"):
		return
	c.sprung = true
	var o := _guest(w, w.pick_ship(s.def.tier, false), ShipState.Faction.PIRATE, prey.pos, 130.0, 170.0)
	o.ai_target = prey.id
	o.ai_seen = prey.pos
	w.events.append({ type = "ambush", ship = s.id, pos = o.pos })

static func end(w: SimWorld, s: ShipState, done: bool, why := "") -> void:
	var c := s.contract
	s.contract = {}
	var o: ShipState = w.ships.get(c.get("ship", 0))
	if o != null:
		o.stricken = false
	var gold := 0
	var prize := ""
	if done:
		gold = c.pay
		if c.has("gear"):
			var worth := w.award_gear(s, c.gear, c.grade)
			gold += worth
			if worth == 0: prize = Gear.title(c.gear, c.grade)
		var giver := w.map.ports[c.from]
		Towns.think(w, s, Towns.side(giver), 5.0)
		Towns.grow(w.map.ports[c.to] if c.kind == "deliver" else giver, 20.0)
		s.gold += gold
		s.xp += int(c.xp)
	w.events.append({ type = "contract", ship = s.id, done = done, why = why, gold = gold, xp = c.xp if done else 0, prize = prize })

## Where to sail for it now.
static func goal(w: SimWorld, c: Dictionary) -> Vector2:
	var o: ShipState = w.ships.get(c.get("ship", 0))
	return o.pos if o != null else w.map.ports[c.to].pos

static func title(w: SimWorld, c: Dictionary) -> String:
	var there: String = w.map.ports[c.to].name
	match c.kind:
		"deliver": return "Deliver %d %s to %s" % [c.load, c.good, there]
		"escort": return "Escort a merchant to %s" % there
		"hunt": return "Sink %s, near %s" % [c.name, there]
		"smuggle": return "Smuggle goods into %s" % there
		"raid": return "Take a merchant near %s" % there
	return "Mend a ship near %s" % there

static func about(c: Dictionary) -> String:
	match c.kind:
		"deliver": return "The goods are loaded for you and fill %d of your hold." % c.load
		"escort": return "Stay close. Pirates know the route."
		"hunt": return "Tier %d pirate. Carries: %s." % [c.tier, Gear.title(c.gear, c.grade)]
	if c.kind == "smuggle":
		return "%d of your hold. Keep %d m from patrols, or hide in fog." % [c.load, int(SPOTTED)]
	if c.kind == "raid":
		return "Tier %d ship. You need the black flag, and the League will not like it." % c.tier
	return "Two repair barrels will do; a tap throws them its way. You may not be alone."

# --- Saving -----------------------------------------------------------------

## Only a delivery outlives the session; the others need ships that are gone by then.
static func to_save(s: ShipState) -> Dictionary:
	return s.contract if s.contract.get("kind") == "deliver" else {}

static func from_save(w: SimWorld, d: Variant) -> Dictionary:
	if not d is Dictionary or d.get("kind") != "deliver" or not str(d.get("good", "")) in Market.GOODS:
		return {}
	var c := { kind = "deliver", good = str(d.good), left = float(d.get("left", 0.0)) }
	if int(d.get("from", -1)) < 0 or int(d.get("from", -1)) >= w.map.ports.size():
		return {}
	for k: String in ["id", "from", "to", "load", "pay", "xp"]:
		if not d.get(k) is float:
			return {}
		c[k] = int(d[k])
	return c if c.to >= 0 and c.to < w.map.ports.size() and c.load > 0 else {}
