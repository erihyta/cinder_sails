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
	check(ShipCatalog.tier_for_xp(0) == 1 and ShipCatalog.tier_for_xp(500) == 3 and ShipCatalog.tier_for_xp(99999) == 7, "XP unlocks tiers")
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
	check(s.loaded(1.0) == 0 and s.loaded(-1.0) == 4, "sides reload separately")
	run(w, 90.0)
	check(not t.alive and s.xp > 0, "sinking gives XP")
	check(w.crates.size() == 0, "player-type wreck drops no crates")

	# Auto-aim suits slow and close targets; far, fast ones need leading by hand.
	var rate := func(dist: float, speed: float, lead: bool) -> float:
		var hits := 0
		for i in 12:
			var q := SimWorld.new(i)
			var me := q.add_ship("wayfarer", ShipState.Faction.PLAYER, open_water(q), 0.0, false)
			var it := q.add_ship("wayfarer", ShipState.Faction.PIRATE, me.pos + Vector2(0, dist), 0.0, false)
			for k in 60:
				it.vel = Vector2(speed, 0); it.speed = speed; it.heading = 0.0; it.in_rudder = 0.0; it.in_sail = 0
				me.in_fire_starboard = k == 0
				if k == 0 and lead: me.in_aim = it.pos + Vector2(speed * (dist / SimWorld.BALL_SPEED + 0.12), 0)
				q.step()
				for e in q.events:
					if e.type == "hit": hits += 1
				q.events.clear()
		return hits / (12.0 * float(ShipCatalog.by_id("wayfarer").guns))
	var r := { still = rate.call(60.0, 0.0, false), near = rate.call(25.0, 7.0, false), fast = rate.call(65.0, 11.0, false), led = rate.call(65.0, 11.0, true) }
	print("hit rate: auto still 60 m %.0f%%, auto slow 25 m %.0f%%, auto fast 65 m %.0f%%, led fast 65 m %.0f%%" % [r.still * 100, r.near * 100, r.fast * 100, r.led * 100])
	check(r.still > 0.6 and r.near > 0.6 and r.fast < 0.3 and r.led > r.fast + 0.3, "auto-aim hits slow or close, aiming beats it far and fast")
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

	# The drawn path must tell the truth about a target that is not moving.
	w.map.heights.fill(-10.0)
	t.pos = s.pos + Vector2(4, 40); t.vel = Vector2.ZERO
	var shot := w.predict(s, 1.0, t.pos, 0.0)
	check(shot.ship == t.id, "path ends at the ship in the way")
	check(w.predict(s, 1.0, t.pos + Vector2(40, 0), 0.0).ship == 0, "path past a ship runs on to the water")
	check(w.bears(s, 1.0, s.pos + Vector2(0, 50)) and not w.bears(s, 1.0, s.pos + Vector2(50, 5)) and not w.bears(s, -1.0, s.pos + Vector2(-50, -5)), "ahead and astern are blind spots")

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

	# Guns that fire by themselves, and the volley.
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
	w.events.clear(); w.shots.clear()
	var hull := t.hp
	s.in_volley = true
	w.step()
	s.in_volley = false
	run(w, 2.0)
	var balls := w.events.filter(func(e: Dictionary) -> bool: return e.type == "cannon").size()
	check(balls == 4 and s.loaded(1.0) == 4 and s.volley_cd > 9.0 and hull - t.hp > 60.0, "volley: %d heavy balls, %.0f damage, guns stay loaded" % [balls, hull - t.hp])
	s.in_volley = true
	run(w, 1.0)
	check(w.events.filter(func(e: Dictionary) -> bool: return e.type == "cannon").size() == 4, "no second volley before it is ready")
	s.volley_cd = 0.0; s.in_aim = Vector2(60, 0)
	w.step()
	check(s.volley_cd == 0.0, "a volley into the blind spot is not spent")
	s.in_volley = false
	w.grant(s, 500, 200); w.grant(s, -9999, 0)
	check(s.gold == 0 and s.xp == 200, "admin grants, never below zero")
	friend.alive = false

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
	check(w.trade(s, "Sugar", -5) and s.gold == 1000, "sell goods")
	check(not w.buy_ship(s, "resolve"), "tier 2 locked without XP")
	s.xp = 200
	check(not w.buy_ship(s, "ironwood") and w.buy_ship(s, "resolve") and s.gold == 100, "buy a ship; planned ships are refused")
	for p in w.map.ports:
		check(w.map.height_at(p.pos) < -1.5, "%s dock is afloat (%.1f)" % [p.name, w.map.height_at(p.pos)])

	# Server cost. Before the soak: Windows slows a windowless process down after about ten seconds.
	w = SimWorld.new()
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
	print("%d failed" % fails)
	quit(1 if fails else 0)
