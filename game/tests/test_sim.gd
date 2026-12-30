extends SceneTree
## Headless checks of the game rules.
## godot --headless --path game --script res://tests/test_sim.gd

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

func _init() -> void:
	check(ShipCatalog.all().size() == 33 and ShipCatalog.playable().size() == 10, "catalog: 33 ships, 10 playable")
	check(ShipCatalog.rate_for_xp(0) == 7 and ShipCatalog.rate_for_xp(500) == 5, "XP unlocks rates")
	check(Sailing.efficiency(45, 0.0) > Sailing.efficiency(45, 1.0), "fore-and-aft rigs point higher")
	check(Sailing.efficiency(180, 1.0) > Sailing.efficiency(180, 0.0), "square rigs run faster")

	var w := SimWorld.new()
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
	check(s.reload_starboard > 0.0 and s.reload_port == 0.0, "sides reload separately")
	run(w, 90.0)
	check(not t.alive and s.xp > 0, "sinking gives XP")
	check(w.crates.size() == 0, "player-type wreck drops no crates")

	# Port side, and the mortar.
	var a := w.add_ship("anvil", ShipState.Faction.PLAYER, open_water(w) + Vector2(0, -60), 0.0, false)
	var u := w.add_ship("wayfarer", ShipState.Faction.PIRATE, a.pos + Vector2(80, 0), 0.0, false)
	a.in_aim = u.pos; a.in_ability = true
	run(w, 3.0)
	check(u.hp < float(u.def.hp), "mortar hits ahead of the ship")

	# Port services.
	s.pos = w.map.ports[0].pos; s.vel = Vector2.ZERO; s.gold = 1000; s.xp = 0
	check(w.trade(s, "Sugar", 5) and s.cargo["Sugar"] == 5, "buy goods")
	check(w.trade(s, "Sugar", -5) and s.gold == 1000, "sell goods")
	check(not w.buy_ship(s, "resolve"), "rate VI locked without XP")
	s.xp = 200
	check(not w.buy_ship(s, "ironwood") and w.buy_ship(s, "resolve") and s.gold == 100, "buy a ship; planned ships are refused")
	for p in w.map.ports:
		check(w.map.height_at(p.pos) < -1.5, "%s dock is afloat (%.1f)" % [p.name, w.map.height_at(p.pos)])

	# Soak: a populated world for five minutes.
	w = SimWorld.new()
	w.populate()
	var fights := 0
	var aground := 0
	for i in 9000:
		w.step()
		for e in w.events:
			if e.type == "cannon": fights += 1
			if e.type == "ground": aground += 1
		w.events.clear()
	var bad := false
	for o: ShipState in w.ships.values():
		bad = bad or not o.pos.is_finite() or absf(o.pos.x) > 800.0 or absf(o.pos.y) > 800.0
	check(not bad and w.ships.size() >= 15, "5 min soak: %d ships, %d shots, %d groundings" % [w.ships.size(), fights, aground])

	# Server cost.
	for n: int in [20, 100]:
		w = SimWorld.new()
		while w.ships.size() < n:
			w._spawn_npc(ShipState.Faction.PIRATE if w.ships.size() % 2 else ShipState.Faction.MERCHANT)
		var t0 := Time.get_ticks_usec()
		for i in 300:
			w.step()
		print("bench: %3d ships  %.2f ms per tick (budget 33 ms)" % [n, (Time.get_ticks_usec() - t0) / 300000.0])
	print("%d failed" % fails)
	quit(1 if fails else 0)
