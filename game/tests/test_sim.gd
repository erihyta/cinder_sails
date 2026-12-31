extends SceneTree
## Headless checks of the game rules.
## godot --headless --path game --script res://tests/test_sim.gd
## With "-- trade" only trade and contracts, with "-- fight" everything else, so both can run at once.

var fails := 0

func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func run(w: SimWorld, seconds: float) -> void:
	for i in int(seconds / SimWorld.TICK):
		w.step()

func open_water(w: SimWorld) -> Vector2:
	return Vector2.ZERO if w.map.height_at(Vector2.ZERO) < -8.0 else Vector2(0, 60)

func _trade_tests() -> void:
	var w := SimWorld.new()
	for g in Market.GOODS:
		var made := 0; var wanted := 0
		for port in w.map.ports:
			made += int(Market.makes(port, g)); wanted += int(Market.wants(port, g))
			if Market.makes(port, g) and Market.wants(port, g): made = -99
		if made < 1 or wanted < 1: check(false, "%s is made and wanted somewhere" % g)
	# A trader with a full purse who always sails the best round trip he can see.
	var s := w.add_ship("resolve", ShipState.Faction.PLAYER, w.map.ports[0].pos, 0.0, false)
	var first := 0
	var routes := {}
	var gains: Array[int] = []
	for trip in 10:
		var best := 0
		var pick := []
		for a in w.map.ports:
			for b in w.map.ports:
				for g in Market.GOODS:
					if a == b: continue
					var t := ShipState.new(); t.setup("resolve"); t.gold = 100000
					var glut := [a.glut[g], b.glut[g]]
					var n := Market.deal(a, t, g, 32)
					Market.deal(b, t, g, -n)
					a.glut[g] = glut[0]; b.glut[g] = glut[1]
					if t.gold - 100000 > best: best = t.gold - 100000; pick = [a, b, g]
		s.gold = 100000
		var n := Market.deal(pick[0], s, pick[2], 32)
		Market.deal(pick[1], s, pick[2], -n)
		gains.append(s.gold - 100000)
		if trip == 0: first = s.gold - 100000
		var key := "%s %s-%s" % [pick[2], pick[0].name, pick[1].name]
		routes[key] = int(routes.get(key, 0)) + 1
		for port in w.map.ports: Market.fade(port, 70.0, 0.0)
	print("trade: gains ", gains, "  routes ", routes)
	check(routes.size() >= 4 and routes.values().max() <= 4, "no route stays best")
	check(s.xp > 0, "a real profit teaches")
	# Merchants of the computer move goods, and prices stay sane.
	w = SimWorld.new(); w.populate()
	var landed := 0; var before := {}
	for i in 9000:
		w.step(); w.events.clear()
		if i % 30 == 0:
			for o: ShipState in w.ships.values():
				landed += int(before.get(o.id, -1) >= 0 and before[o.id] != o.errand); before[o.id] = o.errand
	var low := 9.0; var high := 0.0; var gap := 0.0
	for g in Market.GOODS:
		var least := 9.0; var most := 0.0
		for port in w.map.ports:
			var r := Market.price(port, g) / float(Market.BASE_PRICE[g])
			least = minf(least, r); most = maxf(most, r)
		low = minf(low, least); high = maxf(high, most); gap += (most - least) / Market.GOODS.size()
	print("trade: after 5 min prices %.2f to %.2f of usual, mean gap %.2f, landings seen %d" % [low, high, gap, landed])
	check(low > 0.45 and high < 2.3 and gap > 0.3, "merchants leave something to earn")

func _contract_tests() -> void:
	var w := SimWorld.new()
	var home := w.map.ports[0]
	check(w.map.ports.all(func(p: Dictionary) -> bool: return p.board.size() == 3), "three contracts on every board")
	for i in 40: home.board.pop_front(); home.board.append(Contracts._make(w, home))
	var s := w.add_ship("resolve", ShipState.Faction.PLAYER, home.pos, 0.0, false)
	var give := func(w: SimWorld, home: Dictionary, s: ShipState, kind: String) -> Dictionary:
		s.pos = home.pos; s.vel = Vector2.ZERO; s.speed = 0.0; s.alive = true; s.hp = s.def.hp; s.gold = 0; s.xp = 0
		for i in 200:
			home.board.clear()
			var c := Contracts._make(w, home)
			if c.kind == kind and int(c.get("load", 0)) <= 20:
				home.board.append(c)
				w.events.clear()
				if not Contracts.take(w, s, c.id): return {}
				return c
		return {}
	var c: Dictionary = give.call(w, home, s, "deliver")
	check(s.cargo_used() == c.load and home.board.is_empty() and Contracts.refusal(s, c) != "", "a delivery is loaded, one contract at a time")
	var back := Contracts.from_save(w, JSON.parse_string(JSON.stringify(Contracts.to_save(s))))
	check(back.to == c.to and back.load == c.load and back.pay == c.pay and Contracts.from_save(w, { kind = "deliver" }).is_empty(), "a delivery survives saving")
	s.pos = w.map.ports[c.to].pos; w.step()
	check(s.gold == c.pay and s.contract.is_empty() and s.cargo_used() == 0, "a delivery pays on arrival")
	c = give.call(w, home, s, "deliver"); c.left = 0.01; w.step()
	check(s.gold == 0 and s.contract.is_empty(), "too late pays nothing")
	c = give.call(w, home, s, "hunt")
	var o: ShipState = w.ships[c.ship]
	check(o.captain == c.name and o.gear.values().has(c.gear) and w.map.height_at(o.pos) < -6.0, "a named pirate sails with its gear")
	o.last_hit_by = s.id; w._sink(o); w.step()
	check(s.gold >= c.pay and s.gear_owned.get(c.gear, 0) == c.grade, "sinking it pays and gives the gear")
	check(give.call(w, home, s, "help").is_empty(), "helping needs a repair barrel")
	w.carry(s, 0, SimWorld.Barrel.REPAIR)
	c = give.call(w, home, s, "help"); o = w.ships[c.ship]
	var hull := o.hp
	s.in_guns_free = true
	run(w, 12.0)
	check(is_equal_approx(o.hp, hull), "a stricken ship waits and does not mend itself")
	s.pos = o.pos + Vector2(0, 25).rotated(o.heading)
	var t := 0.0
	while not s.contract.is_empty() and t < 60.0:
		s.hp = s.def.hp; s.pos = o.pos + Vector2(0, 25).rotated(o.heading); s.vel = Vector2.ZERO; s.speed = 0.0
		s.in_barrel = SimWorld.Barrel.REPAIR; s.in_throw = Vector2.INF # a tap
		w.step(); t += SimWorld.TICK
	print("  help: hull %.0f of %.0f, pirates near %d, contract %s" % [o.hp, o.def.hp, w.ships.size() - 2, s.contract])
	check(s.gold == c.pay and not o.stricken and c.has("sprung"), "two repair barrels save it (%.0f s), with a pirate about" % t)
	s.in_barrel = -1
	# Escorts: sail beside it. The hull is held up, this is about the way, not the fight.
	var arrived := 0
	var slowest := 0.0
	for i in 5:
		w = SimWorld.new(i + 1); home = w.map.ports[[0, 1, 2, 4, 0][i]] # the League gives escorts
		s = w.add_ship("resolve", ShipState.Faction.PLAYER, home.pos, 0.0, false)
		c = give.call(w, home, s, "escort"); o = w.ships[c.ship]
		t = 0.0
		while not s.contract.is_empty() and t < 600.0:
			o.hp = o.def.hp; s.hp = s.def.hp; s.pos = o.pos + Vector2(0, 40)
			w.step(); w.events.clear(); t += SimWorld.TICK
		arrived += int(s.gold == c.pay); slowest = maxf(slowest, t)
	check(arrived == 5, "%d of 5 escorts arrive, the slowest after %.0f s" % [arrived, slowest])
	s.pos = Vector2(0, 0); w.step()
	for x: ShipState in w.ships.values():
		if x.guest: x.pos = Vector2(600, 600)
	w.step()
	check(not w.ships.values().any(func(x: ShipState) -> bool: return x.guest), "guests leave when nobody is looking")
	# A merchant's goods float.
	o = w.add_ship("marigold", ShipState.Faction.MERCHANT, open_water(w), 0.0, true)
	o.cargo = { Rum = 16 }; w._sink(o)
	for x in w.crates: x.pos = s.pos
	w.step()
	check(int(s.cargo.get("Rum", 0)) == 8 and s.gold > 0, "a sunk merchant leaves goods to fish up")

func _side_tests() -> void:
	var F := ShipState.Faction
	var w := SimWorld.new()
	var spot := open_water(w)
	var s := w.add_ship("resolve", F.PLAYER, spot, 0.0, false)
	var trader := w.add_ship("marigold", F.MERCHANT, spot + Vector2(0, 300), 0.0, false)
	var guard := w.add_ship("resolve", F.PATROL, spot + Vector2(0, -300), 0.0, false)
	var pirate := w.add_ship("resolve", F.PIRATE, spot + Vector2(300, 0), 0.0, false)
	var foes := func() -> Array: return [s.hostile_to(trader), guard.hostile_to(s), pirate.hostile_to(s), pirate.hostile_to(guard), guard.hostile_to(trader)]
	check(foes.call() == [false, false, true, true, false], "true colours: only pirates are enemies")
	s.since_hit = 1.0; s.in_black = true; w.step()
	check(not s.black, "no change of flag in a fight")
	s.since_hit = 60.0; w.step()
	check(s.black and foes.call() == [true, true, true, true, false], "black flag: the League is prey, pirates do not trust you yet")
	s.standing[Towns.FREE] = 25.0
	check(foes.call() == [true, true, false, true, false], "known to the Free Captains: pirates let you be")
	var gold := s.gold
	for i in 3:
		trader = w.add_ship("marigold", F.MERCHANT, spot + Vector2(0, 300), 0.0, true)
		trader.last_hit_by = s.id; trader.since_hit = 0.0; w._sink(trader)
	check(s.outlaw() and s.standing[Towns.FREE] > 40.0 and w.events.any(func(e: Dictionary) -> bool: return e.type == "standing"), "three raids make an outlaw")
	s.in_black = false; s.since_hit = 60.0; w.step()
	check(guard.hostile_to(s) and not s.hostile_to(trader), "patrols hunt an outlaw under any flag")
	var home := w.map.ports[0]
	s.pos = home.pos; s.vel = Vector2.ZERO; s.gold = 5000; s.xp = 9999
	check(not w.in_safe_water(s) and not w.trade(s, "Rum", 5) and not w.buy_gear(s, "long_guns") and not w.buy_ship(s, "bulwark") and not Contracts.take(w, s, home.board[0].id), "a League port deals with no outlaw and gives no shelter")
	var fine := Towns.fine(s)
	check(w.pay_fine(s) and s.gold == 5000 - fine and w.trade(s, "Rum", 5), "a fine of %d g settles it" % fine)
	s.standing = [0.0, 0.0]
	check(home.level == 1 and Gear.sold_at(0, "long_guns", 1) == 2, "a small town has no Master gear")
	s.gold = 5000
	check(w.buy_ship(s, "valiant") and w.buy_ship(s, "resolve"), "but any ship the captain has the XP and gold for")
	s.gold = 5000
	Towns.grow(home, 120.0); run(w, 1.1)
	check(home.level == 2 and Gear.sold_at(0, "long_guns", 2) == 3 and Gear.sold_at(3, "sea_glass", 1) == 0 and Gear.sold_at(3, "sea_glass", 2) == 1, "a grown town has more to sell")
	s.standing[Towns.LEAGUE] = 100.0
	var tier3 := ShipCatalog.by_id("valiant")
	check(w.ship_cost(s, tier3) < int(tier3.cost) * 0.9 and w.buy_ship(s, "valiant"), "friends pay less")
	# How far trade alone brings a town: twelve good trips.
	var to := w.map.ports[2]
	s.setup("resolve"); s.cargo.clear(); s.paid.clear(); s.gold = 100000
	var before: float = to.growth
	Market.deal(home, s, "Rum", 32); Market.deal(to, s, "Rum", -32)
	print("sides: one trip with rum grows Copperhook by %.0f of the 100 it needs" % (to.growth - before))
	# Smuggling.
	w = SimWorld.new(); home = w.map.ports[3]
	s = w.add_ship("resolve", F.PLAYER, home.pos, 0.0, false)
	var c := {}
	for i in 200:
		home.board.clear()
		c = Contracts._make(w, home)
		if c.kind == "smuggle": break
	home.board.append(c)
	check(c.kind == "smuggle" and Towns.side(w.map.ports[c.to]) == Towns.LEAGUE and Contracts.take(w, s, c.id), "the Free Captains offer smuggling into League ports")
	guard = w.ships[c.guard]
	s.pos = guard.pos + Vector2(0, 40); w.step()
	check(w.events.any(func(e: Dictionary) -> bool: return e.type == "watched") and not guard.hostile_to(s), "a patrol looks first")
	s.pos = guard.pos + Vector2(0, 300); run(w, 1.0)
	check(not s.contract.is_empty() and s.cargo_used() > 0, "getting away in time saves the goods")
	for i in 120:
		s.pos = guard.pos + Vector2(0, 40); w.step()
	check(s.contract.is_empty() and s.standing[Towns.LEAGUE] == -8.0 and s.cargo_used() == 0, "staying near loses them")
	# The new ways of the world, for four minutes, with patrols.
	w = SimWorld.new(3); w.populate()
	var sunk := [0, 0, 0, 0]
	for i in 7200:
		w.step()
		for e in w.events:
			if e.type == "sink": sunk[w.ships[e.ship].faction] += 1
		w.events.clear()
	var guards := w.ships.values().filter(func(x: ShipState) -> bool: return x.faction == F.PATROL).size()
	check(guards == 3, "4 min with patrols: %d merchants, %d pirates, %d patrols sunk; growth %s" % [sunk[1], sunk[2], sunk[3], w.map.ports.map(func(p: Dictionary) -> int: return int(p.growth))])

func run_keep(w: SimWorld, ticks: int) -> void:
	for i in ticks: w.step()

func _bank_tests() -> void:
	var w := SimWorld.new()
	var s := w.add_ship("wayfarer", ShipState.Faction.PLAYER, open_water(w), 0.0, false)
	s.gold = 1000; s.xp = 9999
	check(not w.bank_gold(s) and s.gold == 1000, "no bank at sea")
	s.pos = w.map.ports[0].pos; s.vel = Vector2.ZERO; s.speed = 0.0
	check(w.bank_gold(s) and s.gold == 0 and s.bank == 1000 and not w.bank_gold(s), "gold goes into the bank")
	s.gold = 100
	check(w.buy_ship(s, "resolve") and s.gold == 0 and s.bank == 200, "a purchase takes the gold aboard first, then the bank")
	check(not w.buy_ship(s, "bulwark") and s.bank == 200, "and never more than there is")
	check(w.trade(s, "Rum", 1) and s.bank < 200 and s.bank >= 0, "the market is paid from it too")
	s.gold = 100; var held := s.bank
	w._sink(s); w.respawn(s)
	check(s.gold == 50 and s.bank == held, "sinking costs only gold aboard")

func _upgrade_tests() -> void:
	var F := ShipState.Faction
	var w := SimWorld.new()
	var s := w.add_ship("valiant", F.PLAYER, open_water(w), 0.0, false)
	s.gold = 100000; s.xp = 99999
	check(not w.upgrade(s, "Hull"), "no upgrades at sea")
	s.pos = w.map.ports[0].pos; s.vel = Vector2.ZERO; s.speed = 0.0
	var plain := s.def.duplicate()
	for part in Upgrades.PARTS:
		for i in 4: w.upgrade(s, part)
	check(Upgrades.total(s.upgrades) == 12 and not w.upgrade(s, "Keel"), "a tier 3 ship takes three levels of each")
	check(s.def.guns == plain.guns + 1 and s.ready_at[0].size() == s.def.guns and s.loaded(1.0) == plain.guns, "one more cannon a side, and it has to be loaded")
	check(s.def.hp > plain.hp and s.def.ball > plain.ball and s.def.range > plain.range and s.def.reload < plain.reload and s.def.haste < 1.0 and s.def.speed > plain.speed and s.def.turn > plain.turn and s.def.bars == 3, "every number moves")
	print("  tier 3, all levels: %d gold" % (100000 - s.gold))
	# Prices: gentle below tier 6, steep from there.
	var sums := []
	for tier: int in [2, 3, 6]:
		var sum := 0
		for i in Upgrades.top(tier) * 4: sum += Upgrades.cost(tier, i)
		sums.append(sum)
	check(Upgrades.cost(5, 19) < Upgrades.cost(5, 0) * 2.1 and Upgrades.cost(6, 23) > Upgrades.cost(6, 0) * 50, "all levels cost %d, %d and %d gold at tier 2, 3 and 6" % sums)
	# Shield bars stop hits from their own side only.
	run(w, 1.0); s.heading = 0.0; s.shield = [s.full_shield(), s.full_shield()]; s.hp = s.def.hp
	w._damage(s, 50.0, 0.0, 999, false, s.pos + Vector2(0, 30))
	check(s.hp == float(s.def.hp) and s.shield[1] < s.shield[0], "the starboard bars stop a hit from starboard")
	w._damage(s, 50.0, 0.0, 999, true)
	check(s.hp < float(s.def.hp), "fire gets past the bars")
	var hurt := s.hp
	s.shield = [0.0, s.full_shield()]
	w._damage(s, 50.0, 0.0, 999, false, s.pos + Vector2(0, -30))
	check(s.hp < hurt - 30.0, "and so does a hit on the bare side")
	s.since_hit = 0.0; run(w, 4.0); var early := s.shield[0]
	run(w, 24.0)
	check(early == 0.0 and s.shield[0] == s.full_shield(), "the bars come back once it is quiet")
	# Sinking and changing ships.
	s.upgrades = { Hull = 3, Cannons = 1, Crew = 2 }; s.refit(); s.gold = 0
	w._sink(s); w.respawn(s)
	check(s.upgrades == { Hull = 2, Crew = 1 } and s.shield[0] == 0.0, "sinking takes a third of each part, rounded up")
	check(is_equal_approx(s.hp, float(s.def.hp) / 3.0), "the ship is back with a third of its hull")
	run(w, 90.0)
	check(s.hp > float(s.def.hp) * 0.95, "port mends it for free in a minute and a half")
	s.gold = 5000
	check(w.buy_ship(s, "resolve") and s.upgrades.is_empty() and s.def.bars == 0, "another ship starts without upgrades")
	w.upgrade(s, "Sails"); w.upgrade(s, "Sails"); w._sink(s); w.respawn(s)
	check(s.upgrades == { Sails = 2 }, "ships of tier 1 and 2 keep theirs")
	# What they are worth in a fight between equals.
	var wins := 0
	for n in 40:
		if n == 20:
			print("  one level of each wins %d of 20 against an equal ship without" % wins)
			wins = 0
		var most := 1 + n / 20
		var f := SimWorld.new(); f.map.heights.fill(-12.0); f.rng.seed = n + 1
		var a := f.add_ship("valiant", F.PATROL, Vector2.ZERO, n, true)
		var b := f.add_ship("valiant", F.PIRATE, Vector2(70, 0).rotated(n), n * 2.0, true)
		a.upgrades = { Hull = most, Cannons = most, Crew = most, Sails = most }; a.setup("valiant"); a.slots = 0
		for i in 30 * 240:
			f.step(); f.events.clear()
			if not a.alive or not b.alive: break
		wins += int(a.alive and not b.alive)
	print("  two levels of each win %d of 20 against an equal ship without" % wins)
	check(wins >= 12, "upgrades matter")

func _harm_tests() -> void:
	var w := SimWorld.new(); w.map.heights.fill(-12.0)
	var a := w.add_ship("resolve", ShipState.Faction.PLAYER, Vector2.ZERO, 0.0, false)
	var b := w.add_ship("resolve", ShipState.Faction.PIRATE, Vector2(0, 40), 0.0, false)
	a.in_guns_free = true; b.in_guns_free = true; a.since_hit = 0.0; b.since_hit = 0.0
	w.events.clear()
	var told := {}
	var n := 0
	for i in 300:
		w.step()
		for e in w.events:
			if e.type == "harm":
				told[e.ship] = float(told.get(e.ship, 0.0)) + e.amount; n += 1
		w.events.clear()
	var lost := float(b.def.hp) - b.hp
	check(lost > 50.0 and told[b.id] >= lost - 1.0 and told[b.id] < lost * 1.2 and n <= 60, "damage is told in %d events: %.0f of %.0f" % [n, told[b.id], lost])
	b.hp = 5.0; w._damage(b, 900.0, 0.0, a.id); w._tell_harm()
	check(w.events[-1].amount == 5.0 or w.events.any(func(e: Dictionary) -> bool: return e.type == "harm" and is_equal_approx(e.amount, 5.0)), "no more than was left of the hull")

func _salvage_tests() -> void:
	var w := SimWorld.new()
	check(w.bottles.size() == Salvage.BOTTLES and w.bottles.all(func(b: Dictionary) -> bool: return w.map.height_at(b.pos) < -4.9), "bottles drift at sea")
	var s := w.add_ship("resolve", ShipState.Faction.PLAYER, w.bottles[0].pos, 0.0, false)
	w.step()
	check(not s.chart.is_empty() and w.bottles.size() == Salvage.BOTTLES, "a bottle holds a sketch, another drifts in")
	var first: Vector2 = s.chart.pos
	s.pos = w.bottles[0].pos; w.events.clear(); run_keep(w, 5)
	check(s.chart.pos == first and w.events.filter(func(e: Dictionary) -> bool: return e.type == "chart_full").size() == 1, "a second bottle stays in the water, told once")
	Salvage.throw_away(s); w.step()
	check(not s.chart.is_empty() and s.chart.pos != first, "after throwing the sketch away it is picked up")
	var fair := true
	for i in 60:
		var c := Salvage.chart(w)
		var shore := 999.0
		for k in 32:
			for r: float in [10.0, 20.0, 30.0, 40.0, 50.0]:
				if w.map.height_at(c.pos + Vector2.from_angle(TAU * k / 32) * r) > 0.0: shore = minf(shore, r)
		fair = fair and w.map.height_at(c.pos) < -4.0 and shore <= 50.0
	check(fair, "treasure lies off a coast, in water deep enough")
	s.pos = s.chart.pos; s.in_dive = true; s.in_sail = 0; s.vel = Vector2.ZERO; s.speed = 0.0
	run(w, 2.0)
	check(s.dive > 0.4 and s.gold == 0, "diving takes time")
	run(w, 3.0)
	check(s.gold > 100 and s.chart.is_empty() and s.xp == 40, "the chest: %d gold" % s.gold)
	var o := w.add_ship("marigold", ShipState.Faction.MERCHANT, open_water(w), 0.0, true)
	o.cargo = { Rum = 16 }; w._sink(o)
	check(w.wrecks.size() == 1 and w.wrecks[0].cargo.Rum == 8, "a sunk ship leaves a wreck")
	w.crates.clear()
	s.pos = o.pos + Vector2(10, 0); s.speed = 5.0; s.vel = Vector2(5, 0); s.in_dive = true; w.step()
	check(s.dive == 0.0, "no diving under way")
	s.pos = o.pos; s.speed = 0.0; s.vel = Vector2.ZERO
	run(w, 5.0)
	check(w.wrecks.is_empty() and int(s.cargo.get("Rum", 0)) >= 8, "divers bring up goods and gold")
	s.gold = 1000; s.hp = 0.0; w._sink(s)
	var lost := s.pos
	w.respawn(s)
	check(s.gold == 500 and s.cargo.is_empty() and w.wrecks.size() == 1, "your own wreck holds what you lost")
	s.pos = lost; s.in_dive = true; run(w, 5.0)
	check(s.gold == 1000 and int(s.cargo.get("Rum", 0)) >= 8, "and it can be fetched back")
	w._sink(o); run(w, Salvage.WRECK_LIFE + 1.0)
	check(w.wrecks.is_empty(), "wrecks break up in time")

func _wonder_tests() -> void:
	var F := ShipState.Faction
	var sea := func() -> SimWorld:
		var w := SimWorld.new(); w.map.heights.fill(-12.0)
		return w
	var pool := { kind = "whirl", owner = 0, pirate = false, follow = 0, pos = Vector2.ZERO, prev = Vector2.ZERO, radius = 20.0, power = 1.0 }
	# Small ships are pulled in, big ones hardly.
	var drawn := []
	for id: String in ["kestrel", "valiant"]:
		var w: SimWorld = sea.call()
		var s := w.add_ship(id, F.PLAYER, Vector2(14, 0), 0.0, false)
		w.zones.append(pool.merged({ id = 1, left = 5.0 }))
		run(w, 2.0)
		drawn.append(14.0 - s.pos.length())
	check(drawn[0] > 5.0 and drawn[0] > drawn[1] * 1.6 and drawn[1] > 0.5, "a whirlpool pulls a scout %.1f m, a light frigate %.1f m" % drawn)
	var w: SimWorld = sea.call()
	var s := w.add_ship("wayfarer", F.PLAYER, Vector2(10, 0), 0.0, false)
	w.zones.append(pool.merged({ id = 1, left = 30.0 }))
	w.zones.append({ id = 2, kind = "repair", owner = s.id, pirate = false, follow = 0, pos = Vector2(15, 0), prev = Vector2.ZERO, radius = 4.0, left = 30.0, power = 0.0 })
	w.crates.append({ id = 3, pos = Vector2(0, 17), gold = 1, good = "", n = 0, life = 90.0 })
	run(w, 1.0)
	check(s.heading > 0.1, "and turns it")
	check(w.zones[1].pos.y > 2.0 and w.crates.is_empty() or w.crates[0].pos.distance_to(Vector2(0, 17)) > 2.0, "patches and crates go round with it")
	# The worst case: the strong kind a storm makes, from near its middle, in every direction of the wind.
	var slowest := 0.0
	for id: String in ["kestrel", "wayfarer", "marigold", "valiant"]:
		for turn in 6:
			w = sea.call()
			s = w.add_ship(id, F.PLAYER, Vector2(6, 0).rotated(turn), turn * 1.7, false)
			w.zones.append(pool.merged({ id = 1, left = 90.0, radius = Wonders.STORM_RADIUS, power = Wonders.STORM_POWER }, true))
			var t0 := 0.0
			while s.pos.length() < Wonders.STORM_RADIUS and t0 < 60.0:
				s.in_sail = 3
				ShipAI._steer(s, w, s.pos.normalized()); w.step(); t0 += SimWorld.TICK
			slowest = maxf(slowest, t0)
	check(slowest < 20.0, "a captain who steers outward gets out of the strongest one, at worst after %.0f s" % slowest)
	# Slingshot: along the rim with the stream, against the same run without a whirlpool.
	var fast := []
	for there: bool in [false, true]:
		w = sea.call()
		s = w.add_ship("wayfarer", F.PLAYER, Vector2(15, -26), PI / 2.0, false)
		s.in_sail = 3; s.speed = 9.0; s.vel = Vector2(0, 9)
		if there: w.zones.append(pool.merged({ id = 1, left = 30.0 }))
		var most := 0.0
		for i in 150:
			w.step(); most = maxf(most, s.vel.length())
		fast.append(most)
	check(fast[1] > fast[0] * 1.2, "running with the stream slings a ship: %.1f instead of %.1f m/s" % [fast[1], fast[0]])
	# Out of a barrel.
	w = sea.call()
	s = w.add_ship("resolve", F.PLAYER, Vector2.ZERO, 0.0, false)
	var t := w.add_ship("wayfarer", F.PIRATE, Vector2(0, 45), 0.0, false)
	w.carry(s, 0, SimWorld.Barrel.WHIRL); s.in_barrel = SimWorld.Barrel.WHIRL; w.step(); s.in_barrel = -1
	run(w, 2.0)
	check(w.zones.size() == 1 and w.zones[0].kind == "whirl" and t.hp == float(t.def.hp), "a barrel opens one; it does no damage itself")
	run(w, 8.0)
	check(w.zones.is_empty(), "and it closes")
	check(w.danger_between(Vector2(-60, 0), Vector2(60, 0), 5.0) == false, "clear water")
	w.zones.append(pool.merged({ id = 1, left = 30.0 }))
	check(w.danger_between(Vector2(-60, 0), Vector2(60, 0), 5.0), "the computer steers round one")
	# Storms open them, dawn brings fog.
	w = SimWorld.new()
	s = w.add_ship("wayfarer", F.PLAYER, open_water(w), 0.0, false)
	w.time = 330.0; w.hour = 12.0
	var most := 0; var apart := true
	for i in 3000:
		w.step(); w.events.clear()
		most = maxi(most, w.zones.size())
		for z in w.zones: apart = apart and z.kind == "whirl" and z.pos.distance_to(w.map.nearest_port(z.pos).pos) > 125.0
	check(most > 0 and most <= Wonders.STORM_WHIRLS and apart, "a storm opens %d whirlpools at once, off the ports" % most)
	w = SimWorld.new(); w.time = 0.0; w.hour = 4.9
	s = w.add_ship("wayfarer", F.PLAYER, open_water(w), 0.0, false)
	most = 0
	for i in 2400: w.step(); w.events.clear(); most = maxi(most, w.zones.size())
	check(most > 0 and most <= Wonders.BANKS and w.zones.all(func(z: Dictionary) -> bool: return z.kind == "fog"), "dawn brings %d fog banks" % most)
	# The ghost ship.
	w = SimWorld.new(); w.time = 330.0; w.hour = 22.0
	s = w.add_ship("wayfarer", F.PLAYER, open_water(w), 0.0, false)
	run(w, 1.2)
	var ghosts := w.ships.values().filter(func(x: ShipState) -> bool: return x.ghost)
	check(ghosts.size() == 1 and not w.can_see(s, ghosts[0]) and w.can_see(ghosts[0], s), "a ghost ship on a storm night, seen only from near")
	s.black = true; s.in_black = true; s.standing[Towns.FREE] = 90.0
	check(ghosts[0].hostile_to(s), "it honours no flag")
	w.hour = 12.0; run(w, 1.2)
	check(not w.ships.has(ghosts[0].id), "and is gone by day")
	w.hour = 22.0; run(w, 1.2)
	var again := w.ships.values().filter(func(x: ShipState) -> bool: return x.ghost)
	check(again.size() == 1, "back the next night")
	again[0].last_hit_by = s.id; w._sink(again[0])
	check(Gear.ITEMS[w.wrecks[-1].gear].place == "Charm" and w.wrecks[-1].gold > 300, "its wreck holds a charm")
	run(w, 9.5)
	check(not w.ships.values().any(func(x: ShipState) -> bool: return x.ghost), "once a night is enough")
	# How often: a day of play in seconds, counted over ten days.
	var nights := 0; var was := false
	w = SimWorld.new()
	for i in 7800:
		w.time += 1.0; w.hour = fposmod(w.hour + 24.0 / SimWorld.DAY * (2.0 if w.hour > 20.0 or w.hour < 5.0 else 0.85), 24.0)
		w.storm = smoothstep(0.55, 0.92, 0.5 + 0.5 * sin(w.time * 0.0105 - 1.9))
		var now := Wonders.ghost_time(w)
		nights += int(now and not was); was = now
	print("wonders: %d storm nights in %.0f minutes" % [nights, 7800 / 60.0])
	# The one who sank you.
	w = SimWorld.new()
	s = w.add_ship("resolve", F.PLAYER, open_water(w), 0.0, false)
	var foe := w.add_ship("resolve", F.PIRATE, open_water(w) + Vector2(60, 0), 0.0, true)
	s.gold = 1000; s.cargo = { Rum = 20 }; s.last_hit_by = foe.id; s.since_hit = 0.0
	w._sink(s); w.respawn(s)
	check(s.rival == foe.id and foe.captain != "" and foe.loot.cargo.Rum == 10 and foe.loot.gold == 250 and w.wrecks[-1].cargo.Rum == 10 and s.gold == 500, "a pirate who sinks you takes half")
	foe.last_hit_by = s.id; foe.since_hit = 0.0; w._sink(foe)
	check(s.rival == 0 and s.gold == 500 + 200 and w.wrecks[-1].cargo.Rum == 10 and w.wrecks[-1].gold >= 250, "sinking them pays a bounty, and the goods lie in their wreck")

func _init() -> void:
	var part := OS.get_cmdline_user_args()
	var all := not ("trade" in part or "ship" in part or "fight" in part) # three parts, to run side by side
	if all or "trade" in part:
		_trade_tests()
		_contract_tests()
		_side_tests()
	if all or "ship" in part:
		_salvage_tests()
		_wonder_tests()
		_harm_tests()
		_bank_tests()
		_upgrade_tests()
	if all or "fight" in part:
		_fight_tests()
	print("%d failed" % fails)
	quit(1 if fails else 0)

func _fight_tests() -> void:
	# Server cost. First of all: Windows slows a windowless process down after about ten seconds.
	var w := SimWorld.new()
	w.map.heights.fill(-10.0)
	for i in 100:
		var gunner := w.add_ship("valiant", ShipState.Faction.PLAYER if i % 2 else ShipState.Faction.PIRATE, Vector2(-600 + (i / 2) * 24.0, (i % 2) * 60.0), 0.0, false)
		gunner.hp = 1e9; gunner.in_fire_port = true; gunner.in_fire_starboard = true
	var spent := 0
	var worst := 0
	var most := 0
	for i in 60:
		var t1 := Time.get_ticks_usec()
		w.step()
		t1 = Time.get_ticks_usec() - t1
		spent += t1; worst = maxi(worst, t1); most = maxi(most, w.shots.size())
		w.events.clear()
	print("bench: 100 frigates firing both sides, %d balls: %.1f ms per tick, worst %.1f" % [most, spent / 60000.0, worst / 1000.0])
	for n: int in [20, 100]:
		w = SimWorld.new()
		while w.ships.size() < n:
			w._spawn_npc(ShipState.Faction.PIRATE if w.ships.size() % 2 else ShipState.Faction.MERCHANT)
		var t0 := Time.get_ticks_usec()
		for i in 300:
			w.step()
		print("bench: %3d ships  %.2f ms per tick (budget 33 ms)" % [n, (Time.get_ticks_usec() - t0) / 300000.0])

	check(ShipCatalog.all().size() == 33 and ShipCatalog.playable().size() == 10, "catalog: 33 ships, 10 playable")
	check(ShipCatalog.tier_for_xp(0) == 1 and ShipCatalog.tier_for_xp(500) == 3 and ShipCatalog.tier_for_xp(99999) == 7, "XP unlocks tiers")
	check(Sailing.efficiency(45, 0.0) > Sailing.efficiency(45, 1.0), "fore-and-aft rigs point higher")
	check(Sailing.efficiency(180, 1.0) > Sailing.efficiency(180, 0.0), "square rigs run faster")

	w = SimWorld.new()
	var s := w.add_ship("wayfarer", ShipState.Faction.PLAYER, open_water(w), w.wind_to, false)
	s.in_sail = 3
	run(w, 6.0)
	var down := s.speed
	s.pos = open_water(w); s.heading = w.wind_to + PI; s.speed = 0.0
	run(w, 6.0)
	check(down > s.speed * 1.8 and s.speed > 1.0, "downwind %.1f beats upwind %.1f, never stuck" % [down, s.speed])
	s.pos = open_water(w); s.heading = 0.0; s.in_rudder = 1.0
	run(w, 1.0)
	check(s.heading > 0.2, "positive rudder turns to starboard")

	# Sail straight at the first island: must stop at the coast.
	s.in_rudder = 0.0
	var isl: Vector2 = w.map.islands[0].pos
	s.pos = isl + Vector2(200, 0); s.vel = Vector2.ZERO
	for i in 900:
		s.heading = (isl - s.pos).angle(); w.step()
	check(w.map.height_at(s.pos) < 0.0 and s.pos.distance_to(isl) < 190.0, "islands stop ships")

	# Broadside against a sitting target.
	w = SimWorld.new()
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, open_water(w), 0.0, false)
	var t := w.add_ship("wayfarer", ShipState.Faction.PIRATE, s.pos + Vector2(0, 40), 0.0, false)
	s.in_fire_starboard = true
	run(w, 2.0)
	check(t.hp < float(t.def.hp) and s.hp == float(s.def.hp), "starboard broadside hits (%.0f/%d)" % [t.hp, t.def.hp])
	check(s.loaded(1.0) == 0 and s.loaded(-1.0) == 4, "sides reload separately")
	run(w, 90.0)
	check(not t.alive and s.xp > 0, "sinking gives XP")
	check(w.crates.size() == 0, "player-type wreck drops no crates")

	# Gunners lead, so a moving target is no safer than a still one until it turns.
	var rate := func(dist: float, speed: float) -> float:
		var hits := 0
		for i in 12:
			var q := SimWorld.new(i)
			var me := q.add_ship("wayfarer", ShipState.Faction.PLAYER, open_water(q), 0.0, false)
			var it := q.add_ship("wayfarer", ShipState.Faction.PIRATE, me.pos + Vector2(0, dist), 0.0, false)
			for k in 60:
				it.vel = Vector2(speed, 0); it.speed = speed; it.heading = 0.0; it.in_rudder = 0.0; it.in_sail = 0
				me.in_fire_starboard = k == 0
				q.step()
				for e in q.events:
					if e.type == "hit": hits += 1
				q.events.clear()
		return hits / (12.0 * float(ShipCatalog.by_id("wayfarer").guns))
	var r := { still = rate.call(60.0, 0.0), near = rate.call(25.0, 7.0), fast = rate.call(65.0, 11.0) }
	print("hit rate: still 60 m %.0f%%, slow 25 m %.0f%%, fast 65 m %.0f%%" % [r.still * 100, r.near * 100, r.fast * 100])
	check(r.still > 0.6 and r.near > 0.6 and r.fast > 0.5, "gunners hit still, near and fast ships")
	w = SimWorld.new()
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, open_water(w), 0.0, false)
	t = w.add_ship("wayfarer", ShipState.Faction.PIRATE, s.pos + Vector2(40, 40), 0.0, false)
	check(w.auto_target(s, 1.0) == null, "no auto target outside the guns' swing")
	t.pos = s.pos + Vector2(10, 40)
	check(w.auto_target(s, 1.0) == t and w.auto_target(s, -1.0) == null, "auto target is on the right side")

	var far_one := w.add_ship("wayfarer", ShipState.Faction.PIRATE, s.pos + Vector2(-10, 60), 0.0, false)
	s.in_target = far_one.id
	check(w.auto_target(s, 1.0) == far_one, "auto-aim prefers the picked ship over a nearer one")
	far_one.pos = s.pos + Vector2(60, 5)
	check(w.auto_target(s, 1.0) == t, "and falls back to the nearest while the picked one is out of arc")
	w.ships.erase(far_one.id)

	w.map.heights.fill(-10.0)
	# Guns load and bear one by one.
	var big := w.add_ship("majesty", ShipState.Faction.PLAYER, open_water(w) + Vector2(0, -200), 0.0, false)
	var side_guns: int = big.def.guns
	big.in_aim = big.pos + Vector2.from_angle(PI / 2.0 - 0.62) * 60.0
	big.in_fire_starboard = true
	w.step()
	big.in_fire_starboard = false
	var kept := big.loaded(1.0)
	check(kept > 0 and kept < side_guns and big.reload_left(1.0, 0) == 0.0 and big.reload_left(1.0, side_guns - 1) > 0.0, "at the edge of the arc only the bow guns fire (%d of %d stay loaded)" % [kept, side_guns])
	big.in_aim = big.pos + Vector2(0, 60)
	run(w, float(big.def.reload) * 0.5)
	big.in_fire_starboard = true
	var per_second: Array[int] = []
	for sec in 20:
		w.events.clear()
		run(w, 1.0)
		per_second.append(w.events.filter(func(e: Dictionary) -> bool: return e.type == "cannon" and e.ship == big.id).size())
	big.in_fire_starboard = false
	var shots_fired: int = per_second.reduce(func(a: int, b: int) -> int: return a + b)
	check(shots_fired >= side_guns * 2 and shots_fired <= side_guns * 3 + 1, "fire at will keeps the normal rate (%d shots in 20 s) %s" % [shots_fired, per_second])
	w.ships.erase(big.id)

	# Guns that fire by themselves.
	w = SimWorld.new()
	w.map.heights.fill(-10.0)
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, Vector2.ZERO, 0.0, false)
	t = w.add_ship("wayfarer", ShipState.Faction.PIRATE, Vector2(60, 5), 0.0, false)
	var friend := w.add_ship("wayfarer", ShipState.Faction.MERCHANT, Vector2(0, -40), 0.0, false)
	s.in_guns_free = true
	run(w, 1.0)
	check(s.loaded(1.0) == 4 and s.loaded(-1.0) == 4, "free guns wait: nobody in the arc, friends ignored")
	t.pos = Vector2(0, 40); t.vel = Vector2.ZERO
	run(w, 1.0)
	check(s.loaded(1.0) == 0 and s.loaded(-1.0) == 4, "free guns fire by themselves, on the target's side only")
	s.in_guns_free = false
	run(w, 8.0)
	check(s.loaded(1.0) == 4, "holding fire keeps them loaded")
	w.grant(s, 500, 200); w.grant(s, -9999, 0)
	check(s.gold == 0 and s.xp == 200, "admin grants, never below zero")
	friend.alive = false

	# Barrels: thrown any way, also where no gun bears.
	w = SimWorld.new()
	w.map.heights.fill(-10.0)
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, Vector2.ZERO, 0.0, false)
	t = w.add_ship("wayfarer", ShipState.Faction.PIRATE, Vector2(-40, 0), 0.0, false)
	var pal := w.add_ship("wayfarer", ShipState.Faction.MERCHANT, Vector2(-40, 7), 0.0, false)
	s.slots = 4
	s.in_barrel = 0
	w.step()
	check(s.barrel_cd[0] > 13.0, "a barrel can be thrown astern without aiming")
	run(w, 2.0)
	check(t.hp < float(t.def.hp) - 90.0 and pal.hp == float(pal.def.hp), "explosion: %.0f damage to the enemy, none to a friend" % (float(t.def.hp) - t.hp))
	check(t.pos.distance_to(Vector2(-40, 0)) > 1.0 or t.vel.length() > 0.5, "and it shoves the ship (%.1f m)" % t.pos.distance_to(Vector2(-40, 0)))
	s.in_barrel = 0
	run(w, 1.0)
	check(w.shots.is_empty(), "no second barrel before it is ready")
	t.pos = Vector2(-200, 0); t.vel = Vector2.ZERO; t.speed = 0.0
	s.barrel_cd[0] = 0.0
	w.step()
	check(s.barrel_cd[0] == 0.0, "nobody in reach: the barrel is kept")
	t.pos = Vector2(-40, 0); t.hp = t.def.hp
	s.in_barrel = 1; s.in_throw = t.pos
	run(w, 1.5)
	s.in_barrel = -1
	check(w.zones.size() == 1, "fire barrel leaves a burning patch")
	var lit: Vector2 = w.zones[0].pos
	run(w, 4.0)
	check(t.hp < float(t.def.hp) - 50.0 and pal.hp < float(pal.def.hp) and t.sail_hp < 0.95, "fire burns hull and sails, friends too (%.0f, %.0f)" % [float(t.def.hp) - t.hp, float(pal.def.hp) - pal.hp])
	check((w.zones[0].pos - lit).dot(Vector2.from_angle(w.wind_to)) > 3.0, "the patch drifts downwind")
	t.pos = Vector2(200, 0); pal.pos = Vector2(200, 60)
	run(w, 1.0)
	check(t.burn > 0.0, "a ship burns on after leaving")
	run(w, 6.0)
	check(w.zones.is_empty() and t.burn <= 0.0, "fire goes out")
	pal.hp = 1.0; s.xp = 0
	w._damage(pal, 5.0, 0.0, s.id, true)
	check(not pal.alive and s.xp == 0 and w.crates.is_empty(), "burning a friend pays nothing")
	# A chasing pirate goes round a fire dropped in its way.
	w = SimWorld.new()
	w.map.heights.fill(-10.0)
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, Vector2(200, 0), 0.0, false)
	t = w.add_ship("wayfarer", ShipState.Faction.PIRATE, Vector2(50, 0), 0.0, true)
	t.speed = 10.0; t.vel = Vector2(10, 0); w.wind_to = 0.0
	w.zones.append({ id = 9999, kind = "fire", owner = s.id, pos = Vector2(120, 0), prev = Vector2(120, 0), radius = 11.0, left = 60.0, power = 15.0 })
	run(w, 12.0)
	check(t.hp == float(t.def.hp) and t.pos.x > 100.0, "AI steers round fire (now at %.0f, %.0f)" % [t.pos.x, t.pos.y])

	# Slots.
	check([1, 2, 3, 4, 5, 7].map(ShipState.slots_for_tier) == [1, 1, 2, 2, 3, 3], "barrel slots by tier")
	w = SimWorld.new()
	w.map.heights.fill(-10.0)
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, Vector2.ZERO, 0.0, false)
	s.in_barrel = SimWorld.Barrel.FOG
	run(w, 1.0)
	check(w.zones.is_empty() and s.barrel_cd[SimWorld.Barrel.FOG] == 0.0, "a barrel that is not aboard cannot be thrown")
	check(not w.pick_barrel(s, 0, SimWorld.Barrel.FOG), "barrels are chosen in port only")
	s.pos = w.map.ports[0].pos
	check(w.pick_barrel(s, 0, SimWorld.Barrel.FOG) and s.carried() == [3] and not w.pick_barrel(s, 1, 0), "choosing works in port, for slots the ship has")
	s.setup("valiant")
	check(s.slots == 2 and s.carried() == [3, 1], "a bigger ship keeps the choice and adds a slot")

	# Repair: mends friends inside, puts out burning ships and patches.
	w = SimWorld.new()
	w.map.heights.fill(-10.0)
	s = w.add_ship("valiant", ShipState.Faction.PLAYER, Vector2.ZERO, 0.0, false)
	pal = w.add_ship("wayfarer", ShipState.Faction.MERCHANT, Vector2(0, 9), 0.0, false)
	t = w.add_ship("wayfarer", ShipState.Faction.PIRATE, Vector2(0, -9), 0.0, false)
	for o: ShipState in [s, pal, t]:
		o.hp = float(o.def.hp) * 0.5; o.since_hit = 0.0
	s.slots = 4; s.burn = 60.0; s.burn_rate = 1.0; s.in_guns_free = false
	s.in_barrel = SimWorld.Barrel.REPAIR
	run(w, 1.0)
	s.in_barrel = -1
	check(w.zones.size() == 1 and s.mending and s.burn == 0.0, "a repair barrel lands on your own ship and puts out the fire aboard")
	w.zones.append({ id = 9998, kind = "fire", owner = t.id, pirate = true, pos = Vector2(20, 0), prev = Vector2(20, 0), radius = 11.0, left = 8.0, power = 5.0 })
	run(w, 2.0)
	check(w.zones.size() == 1, "and a burning patch it touches")
	run(w, 5.0)
	check(s.hp > float(s.def.hp) * 0.70 and s.hp < float(s.def.hp) * 0.78 and pal.hp > float(pal.def.hp) * 0.70, "mends about a quarter of the hull (%.0f%%, friend %.0f%%)" % [s.hp / float(s.def.hp) * 100.0, pal.hp / float(pal.def.hp) * 100.0])
	check(t.hp < float(t.def.hp) * 0.51 and not s.mending, "not an enemy's, and it ends")

	# Fog: hides both ways.
	w = SimWorld.new()
	w.map.heights.fill(-10.0)
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, Vector2.ZERO, 0.0, false)
	t = w.add_ship("wayfarer", ShipState.Faction.PIRATE, Vector2(0, 55), 0.0, false)
	s.in_guns_free = true; s.in_target = t.id; s.slots = 4
	var bank := func(at: Vector2) -> Dictionary:
		var z := { id = 9997, kind = "fog", owner = s.id, pirate = false, pos = at, prev = at, radius = 22.0, left = 10.0, power = 0.0 }
		w.zones = [z]
		return z
	bank.call(Vector2(0, 28))
	run(w, 1.0)
	check(not w.can_see(s, t) and not w.can_see(t, s) and s.loaded(1.0) == 4 and w.nearest_enemy(s, 200.0) == null, "no shots, no aim through fog")
	bank.call(t.pos)
	check(not w.can_see(s, t), "nor into it")
	bank.call(Vector2(0, -60))
	check(w.can_see(s, t), "fog elsewhere hides nobody")
	bank.call(Vector2(0, 10)); t.pos = Vector2(0, 18)
	check(w.can_see(s, t), "close by, ships see each other in fog")
	t.pos = Vector2(0, 55)
	var mist: Dictionary = bank.call(Vector2(0, 28))
	s.in_barrel = SimWorld.Barrel.EXPLOSIVE; s.in_throw = Vector2(0, 28); s.in_guns_free = false
	run(w, 2.5)
	check(w.zones.is_empty(), "an explosion blows fog away")
	s.in_barrel = -1
	mist = bank.call(Vector2(0, 28))
	w.zones.append({ id = 9996, kind = "fire", owner = s.id, pirate = false, pos = Vector2(0, 28), prev = Vector2.ZERO, radius = 11.0, left = 8.0, power = 5.0 })
	run(w, 3.0)
	check(w.zones.size() == 1 and w.zones[0].kind == "fire", "fire burns fog off")
	mist = bank.call(Vector2(0, 28)); w.time = (PI * 0.5 + 1.9) / 0.0105
	run(w, 4.0)
	check(mist.left < 3.0, "a storm thins fog twice as fast")

	# AI and barrels.
	w = SimWorld.new()
	w.map.heights.fill(-10.0)
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, Vector2.ZERO, 0.0, false)
	t = w.add_ship("wayfarer", ShipState.Faction.PIRATE, Vector2(-90, 0), 0.0, true)
	run(w, 2.0)
	check(t.ai_target == s.id, "a pirate picks up the chase")
	w.zones = [{ id = 9995, kind = "fog", owner = s.id, pirate = false, pos = Vector2(0, 0), prev = Vector2.ZERO, radius = 22.0, left = 60.0, power = 0.0 }]
	w.step()
	var last := t.ai_seen
	s.pos = Vector2(150, 90); s.since_hit = -99.0; w.zones[0].left = 30.0 # slipped away, and not into port
	w.zones[0].pos = Vector2(75, 45); w.zones[0].radius = 60.0
	var closest := 999.0
	for i in 450:
		w.step(); closest = minf(closest, t.pos.distance_to(last))
	check(t.ai_target == 0 and closest < 40.0, "it loses you in fog, looks where you were and gives up (%.0f m)" % closest)
	w = SimWorld.new()
	w.map.heights.fill(-10.0)
	var threw := {}
	for kind in 4:
		var trader := kind == SimWorld.Barrel.FOG
		var spot := Vector2(-500 + kind * 330.0, 0)
		var npc := w.add_ship("resolve", ShipState.Faction.MERCHANT if trader else ShipState.Faction.PIRATE, spot, 0.0, true)
		w.carry(npc, 0, kind); npc.slots = 1
		var prey := w.add_ship("bulwark", ShipState.Faction.PIRATE if trader else ShipState.Faction.PLAYER, spot + Vector2(0, 45), 0.0, false)
		if kind == SimWorld.Barrel.REPAIR: npc.hp = float(npc.def.hp) * 0.4
		threw[npc.id] = 0
		prey.hp = 1e6
	for i in 600:
		w.step()
		for e in w.events:
			if e.type == "throw": threw[e.ship] += 1
		w.events.clear()
	check(threw.values().min() >= 1, "NPCs throw all four kinds when it fits %s" % [threw.values()])

	# Ramming. `me` sails at `speed` along +x into a ship lying `turn` radians across.
	var ram := func(me: String, it: String, speed: float, turn: float, dash: bool, off := Vector2.ZERO) -> Dictionary:
		var q := SimWorld.new()
		q.map.heights.fill(-10.0)
		q.wind_to = 0.0
		var x := q.add_ship(me, ShipState.Faction.PLAYER, Vector2.ZERO, 0.0, false)
		var y := q.add_ship(it, ShipState.Faction.PIRATE, Vector2(30, 0) + off, turn, false)
		x.speed = speed; x.vel = Vector2(speed, 0); x.in_sail = 3
		if dash:
			x.barrels = [4, 0, 1, 2, 3, 5] as Array[int]; x.in_barrel = 4
			y.pos.x = 55.0
		var turned := y.heading
		var hits := 0
		for i in 120:
			q.step()
			for e in q.events: hits += int(e.type == "ram")
			q.events.clear()
		return { given = float(y.def.hp) - y.hp, taken = float(x.def.hp) - x.hp, share = 1.0 - y.hp / float(y.def.hp), turned = absf(angle_difference(turned, y.heading)), moved = y.pos.x, hits = hits, dash = x.dash, shiver = x.shiver, speed = x.speed }
	var side: Dictionary = ram.call("wayfarer", "wayfarer", 10.0, PI / 2.0, false)
	check(side.given > 40.0 and side.given < 160.0 and side.taken < side.given * 0.75 and side.taken > 0.0, "a ram into the side: %.0f given, %.0f taken" % [side.given, side.taken])
	check(side.moved > 32.0, "it shoves the other ship along (to %.0f m)" % side.moved)
	var slow: Dictionary = ram.call("wayfarer", "wayfarer", 4.0, PI / 2.0, false)
	check(slow.given < side.given * 0.8, "slower does less (%.0f)" % slow.given)
	var brush: Dictionary = ram.call("wayfarer", "wayfarer", 10.0, 0.35, false, Vector2(0, 6))
	check(brush.given < side.given * 0.35, "a glancing touch does little (%.0f)" % brush.given)
	var aft: Dictionary = ram.call("wayfarer", "wayfarer", 10.0, PI / 2.0, false, Vector2(0, 6))
	check(aft.turned > 0.25, "struck near an end, the ship is swung round (%.2f rad)" % aft.turned)
	var rush: Dictionary = ram.call("kestrel", "wayfarer", 12.0, PI / 2.0, true)
	check(rush.share > 0.3 and rush.share <= 0.61 and rush.shiver == 0.0 and rush.hits == 1, "a scout at Ramming Speed takes %.0f%% of a warship's hull, losing %.0f" % [rush.share * 100.0, rush.taken])
	var crush: Dictionary = ram.call("valiant", "kestrel", 12.0, PI / 2.0, true)
	check(crush.share <= 0.61, "no ship dies of one ram (%.0f%%)" % (crush.share * 100.0))
	w = SimWorld.new()
	w.map.heights.fill(-10.0)
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, Vector2.ZERO, w.wind_to + PI, false)
	pal = w.add_ship("wayfarer", ShipState.Faction.MERCHANT, Vector2(300, 0), 0.0, false)
	s.barrels = [4, 0, 1, 2, 3, 5] as Array[int]; s.in_barrel = 4
	run(w, 3.0)
	s.in_barrel = -1
	check(s.dash > 0.0 and s.speed > float(s.def.speed) * 0.9, "Ramming Speed works against the wind too (%.1f)" % s.speed)
	run(w, 2.0)
	check(s.dash == 0.0 and s.shiver > 1.0, "hitting nobody makes the sails shiver")
	run(w, 3.0)
	check(s.shiver == 0.0 and s.barrel_cd[4] > 10.0, "for a while")
	s.pos = Vector2(280, 0); s.heading = 0.0; s.speed = 10.0; s.vel = Vector2(10, 0); s.in_sail = 3
	pal.pos = Vector2(300, 0); pal.heading = PI / 2.0
	run(w, 4.0)
	check(pal.hp == float(pal.def.hp) and s.hp == float(s.def.hp), "friends only bump")
	# A pirate with the skill lines up, charges, and can be dodged.
	var struck := { still = 0, dodging = 0 }
	for how: String in struck:
		for i in 8:
			w = SimWorld.new(i)
			w.map.heights.fill(-10.0)
			s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, Vector2.ZERO, i * 0.8, false)
			t = w.add_ship("sandpiper", ShipState.Faction.PIRATE, Vector2(70, 0).rotated(i * 1.7), 0.0, true)
			w.carry(t, 0, 4); t.slots = 1
			s.in_sail = 3 if how == "dodging" else 0
			var hit := false
			for k in 900:
				s.hp = s.def.hp; t.hp = t.def.hp
				if how == "dodging" and t.dash > 0.0: s.in_rudder = 1.0
				w.step()
				for e in w.events: hit = hit or e.type == "ram" and e.ship == t.id
				w.events.clear()
				if t.shiver > 0.0: break
			struck[how] += int(hit)
	check(struck.still >= 5 and struck.dodging < struck.still, "pirates ram: %d of 8 on a still ship, %d of 8 on one that dodges" % [struck.still, struck.dodging])

	# Gear: what the numbers become, buying and fitting.
	check(Gear.ITEMS.size() == 19 and Gear.ITEMS.values().all(func(i: Dictionary) -> bool: return i.place in Gear.PLACES), "19 items in six places")
	var fitted := func(id: String, ship := "resolve") -> Dictionary:
		return Gear.fit(ShipCatalog.by_id(ship), { Gear.ITEMS[id].place: id }, { id: Gear.top_grade(id) })
	var plain := ShipCatalog.by_id("resolve")
	var same: Dictionary = Gear.fit(plain, {}, {})
	check(plain.keys().all(func(k: String) -> bool: return same[k] == plain[k]) and not plain.has("anchor"), "no gear changes nothing, and the catalog is never touched")
	var dull := Gear.ITEMS.keys().filter(func(id: String) -> bool: return fitted.call(id) == same)
	check(dull.is_empty(), "every item changes something %s" % [dull])
	check(is_equal_approx(fitted.call("oak_ribs").hp, roundf(plain.hp * 1.05)) and is_equal_approx(fitted.call("quick_crews").reload, plain.reload * 0.95) and is_equal_approx(fitted.call("heavy_shot").range, plain.range * 0.94), "hull, loading and range follow the item")
	var best := 0.0
	for gun: String in ["quick_crews", "heavy_shot"]:
		var d: Dictionary = Gear.fit(plain, { Guns = gun, Hull = "oak_ribs" }, { gun: 3, "oak_ribs": 3 })
		best = maxf(best, d.hp * d.ball / d.reload / (plain.hp * plain.ball / plain.reload) - 1.0)
	check(best < 0.22, "the strongest guns and hull are worth %.0f%%" % (best * 100.0))
	w = SimWorld.new()
	s = w.add_ship("resolve", ShipState.Faction.PLAYER, w.map.ports[0].pos, 0.0, false)
	s.gold = 3000
	check(not w.buy_gear(s, "fog_bell") and w.buy_gear(s, "oak_ribs") and s.gold == 2750 and s.gear.Hull == "oak_ribs", "a port sells plain gear, and an empty place gets it")
	check(not w.buy_gear(s, "oak_ribs"), "better grades only where they are made")
	check(w.buy_gear(s, "long_guns") and w.buy_gear(s, "long_guns") and not w.buy_gear(s, "long_guns"), "Master grade waits for the town to grow")
	w.map.ports[0].level = 2
	check(w.buy_gear(s, "long_guns") and not w.buy_gear(s, "long_guns") and s.gold == 2750 - 1800, "grades cost the difference")
	s.hp = float(s.def.hp) * 0.5
	check(w.fit_gear(s, "oak_ribs") and s.def.hp == plain.hp and is_equal_approx(s.hp, float(s.def.hp) * 0.5) and w.fit_gear(s, "oak_ribs"), "taking a hull item off keeps the share of damage")
	s.gear_owned.quartermaster = 3; w.fit_gear(s, "quartermaster"); s.cargo = { Sugar = int(s.def.cargo) }
	check(not w.fit_gear(s, "quartermaster") and s.gear.Officer == "quartermaster", "the quartermaster stays while the hold needs it")
	s.setup("kestrel")
	check(s.def.range > float(ShipCatalog.by_id("kestrel").range) and s.gear.size() == 3, "gear moves to the next ship")
	w.respawn(s)
	check(s.gear.size() == 3 and s.gear_owned.size() == 3, "and is not lost with a ship")
	s.pos = Vector2(0, 0)
	check(not w.fit_gear(s, "oak_ribs") and not w.buy_gear(s, "spritsail"), "only in port")

	# Gear at sea. Each case: one ship with the item, one without.
	var with := func(id: String, q: SimWorld, at: Vector2, heading: float) -> ShipState:
		var x := q.add_ship("resolve", ShipState.Faction.PLAYER, at, heading, false)
		if id != "":
			x.gear_owned[id] = Gear.top_grade(id); x.gear[Gear.ITEMS[id].place] = id; x.refit(); x.hp = x.def.hp
		return x
	var sea := func() -> SimWorld:
		var q := SimWorld.new()
		q.map.heights.fill(-10.0)
		return q
	w = sea.call()
	check(w.top_speed(with.call("studding_sails", w, Vector2.ZERO, w.wind_to), true) > w.top_speed(with.call("", w, Vector2.ZERO, w.wind_to), true) * 1.07, "studding sails: faster downwind")
	check(is_equal_approx(w.top_speed(with.call("studding_sails", w, Vector2.ZERO, w.wind_to + PI), true), w.top_speed(with.call("", w, Vector2.ZERO, w.wind_to + PI), true)), "and only there")
	var swung := []
	for id: String in ["", "bow_anchor"]:
		w = sea.call()
		s = with.call(id, w, Vector2.ZERO, 0.0)
		s.speed = 10.0; s.in_sail = 3; s.in_rudder = 1.0; s.in_anchor = true
		run(w, 1.5)
		swung.append([s.heading, s.speed])
	check(swung[1][0] > swung[0][0] * 1.7 and swung[1][1] < swung[0][1], "bow anchor: swings %.1f instead of %.1f rad, and loses way (%.1f, %.1f m/s)" % [swung[1][0], swung[0][0], swung[1][1], swung[0][1]])
	var burnt := []
	for id: String in ["", "wet_hides", "sea_glass"]:
		w = sea.call()
		s = with.call(id, w, Vector2.ZERO, 0.0)
		w.zones = [{ id = 9990, kind = "fire", owner = s.id, pirate = true, pos = Vector2.ZERO, prev = Vector2.ZERO, radius = 11.0, left = 8.0, power = 20.0 }]
		run(w, 4.0)
		burnt.append(float(s.def.hp) - s.hp)
	check(is_equal_approx(burnt[1], burnt[0] * 0.5) and not w.zones.size(), "wet hides halve fire (%.0f, %.0f), sea glass puts it out" % [burnt[0], burnt[1]])
	w = sea.call()
	s = with.call("fire_chain", w, Vector2.ZERO, 0.0); s.slots = 5; s.in_barrel = 1; s.in_throw = Vector2(50, 0)
	run(w, 1.5)
	check(w.zones.size() == 3 and absf(w.zones[0].pos.y - w.zones[2].pos.y) > 20.0, "fire chain: three patches across the throw")
	w = sea.call()
	s = with.call("fog_bell", w, Vector2.ZERO, w.wind_to + PI); s.slots = 5; s.in_barrel = 3; s.in_sail = 3
	run(w, 1.0); s.in_barrel = -1; run(w, 6.0)
	check(w.zones.size() == 1 and w.zones[0].pos.distance_to(s.pos) < 3.0, "fog bell: the fog comes along")
	w = sea.call()
	s = with.call("alchemist", w, Vector2.ZERO, 0.0); s.slots = 5; s.in_barrel = 2
	run(w, 7.3)
	check(w.zones.size() == 1, "alchemist: patches last longer")
	w = sea.call()
	s = with.call("carpenter", w, Vector2.ZERO, 0.0); s.hp = 100.0
	for i in 300: s.since_hit = 0.0; w.step()
	check(absf(s.hp - 100.0 - float(s.def.hp) * 0.16 / 6.0) < 1.0, "carpenter: mends in a fight")
	w = sea.call()
	s = with.call("master_gunner", w, Vector2.ZERO, 0.0)
	t = w.add_ship("wayfarer", ShipState.Faction.PIRATE, Vector2.from_angle(PI / 2.0 - 0.66) * 45.0, 0.0, false)
	check(w.auto_target(s, 1.0) == t and w.auto_target(with.call("", w, Vector2.ZERO, 0.0), 1.0) == null, "master gunner: guns swing wider")
	s = with.call("storm_canvas", w, Vector2(0, -200), 0.0); w._damage(s, 1.0, 0.4, 0)
	check(is_equal_approx(s.sail_hp, 0.8), "storm canvas: sails take half")
	w = sea.call()
	s = with.call("iron_ram", w, Vector2.ZERO, 0.0); s.speed = 10.0; s.vel = Vector2(10, 0); s.in_sail = 3
	t = w.add_ship("resolve", ShipState.Faction.PIRATE, Vector2(28, 0), PI / 2.0, false)
	run(w, 2.0)
	check(t.hp < float(t.def.hp) and float(s.def.hp) - s.hp < (float(t.def.hp) - t.hp) * 0.3, "iron ram: %.0f given, %.0f taken" % [float(t.def.hp) - t.hp, float(s.def.hp) - s.hp])

	# Port side, and the mortar.
	w = SimWorld.new()
	s = w.add_ship("wayfarer", ShipState.Faction.PLAYER, open_water(w), 0.0, false)
	var a := w.add_ship("anvil", ShipState.Faction.PLAYER, open_water(w) + Vector2(0, -60), 0.0, false)
	var u := w.add_ship("wayfarer", ShipState.Faction.PIRATE, a.pos + Vector2(80, 0), 0.0, false)
	a.in_aim = u.pos; a.in_ability = true
	run(w, 3.0)
	check(u.hp < float(u.def.hp), "mortar hits ahead of the ship")

	# Port services.
	s.pos = w.map.ports[0].pos; s.vel = Vector2.ZERO; s.gold = 1000; s.xp = 0
	check(w.trade(s, "Sugar", 5) and s.cargo["Sugar"] == 5, "buy goods")
	check(w.trade(s, "Sugar", -5) and s.gold == 1000 and s.xp == 0, "sell goods: undoing a trade earns nothing")
	check(not w.buy_ship(s, "resolve"), "tier 2 locked without XP")
	s.xp = 200
	check(not w.buy_ship(s, "ironwood") and w.buy_ship(s, "resolve") and s.gold == 100, "buy a ship; planned ships are refused")
	for p in w.map.ports:
		check(w.map.height_at(p.pos) < -1.5, "%s dock is afloat (%.1f)" % [p.name, w.map.height_at(p.pos)])

	# Soak: a populated world for five minutes.
	w = SimWorld.new()
	w.populate()
	var fights := 0
	var aground := 0
	var thrown := 0
	var rams := 0
	for i in 9000:
		w.step()
		for e in w.events:
			if e.type == "cannon": fights += 1
			if e.type == "ground": aground += 1
			if e.type == "throw": thrown += 1
			if e.type == "ram": rams += 1
		w.events.clear()
	var bad := false
	for o: ShipState in w.ships.values():
		bad = bad or not o.pos.is_finite() or absf(o.pos.x) > 800.0 or absf(o.pos.y) > 800.0
	check(not bad and w.ships.size() >= 15, "5 min soak: %d ships, %d shots, %d barrels, %d rams, %d groundings" % [w.ships.size(), fights, thrown, rams, aground])
