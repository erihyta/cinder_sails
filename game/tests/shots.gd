extends SceneTree
## Plays scripted moments and saves screenshots, then frame times.
## godot --path game --script res://tests/shots.gd -- nosave out=<folder> [only=a,b]

var out := "user://"
var only := PackedStringArray()
var g: Node3D

func _init() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
		if a.begins_with("only="): only = a.substr(5).split(",")
	run.call_deferred()

func wait(t: float) -> void:
	await create_timer(t).timeout

func snap(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))

func key(k: Key, hold: float) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k; e.keycode = k; e.pressed = down
		Input.parse_input_event(e)
		await wait(hold if down else 0.08)

func point(world: Vector2) -> void:
	root.warp_mouse(g.rig.cam.unproject_position(Vector3(world.x, 0, world.y)))
	await wait(0.1)

func press(k: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k; e.keycode = k; e.pressed = down
	Input.parse_input_event(e)
	await wait(0.25)

func click(hold: float) -> void:
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT; e.pressed = down
		e.position = root.get_final_transform() * root.get_mouse_position(); e.global_position = e.position
		Input.parse_input_event(e)
		await wait(hold if down else 0.1)

func button(b: MouseButton, down: bool, then: float) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = b; e.pressed = down
	e.position = root.get_final_transform() * root.get_mouse_position(); e.global_position = e.position
	Input.parse_input_event(e)
	await wait(then)

func click_ui(c: Control) -> void:
	root.warp_mouse(c.get_global_rect().get_center()); await wait(0.1)
	await click(0.1)

## Presses the first button of the port screen with this text; by signal when there is no mouse.
func ui(text: String) -> void:
	for b: Button in g.hud._body.find_children("*", "Button", true, false):
		if b.text == text:
			if DisplayServer.get_name() == "headless": b.pressed.emit()
			else: await click_ui(b)
			await wait(0.2)
			return
	print("no button ", text)

func want(n: String) -> bool:
	return only.is_empty() or only.has(n)

func place(pos: Vector2, heading: float) -> void:
	g.player.pos = pos; g.player.prev_pos = pos; g.player.heading = heading; g.player.prev_heading = heading
	g.player.vel = Vector2.ZERO
	g.views[g.player.id]._trail.clear()
	g.rig.jump()

func foe(id: String, off: Vector2, heading: float, faction := ShipState.Faction.PIRATE) -> ShipState:
	var s: ShipState = g.sim.add_ship(id, faction, g.player.pos + off, heading, false)
	return s

func refit(id: String) -> void:
	g.player.setup(id)
	g.views[g.player.id].rebuild()

## Freeze the sky at an hour and a storm strength (both follow the sim clock otherwise).
func sky(hour: float, storm: float) -> void:
	g.sim.time = (PI * 0.5 + 1.9) / 0.0105 if storm > 0.5 else 0.0
	g.sim.hour = hour

func run() -> void:
	g = load("res://client/main.tscn").instantiate()
	root.add_child(g)
	await process_frame
	print("renderer: ", RenderingServer.get_current_rendering_method(), " on ", RenderingServer.get_video_adapter_name())
	var p: ShipState = g.player
	await wait(1.0)
	if only.has("models"):
		for row in ShipCatalog.all():
			var ship := ShipState.new()
			ship.setup(row.id)
			var model := ShipBuilder.build(ship.def, ShipView.PAINT[ShipState.Faction.PLAYER])
			var valid: bool = model.masts.size() == row.rig.length()
			for guns: Array in model.muzzles:
				valid = valid and guns.size() == row.guns
			model.root.free()
			if not valid:
				push_error("Wrong mast or gun count on " + row.id)
				quit(1)
				return
		print("Verified mast and gun counts on %d ships" % ShipCatalog.all().size())
	if only.has("arrival"):
		await snap("arrival")
	if want("input"):
		place(Vector2(-60, 20), 0.3)
		var h0: float = p.heading
		await key(KEY_W, 0.1); await key(KEY_W, 0.1)
		var sail_ok := p.in_sail == 2
		await wait(2.0); await key(KEY_D, 1.0)
		var turn_ok := angle_difference(h0, p.heading) > 0.2 and p.speed > 2.0
		var yaw0: float = g.rig.yaw
		await key(KEY_RIGHT, 0.4)
		print("input: W sail %s, D steer %s, arrows camera %s" % [sail_ok, turn_ok, absf(g.rig.yaw - yaw0) > 0.2])
		var dummy := foe("wayfarer", p.starboard() * 40.0, p.heading)
		await key(KEY_Q, 0.05); p.setup("wayfarer"); await wait(0.5)
		var quiet := p.loaded(1.0) == 4 and not p.in_guns_free
		await key(KEY_Q, 0.05); await wait(0.3)
		print("input: Q holds fire %s, Q again lets the guns fire %s" % [quiet, p.loaded(1.0) < 4])
		dummy.alive = false
		p.in_sail = 2
		await key(KEY_S, 0.1)
		print("input: S reefs %s" % (p.in_sail == 1))
	if want("harbour"):
		g.rig.set_view(0.5, 42, 95)
		await wait(0.8); await snap("harbour")
	if want("moods"):
		place(Vector2(-90, 0), 0.3); p.in_sail = 3; p.speed = 11.0
		g.rig.set_view(0.5, 38, 95)
		for m: Array in [["dawn", 6.6, 0.0], ["dusk", 18.4, 0.0], ["night", 23.0, 0.0], ["storm", 14.0, 1.0]]:
			sky(m[1], m[2]); place(Vector2(-90, 0), 0.3); p.speed = 11.0
			await wait(1.6); await snap(m[0])
		sky(9.5, 0.0)
	if want("island"):
		place(g.sim.map.ports[2].pos + Vector2(20, 0), 0.3)
		g.rig.set_view(PI + 0.5, 34, 120); g.rig.position = Vector3.ZERO
		await wait(1.0); await snap("island")
	if want("sail"):
		place(Vector2(-60, 20), 0.3); p.in_sail = 3; p.speed = 11.0
		g.rig.set_view(0.9, 48, 70)
		await wait(5.0); await snap("sail")
	if want("close"):
		place(Vector2(-60, 20), 0.3); p.in_sail = 3; p.speed = 10.0
		g.rig.set_view(2.3, 26, 36)
		await wait(2.5); await snap("close")
	if want("aim"):
		refit("resolve"); place(Vector2(-60, 20), 0.3); p.in_sail = 2; p.speed = 8.0; sky(10.0, 0.0)
		var a1 := foe("wayfarer", Vector2(4, 44), 0.3); a1.in_sail = 2; a1.speed = 8.0
		var a2 := foe("marigold", Vector2(16, -52), 0.5); a2.in_sail = 2; a2.speed = 7.0
		g.rig.set_view(0.6, 52, 120)
		await wait(0.6)
		await press(KEY_E, true); await snap("aim_range"); await press(KEY_E, false)
		refit("anvil"); p.ability_cd = 0.0
		g.rig.set_view(0.6, 55, 170)
		var ev := InputEventKey.new(); ev.physical_keycode = KEY_SHIFT; ev.keycode = KEY_SHIFT; ev.pressed = true
		Input.parse_input_event(ev)
		await wait(0.6); await snap("aim_mortar")
		var early := p.ability_cd > 0.0
		ev = ev.duplicate(); ev.pressed = false; Input.parse_input_event(ev)
		await wait(0.3)
		print("input: mortar waits for release %s, fires on release %s" % [not early, p.ability_cd > 0.0])
		a1.alive = false; a2.alive = false
	if want("target"):
		refit("resolve"); place(Vector2(-60, 20), 0.3); p.in_sail = 2; p.speed = 8.0; sky(10.0, 0.0)
		var near_one := foe("wayfarer", Vector2(4, 34), 0.3); near_one.in_sail = 2; near_one.speed = 8.0
		var far_one := foe("marigold", Vector2(-34, 58), 0.3); far_one.in_sail = 2; far_one.speed = 8.0
		g.rig.set_view(0.6 + PI, 52, 120)
		await wait(0.6)
		await point(far_one.pos); await click(0.1); await wait(0.1)
		var picked: bool = p.in_target == far_one.id and g.sim.auto_target(p, 1.0) == far_one
		await snap("target")
		await point(p.pos + p.forward() * 45.0); await click(0.1)
		print("input: click picks the far ship %s, click on water clears %s" % [picked, p.in_target == 0])
		near_one.alive = false; far_one.alive = false
	if only.has("waterline"):
		g.hud.hide()
		g.guide.hide()
		var original: String = p.def.id
		refit("wayfarer")
		place(Vector2(-92, 0), 0.3)
		sky(10.0, 0.0)
		g.rig.set_view(0.28, 34, 40)
		p.in_sail = 0
		p.speed = 0.0
		p.in_guns_free = false
		await wait(1.2)
		await snap("idle")
		p.in_sail = 3
		p.speed = 10.0
		await wait(2.6)
		await snap("cut")
		g.rig.set_view(0.95, 60, 92)
		await wait(2.8)
		await snap("run")
		var view: ShipView = g.views[p.id]
		if view._trail.is_empty():
			push_error("No foam emitted at full sail")
			quit(1)
			return
		var released := view._trail[-1].duplicate()
		g.steer = 1.0
		await wait(1.65)
		await snap("helm")
		# The ship changes course. Previously emitted rows keep their original
		# bow and stern origins and spread along their original right vector.
		if not view._trail.has(released) or released.right.dot(p.starboard()) > 0.95:
			push_error("Expected a hard turn with stationary wake origins")
			quit(1)
			return
		g.steer = 0.0
		await wait(1.8)
		await snap("curve")
		if view._trail.size() < 3:
			push_error("Missing wake after the turn")
			quit(1)
			return
		p.in_sail = 0
		p.speed = 0.0
		await wait(ShipView.WAKE_LIFE + 0.25)
		if not view._trail.is_empty() or view._wake_mesh.get_surface_count() != 0:
			push_error("Wake remained after the ship stopped")
			quit(1)
			return
		print("Verified fixed wake origins in a hard turn and full decay at rest")
		await snap("stopped")
		refit("colossus")
		place(Vector2(-90, 0), 0.3)
		sky(14.0, 1.0)
		p.speed = 8.0
		p.in_sail = 3
		g.rig.set_view(0.55, 31, 78)
		await wait(4.0)
		await snap("heavy")
		refit(original)
		p.in_guns_free = true
		sky(9.5, 0.0)
		g.hud.show()
		g.guide.show()
	if want("foam"): # the collar must stream aft: compare frames
		refit("wayfarer"); place(Vector2(-60, 20), 0.3); p.in_sail = 3; p.speed = 11.0; sky(10.0, 0.0)
		g.rig.set_view(0.9, 48, 36)
		await wait(1.0)
		for i in 3:
			await snap("foam%d" % i); await wait(0.15)
	if want("wake"): # foam must lie on the water: open sea, storm, and shallows
		for m: Array in [["wake_fair", 9.5, 0.0, 2.6, 24.0, 60.0], ["wake_storm", 14.0, 1.0, 2.6, 24.0, 60.0], ["wake_top", 14.0, 1.0, 0.9, 60.0, 90.0]]:
			sky(m[1], m[2]); place(Vector2(-90, 0), 0.3); p.in_sail = 3; p.speed = 11.0
			g.rig.set_view(m[3], m[4], m[5])
			await wait(4.5); await snap(m[0])
		sky(9.5, 0.0)
	if want("rain"):
		for m: Array in [["rain_near", 50.0, 32.0], ["rain_far", 50.0, 190.0], ["rain_low", 24.0, 190.0], ["rain_down", 82.0, 190.0]]:
			sky(14.0, 1.0); place(Vector2(-90, 0), 0.3); p.in_sail = 3
			g.rig.set_view(0.5, m[1], m[2])
			await wait(1.6); await snap(m[0])
		sky(9.5, 0.0)
	if want("battle"):
		refit("valiant"); place(Vector2(-40, 30), 0.1); p.in_sail = 2; p.speed = 8.0
		var a := foe("resolve", Vector2(6, 48), 0.1); a.in_sail = 2; a.speed = 8.0
		var b := foe("bulwark", Vector2(-30, -58), 0.2); b.in_sail = 2; b.speed = 7.0; b.hp = 300
		g.rig.set_view(0.6, 50, 105)
		await wait(1.2)
		for s: ShipState in [a, b]: s.in_fire_port = true; s.in_fire_starboard = true
		await wait(0.55); await snap("battle1")
		await wait(0.75); await snap("battle2")
		a.hp = 1.0
		await wait(6.6); await snap("battle3")
	if want("guns"):
		refit("resolve"); place(Vector2(-40, 30), 0.1); p.in_sail = 2; p.speed = 8.0
		var c := foe("wayfarer", Vector2(8, 26), 0.1); c.in_sail = 2; c.speed = 8.0
		g.rig.set_view(0.5, 42, 58)
		await wait(1.0)
		for i in 4:
			await wait(0.22); await snap("guns%d" % i)
	if want("fleet"):
		place(Vector2(-50, 10), 0.6); p.in_sail = 2; g.sim.wind_to = 0.6
		var x := 0
		for id: String in ["kestrel", "marigold", "sandpiper", "resolve", "harvest", "bulwark", "anvil", "tempest"]:
			var s := foe(id, Vector2(-45 + (x % 4) * 32, -34 + (x / 4) * 62), 0.6, ShipState.Faction.PLAYER); s.in_sail = 3; s.speed = 6.0; x += 1
		g.rig.set_view(0.2, 46, 120)
		await wait(2.0); await snap("fleet")
	if want("menu"):
		place(Vector2(-60, 20), 0.3); p.in_sail = 3; p.speed = 10.0
		await wait(0.4); await press(KEY_ESCAPE, true); await press(KEY_ESCAPE, false)
		var opened: bool = g.hud.menu_open()
		var stood := p.pos
		await wait(0.5)
		await snap("menu")
		var paused := p.pos == stood
		var flip: CheckButton = g.hud._full
		var was: bool = g.is_fullscreen()
		var agrees := flip.button_pressed == was
		for i in 2: # there and back, by real clicks
			await click_ui(flip); await wait(0.8)
			agrees = agrees and g.is_fullscreen() == (was if i == 1 else not was) and flip.button_pressed == g.is_fullscreen()
			print("window: fullscreen %s, size %s at %s" % [g.is_fullscreen(), g.get_window().size, g.get_window().position])
			await snap("menu_full%d" % int(g.is_fullscreen()))
		print("input: fullscreen switch works ", agrees)
		await press(KEY_ESCAPE, true); await press(KEY_ESCAPE, false)
		await wait(0.3)
		print("input: Esc opens the menu %s, world waits %s, Esc closes and sails on %s" % [opened, paused, not g.hud.menu_open() and p.pos != stood])
	if want("barrels"):
		refit("wayfarer"); place(Vector2(-60, 20), 0.3); p.in_sail = 2; p.speed = 8.0; sky(10.0, 0.0)
		p.in_guns_free = false; p.slots = 2; p.barrels = [0, 1, 2, 3, 4, 5] as Array[int]
		var chaser := foe("resolve", -p.forward() * 46.0, 0.3); chaser.in_sail = 2; chaser.speed = 8.0
		g.rig.set_view(1.9, 46, 110); await wait(0.6)
		await point(p.pos - p.forward() * 40.0); await press(KEY_1, true); await snap("barrel_aim")
		var waits: bool = p.barrel_cd[0] == 0.0 and g.aiming_barrel == 0
		await button(MOUSE_BUTTON_RIGHT, true, 0.05); await button(MOUSE_BUTTON_RIGHT, false, 0.1); await press(KEY_1, false)
		var off: bool = p.barrel_cd[0] == 0.0
		await point(chaser.pos + chaser.vel * 1.4); await press(KEY_1, true)
		var e := InputEventKey.new(); e.physical_keycode = KEY_1; e.keycode = KEY_1; e.pressed = false
		Input.parse_input_event(e)
		await wait(0.45); await snap("barrel_fly"); await wait(0.65); await snap("barrel_blast")
		print("input: hold 1 aims %s, right click calls it off %s, letting go throws %s, hits %s" % [waits, off, p.barrel_cd[0] > 0.0, chaser.hp < float(chaser.def.hp)])
		await key(KEY_2, 0.08); await wait(2.0); await snap("fire1")
		print("input: a tap on 2 throws at the enemy %s, burning %s" % [p.barrel_cd[1] > 0.0, chaser.burn > 0.0])
		sky(23.0, 0.0); await wait(1.5); await snap("fire_night"); sky(10.0, 0.0)
		p.in_guns_free = true; chaser.alive = false
	if want("patches"):
		refit("valiant"); place(Vector2(-60, 20), 0.3); p.in_sail = 1; p.speed = 4.0; sky(10.0, 0.0)
		p.slots = 3; p.barrels = [2, 3, 1, 0, 4, 5] as Array[int]; p.hp = float(p.def.hp) * 0.4; p.in_guns_free = false
		var hunter := foe("resolve", Vector2(14, 52), 0.3); hunter.in_sail = 1; hunter.speed = 4.0
		g.rig.set_view(0.6 + PI, 50, 125); await wait(0.6)
		await key(KEY_1, 0.08); await wait(1.6); await snap("repair")
		print("input: a tap on 1 mends the own ship %s" % p.mending)
		await point(p.pos + Vector2(10, 40)); await press(KEY_2, true); await snap("fog_aim")
		var mist: Vector2 = p.pos + Vector2(10, 40)
		root.warp_mouse(g.rig.cam.unproject_position(Vector3(mist.x, 0, mist.y))) # again: a hand on the real mouse moves it
		await press(KEY_2, false)
		await wait(2.0); await snap("fog_out")
		print("input: key 2 throws fog %s, enemy hidden %s" % [p.barrel_cd[3] > 0.0, not g.sim.can_see(p, hunter)])
		sky(23.0, 0.0); await wait(0.5); await snap("fog_night"); sky(10.0, 0.0)
		p.barrel_cd[3] = 0.0; g.sim.zones.clear()
		await key(KEY_2, 0.08); await wait(2.0); await snap("fog_in")
		if g.touch:
			p.barrel_cd[2] = 0.0
			await click_ui(g.hud._throws[0])
			print("input: touch button throws %s" % (p.barrel_cd[2] > 0.0))
		p.in_guns_free = true; hunter.alive = false; g.sim.zones.clear()
	if want("ram"):
		refit("tempest"); place(Vector2(-60, 20), 0.3); p.in_sail = 3; p.speed = 11.0; sky(10.0, 0.0)
		p.barrels = [4, 0, 1, 2, 3, 5] as Array[int]; p.in_guns_free = false
		var prey := foe("resolve", p.forward() * 62.0, 0.3 + PI / 2.0)
		g.rig.set_view(1.2, 48, 120); await wait(0.4)
		await press(KEY_1, true); await snap("ram_aim")
		var poised: bool = p.dash == 0.0 and g.aiming_barrel == 4
		var up := InputEventKey.new(); up.physical_keycode = KEY_1; up.keycode = KEY_1; up.pressed = false
		Input.parse_input_event(up); await wait(0.6); await snap("ram_dash")
		var going := p.dash > 0.0
		for i in 80:
			if prey.hp < float(prey.def.hp): break
			await wait(0.05)
		await wait(0.1); await snap("ram_hit")
		print("input: hold 1 shows the lane %s, letting go charges %s, rams %s (%d damage)" % [poised, going, prey.hp < float(prey.def.hp), float(prey.def.hp) - prey.hp])
		prey.alive = false
		place(Vector2(-60, 20), 0.3); p.barrel_cd[4] = 0.0; await key(KEY_1, 0.08); await wait(4.6); await snap("ram_miss")
		print("input: a tap charges at once, a miss shivers %s" % (p.shiver > 0.0))
		p.in_guns_free = true
	if want("anchor"):
		refit("resolve"); place(Vector2(-60, 20), 0.3); g.sim.grant_gear(p); p.in_sail = 3; p.speed = 11.0; sky(10.0, 0.0)
		p.gear = { Bow = "bow_anchor", Charm = "fire_chain" }; p.refit(); p.barrels = [1, 0, 2, 3, 4, 5] as Array[int]
		g.rig.set_view(0.6, 50, 110); await wait(0.4)
		var from: float = p.heading
		await press(KEY_D, true); await press(KEY_SPACE, true); await wait(0.9); await snap("anchor")
		print("input: Space swings on the anchor %s (%.1f rad)" % [p.anchored, angle_difference(from, p.heading)])
		await press(KEY_SPACE, false); await press(KEY_D, false)
		root.warp_mouse(g.rig.cam.unproject_position(Vector3(p.pos.x - 30, 0, p.pos.y + 20))); await press(KEY_1, true); await snap("chain_aim")
		await press(KEY_1, false); await wait(2.0); await snap("chain")
		p.gear = {}; p.gear_owned = {}; p.refit()
	if want("admin"):
		var gold: int = p.gold
		var xp: int = p.xp
		await key(KEY_F1, 0.05); await wait(0.2)
		var up: bool = g.hud.menu_open()
		for b: Button in g.hud._admin.find_children("*", "Button", true, false):
			if b.text in ["+1000", "+500"]: await click_ui(b)
		await snap("admin")
		var given: bool = p.gold == gold + 1000 and p.xp == xp + 500
		await key(KEY_ESCAPE, 0.05); await wait(0.1)
		print("input: F1 opens the admin panel %s, buttons give gold and XP %s, Esc closes it %s" % [up, given, not g.hud.panel_open()])
	if want("port"):
		place(g.sim.map.ports[0].pos, 1.0); p.gold = 1200; p.xp = 200; p.in_sail = 0; p.speed = 0.0
		print("port: standing was %s" % [p.standing]); p.standing.fill(0.0) # it moves the prices looked for below
		p.gear = {}; p.gear_owned = {}; p.refit()
		await wait(0.4); g.hud.toggle_port(); await wait(0.3); await snap("port")
		await ui("Buy max"); await snap("port_bought")
		print("input: port sells goods %s" % (p.cargo_used() > 0 and p.gold < 1200))
		await ui("Sell all")
		print("input: selling back returns the gold %s" % (p.gold == 1200))
		await ui("Contracts"); await snap("port_board"); await ui("Take")
		print("input: port gives a contract %s" % (not p.contract.is_empty())); await snap("port_taken")
		await ui("Call it off")
		print("input: contract called off %s" % p.contract.is_empty())
		await ui("Shipyard"); await snap("port_yard")
		await ui("Skills"); await snap("port_skills"); await ui("Fog")
		print("input: port puts fog in slot 1 %s" % (p.barrels[0] == 3))
		await ui("Gear")
		await ui("Buy  250 g"); await ui("Fine  450 g")
		print("input: port sells gear %s, better grade %s" % [p.gear.get("Guns") == "long_guns", p.gear_owned.get("long_guns") == 2])
		await snap("port_gear")
		var saved: Dictionary = JSON.parse_string(JSON.stringify({ gear = p.gear, gear_owned = p.gear_owned }))
		saved.gear_owned.nonsense = 2.0; saved.gear.Hull = "oak_ribs"
		p.gear = {}; p.gear_owned = {}; g._load_gear(saved); p.refit()
		print("input: gear survives saving %s" % (p.gear == { Guns = "long_guns" } and p.gear_owned == { long_guns = 2 }))
		await ui("Take off")
		print("input: gear comes off %s" % p.gear.is_empty())
		var all: int = p.purse()
		await ui("Bank the gold"); await snap("port_bank")
		print("input: port banks the gold %s" % (p.gold == 0 and p.bank == all and all > 0))
		p.bank = 0
		g.hud.toggle_port()
	if want("contract"):
		for kind: String in ["hunt", "help", "escort"]:
			var home: Dictionary = g.sim.map.ports[0]
			place(home.pos, 1.0); p.in_sail = 0; p.speed = 0.0; g.sim.carry(p, 0, 2)
			for i in 300:
				home.board.clear(); home.board.append(Contracts._make(g.sim, home))
				if home.board[0].kind == kind: break
			var took: bool = Contracts.take(g.sim, p, home.board[0].id)
			var o: ShipState = g.sim.ships[p.contract.ship]
			place(o.pos + Vector2(0, 45), 0.0)
			await wait(1.5); await snap("contract_" + kind)
			print("input: contract %s at sea %s" % [kind, took and not p.contract.is_empty()])
			Contracts.end(g.sim, p, false, "called off")
	if want("salvage"):
		p.contract = {}; p.setup("resolve"); g.views[p.id].rebuild()
		place(Vector2(-60, 20), 0.3); p.in_sail = 0; p.speed = 0.0
		g.sim.bottles[0].pos = p.pos + Vector2(26, 8)
		Salvage.leave_own(g.sim, p, 80); g.sim.wrecks[-1].pos = p.pos + Vector2(-6, -12)
		await wait(0.5); await snap("finds")
		Input.warp_mouse(root.size * 0.5)
		var purse: int = p.gold
		key(KEY_F, 7.0); await wait(2.5); await snap("diving"); await wait(5.2)
		print("input: holding F dives %s" % (p.gold >= purse + 80), "" if p.gold >= purse + 80 else "(the window must keep the focus)")
		p.chart = Salvage.chart(g.sim)
		place(p.chart.pos + Vector2(30, 0), 0.3); await wait(1.0); await snap("sketch")
		await click_ui(g.hud._forget); await wait(0.3)
		var clicked := p.chart.is_empty()
		p.chart = Salvage.chart(g.sim); await key(KEY_N, 0.05); await wait(0.2)
		print("input: the sketch is thrown away by click %s, by N %s" % [clicked, p.chart.is_empty()])
	if want("upgrades"):
		p.contract = {}; p.gear = {}; p.gear_owned = {}; p.upgrades = {}; p.setup("valiant"); g.views[p.id].rebuild()
		place(g.sim.map.ports[0].pos, 1.0); p.gold = 6000; p.xp = 9999; p.in_sail = 0; p.speed = 0.0; sky(12.0, 0.0)
		await wait(0.4); g.hud.toggle_port(); await wait(0.3); await ui("Upgrades"); await ui("Level 1   130 g"); await snap("upgrades")
		print("input: port sells an upgrade %s" % (p.upgrades == { Hull = 1 }))
		await ui("Shipyard"); await ui("900 g")
		var asked: bool = p.def.id == "valiant"
		await snap("give_up"); await ui("Give up 1 upgrade?")
		print("input: the yard asks first %s, then the ship and its upgrade are gone %s" % [asked, p.def.id != "valiant" and p.upgrades.is_empty()])
		g.hud.toggle_port()
		place(Vector2(-20, 60), 0.3); p.in_guns_free = false; p.alive = false; g.views[p.id].visible = false
		for i in 2: # the same ship without and with all its upgrades
			var x := foe("valiant", Vector2(-17 + i * 34, 0), 0.3); x.ai = false; x.in_guns_free = false; x.in_sail = 3
			if i == 1: x.upgrades = { Hull = 3, Cannons = 3, Crew = 3, Sails = 3 }
			x.setup("valiant"); x.shield[0] *= 0.5; await wait(0.1); g.views[x.id].rebuild(); g.sim.ships[x.id].speed = 0.0
			x.in_sail = 0
		g.rig.set_view(0.6 + PI * 0.8, 18, 52); await wait(1.0); await snap("built")
		p.alive = true; g.views[p.id].visible = true
		for x: ShipState in g.sim.ships.values():
			if x != p and x.pos.distance_to(p.pos) < 60.0: x.alive = false
		p.upgrades = { Hull = 3, Cannons = 3 }; p.setup("valiant"); g.views[p.id].rebuild(); p.shield = [100.0, 20.0] as Array[float]
		await wait(0.3); await snap("bars")
		p.upgrades = {}; p.setup("resolve"); g.views[p.id].rebuild()
	if want("looks"): # parts and a hull that are not ours
		p.contract = {}; p.upgrades = {}; p.setup("valiant"); place(Vector2(-20, 60), 0.3); p.in_sail = 0; p.speed = 0.0; p.in_guns_free = false; sky(12.0, 0.0)
		var bronze := StandardMaterial3D.new(); bronze.albedo_color = Color(0.85, 0.55, 0.2); bronze.metallic = 0.6; bronze.roughness = 0.35
		var tube := CylinderMesh.new(); tube.top_radius = 0.14; tube.bottom_radius = 0.2; tube.height = 1.2; tube.material = bronze
		var gun := Node3D.new(); var barrel := MeshInstance3D.new(); barrel.mesh = tube
		barrel.rotation.x = PI / 2.0; barrel.position.z = 0.4; gun.add_child(barrel); barrel.owner = gun
		var box := BoxMesh.new(); box.size = Vector3(22, 3, 5); box.material = StandardMaterial3D.new()
		var raft := Node3D.new(); var block := MeshInstance3D.new(); block.mesh = box; block.position.y = 0.6; raft.add_child(block); block.owner = raft
		for i in 11:
			for side: float in [-1.0, 1.0]:
				var m := Marker3D.new(); m.name = "Gun%d_%d" % [i, int(side)]; m.position = Vector3(7.5 - i * 1.5, 1.2, side * 2.5)
				m.rotation.y = 0.0 if side > 0.0 else PI; raft.add_child(m); m.owner = raft
		for part: Array in [["bronze", gun], ["raft", raft]]:
			var pack := PackedScene.new(); pack.pack(part[1]); ShipParts.stock[part[0]] = pack; part[1].free()
		var stats := p.def.duplicate()
		var v: ShipView = g.views[p.id]
		g.rig.set_view(0.6 + PI * 0.8, 18, 40)
		v.rebuild(); await wait(1.0); await snap("look_ours")
		var plain: int = v.model.root.find_children("*", "MeshInstance3D", true, false).size()
		v.look = { cannon = "bronze", paint = "#1f4f3a", sails = { canvas = Color(0.75, 0.2, 0.15) } }; v.rebuild(); await wait(0.5); await snap("look_bronze")
		var same: bool = v.model.root.find_children("*", "MeshInstance3D", true, false).size() == plain
		v.look = { hull = "raft", cannon = "bronze" }; v.rebuild(); await wait(0.5); await snap("look_raft")
		var row: Array = v.model.muzzles[1]
		print("looks: no more nodes %s, guns from markers %s, numbers untouched %s" % [same, row.size() == p.def.guns and is_equal_approx(row[0].x, -7.5) and row[0].x < row[1].x and row[0].z > 2.5, stats == p.def])
		v.look = {}; p.setup("resolve"); v.rebuild(); ShipParts.stock.clear()
	if want("numbers"):
		p.contract = {}; p.setup("resolve"); place(Vector2(-20, 60), 0.3); p.in_sail = 0; p.speed = 0.0; p.in_guns_free = true; sky(12.0, 0.0)
		var one := foe("resolve", Vector2(12, 48), 0.3); one.in_guns_free = true
		g.views[p.id].rebuild(); g.rig.set_view(0.6 + PI, 52, 130)
		for i in 60:
			await wait(0.1)
			if g.hud._harm.size() > 1: break
		await snap("numbers")
		print("input: damage numbers show %d" % g.hud._harm.size())
		one.alive = false
	if want("flag"):
		p.contract = {}; p.setup("resolve"); p.since_hit = 60.0
		place(Vector2(-60, 20), 0.3)
		await key(KEY_B, 0.05); await wait(0.3)
		print("input: B raises the black flag %s" % p.black)
		var prey := foe("marigold", Vector2(0, 45), 0.3, ShipState.Faction.MERCHANT)
		var law := foe("resolve", Vector2(35, -40), 0.3, ShipState.Faction.PATROL); law.captain = SimWorld.PATROL_NAME
		p.in_sail = 2; await wait(1.2); await snap("raid")
		print("input: guns take merchants under it %s" % (prey.hp < float(prey.def.hp)))
		p.since_hit = 60.0; await key(KEY_B, 0.05); await wait(0.3)
		print("input: B strikes it again %s" % (not p.black))
		prey.hp = 1.0; law.alive = false
	if want("town"):
		p.contract = {}
		var home: Dictionary = g.sim.map.ports[0]
		place(home.pos, 1.0); p.in_sail = 0; p.speed = 0.0; p.since_hit = 60.0
		g.rig.set_view(0.7, 40, 95)
		for level in 3:
			home.growth = float(Towns.GROWTH[level]); await wait(1.3); await snap("town%d" % (level + 1))
		p.standing[0] = -50.0; p.gold = 2000; g.hud.toggle_port(); await wait(0.3); await ui("Market"); await snap("outlaw")
		await ui("Pay the fine  %d g" % Towns.fine(p))
		print("input: the fine can be paid %s" % (not p.outlaw()))
		await ui("Gear"); await snap("town_gear"); g.hud.toggle_port()
	if only.has("squall"):
		g.hud.hide()
		g.guide.hide()
		refit("resolve")
		place(Vector2(-62, 25), 0.62)
		p.in_sail = 0
		p.speed = 0.0
		p.in_guns_free = false
		g.rig.set_view(PI + 0.65, 49, 101)
		sky(13.0, 1.0)
		var center := p.pos + Vector2(-14, 36)
		Wonders.add_whirl(g.sim, center, 8.0)
		await wait(1.9)
		var bottom: float = g.ocean.height(center)
		await snap("squall")
		await wait(1.4)
		await snap("squall_b")
		if bottom >= 0.0 or not is_equal_approx(bottom, g.ocean.height(center)):
			push_error("Open whirlpool center moved with the swell")
			quit(1)
			return
		g.rig.set_view(PI + 0.35, 28, 71)
		await wait(1.2)
		await snap("squall_low")
		sky(10.0, 0.0)
		g.rig.set_view(PI + 0.5, 68, 100)
		await wait(1.8)
		await snap("squall_fair")
		await wait(2.0)
		await snap("squall_gone")
		if is_equal_approx(bottom, g.ocean.height(center)):
			push_error("Expired whirlpool still deforms the ocean")
			quit(1)
			return
		print("Verified a stable whirlpool center and recovery after expiry")
		g.hud.show()
		g.guide.show()
	if want("whirl"):
		p.contract = {}; p.setup("resolve"); g.views[p.id].rebuild(); p.slots = 2; p.barrels = [5, 0, 1, 2, 3, 4] as Array[int]
		place(Vector2(-60, 20), 0.3); p.in_sail = 0; p.speed = 0.0; sky(10.0, 0.0); p.in_guns_free = false
		var caught := foe("wayfarer", Vector2(8, 46), 0.3)
		g.rig.set_view(0.6 + PI, 52, 115); await wait(0.6)
		var from := caught.heading
		await key(KEY_1, 0.05); await wait(3.2); await snap("whirl")
		print("input: a tap throws a whirlpool %s, the enemy is turned %s" % [p.barrel_cd[5] > 0.0, absf(angle_difference(from, caught.heading)) > 0.3])
		caught.alive = false; g.sim.zones.clear()
		p.rival = foe("resolve", Vector2(90, 90), 0.0).id; g.sim.ships[p.rival].captain = "Black Meg"
		Wonders.add_whirl(g.sim, p.pos + Vector2(10, 52), 30.0); sky(13.0, 1.0)
		await wait(2.5); await snap("whirl_storm")
		g.sim.ships[p.rival].alive = false; p.rival = 0; g.sim.zones.clear()
	if want("ghost"):
		p.setup("resolve"); place(Vector2(-20, 60), 0.3); p.in_sail = 0; p.speed = 0.0; sky(23.0, 1.0); g.sim.ghost_done = false
		g.rig.set_view(0.6 + PI, 50, 115)
		await wait(1.3)
		for s: ShipState in g.sim.ships.values():
			if s.ghost:
				s.pos = p.pos + Vector2(12, 48); s.prev_pos = s.pos; s.heading = 0.4
				await wait(1.2); await snap("ghost")
				g.sim.zones.clear() # it hides in its own fog
				print("input: the ghost ship comes %s" % g.sim.can_see(p, s))
		sky(5.5, 0.0); await wait(1.5)
		Wonders._add(g.sim, "fog", p.pos + Vector2(20, 60), Wonders.BANK_RADIUS, 40.0, 0.0)
		await wait(7.0); await snap("dawn_fog")
	if only.has("crossfire"):
		# Side-on view of the two batteries and a mortar. Let the sim resolve every hit.
		g.hud.hide()
		g.guide.hide()
		refit("valiant")
		sky(18.25, 0.0)
		place(Vector2(-38, 24), 0.03)
		p.in_sail = 3
		p.speed = 7.0
		p.in_guns_free = false
		g.rig.set_view(1.32, 52, 131)
		var brig := foe("resolve", Vector2(1, -39), 0.14)
		var frigate := foe("bulwark", Vector2(-10, 42), -0.07)
		var siege := foe("anvil", Vector2(29, 28), -0.14, ShipState.Faction.PLAYER)
		for ship in [brig, frigate, siege]:
			ship.in_sail = 2
			ship.speed = 7.0
		await wait(2.2)
		siege.in_aim = brig.pos + brig.vel * 1.68
		g.sim._fire_mortar(siege)
		brig.burn = 4.2
		await wait(0.39)
		g._marker.hide()
		for ship in [brig, frigate, p]: ship.in_guns_free = true
		for i in 13:
			await wait(0.129)
			await snap("volley%d" % i)
		g.sim._light({pos = frigate.pos, owner = p.id, barrel = SimWorld.Barrel.FIRE, radius = 12.0, dmg = 1.0, dir = Vector2.RIGHT})
		await wait(0.85)
		await snap("deck_fire")
		for ship in [brig, frigate, siege]: ship.alive = false
		g.sim.zones.clear()
		g.hud.show()
		g.guide.show()
		sky(9.5, 0.0)
	if only.has("broadside"):
		g.hud.hide()
		refit("valiant")
		sky(16.2, 0.0)
		place(Vector2(-48, 42), 0.1)
		p.in_sail = 3
		p.speed = 8.0
		p.in_guns_free = false
		g.rig.set_view(1.20, 34, 88)
		var enemy := foe("resolve", Vector2(-3, -34), 0.12)
		enemy.in_sail = 3
		enemy.speed = 8.0
		enemy.in_guns_free = false
		await wait(2.4)
		p.in_guns_free = true
		enemy.in_guns_free = true
		for i in 5:
			await wait(0.17)
			await snap("broadside%d" % i)
		enemy.alive = false
		g.hud.show()
		sky(9.5, 0.0)
	if only.has("coast"):
		# Clean frames to compare lighting and terrain without changing the default shots.
		g.hud.hide()
		refit("resolve")
		p.in_guns_free = false
		p.in_sail = 3
		var port: Dictionary = g.sim.map.ports[2]
		port.growth = float(Towns.GROWTH[2])
		for frame in [["coast", 10.0, 124.0], ["headland", 16.5, 184.0], ["beacon", 22.0, 115.0]]:
			sky(frame[1], 0.0)
			place(port.pos + Vector2(14, -20), 0.12)
			p.speed = 9.0
			g.rig.set_view(PI + 0.34, 35, frame[2])
			await wait(3.4)
			await snap(frame[0])
		g.hud.show()
		p.in_guns_free = true
		sky(9.5, 0.0)
	if want("big"):
		refit("colossus"); place(Vector2(-60, 20), 0.3); p.in_sail = 3; p.speed = 7.0
		foe("majesty", Vector2(20, 50), 0.3, ShipState.Faction.PLAYER).in_sail = 3
		foe("kestrel", Vector2(10, -34), 0.3, ShipState.Faction.PLAYER).in_sail = 3
		g.rig.set_view(0.7, 38, 110)
		await wait(2.0); await snap("big")
	if want("perf"):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		place(Vector2(-60, 20), 0.3); p.in_sail = 3
		g.rig.set_view(0.9, 48, 90)
		await wait(0.7)
		for fogs in [0, 3]:
			if fogs: Wonders.add_whirl(g.sim, p.pos + Vector2(30, 30), 20.0)
			for i in fogs:
				g.sim.zones.append({ id = 90000 + i, kind = "fog", owner = p.id, pirate = false, pos = p.pos + Vector2(i * 14, 10), prev = p.pos, radius = 22.0, left = 10.0, power = 0.0 })
			await wait(0.6)
			var n := 0
			var worst := 0.0
			var t0 := Time.get_ticks_usec(); var last := t0
			while Time.get_ticks_usec() - t0 < 3000000:
				await process_frame
				var now := Time.get_ticks_usec(); worst = maxf(worst, (now - last) / 1000.0); last = now; n += 1
			print("perf, %d fogs: avg %.2f ms, worst %.1f ms, %d draw calls, %dk primitives" % [fogs, 3000.0 / n, worst, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
	quit()
