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
	if want("input"):
		place(Vector2(-60, 20), 0.3)
		var h0: float = p.heading
		await key(KEY_W, 0.1); await key(KEY_W, 0.1)
		var sail_ok := p.in_sail == 2
		await wait(2.0); await key(KEY_D, 1.0)
		var turn_ok := angle_difference(h0, p.heading) > 0.2 and p.speed > 2.0
		var yaw0: float = g.rig.yaw
		await key(KEY_RIGHT, 0.4)
		await point(p.pos + p.starboard() * 40.0)
		await press(KEY_E, true)
		var held_ok: bool = p.volley_cd == 0.0 and g.aiming_guns
		await point(p.pos + p.starboard() * 40.0); await press(KEY_E, false)
		var fired := p.volley_cd > 0.0 and p.loaded(1.0) == int(p.def.guns)
		p.volley_cd = 0.0
		await press(KEY_E, true); await point(p.pos + p.forward() * 60.0); await press(KEY_E, false)
		print("input: W sail %s, D steer %s, arrows camera %s" % [sail_ok, turn_ok, absf(g.rig.yaw - yaw0) > 0.2])
		print("input: holding E waits %s, release fires the volley and leaves the guns loaded %s, blind spot spends nothing %s" % [held_ok, fired, p.volley_cd == 0.0])
		await point(p.pos + p.starboard() * 40.0); await click(0.08)
		var idle_ok := p.volley_cd == 0.0
		var still: float = g.rig._want_yaw
		await point(p.pos - p.starboard() * 40.0); await click(0.6)
		print("input: a quick click fires nothing %s, holding the button and letting go fires %s, camera stays put %s" % [idle_ok, p.volley_cd > 0.0, g.rig._want_yaw == still])
		p.volley_cd = 0.0
		await point(p.pos + p.starboard() * 40.0); await button(MOUSE_BUTTON_LEFT, true, 0.4)
		await button(MOUSE_BUTTON_RIGHT, true, 0.05); await button(MOUSE_BUTTON_RIGHT, false, 0.2)
		var off_ok: bool = not g.aiming_guns
		await button(MOUSE_BUTTON_LEFT, false, 0.2)
		print("input: a right click calls it off %s" % (off_ok and p.volley_cd == 0.0))
		await key(KEY_SPACE, 0.1)
		var none_ok := p.volley_cd == 0.0
		var dummy := foe("wayfarer", p.starboard() * 40.0, p.heading)
		await key(KEY_Q, 0.05); p.setup("wayfarer"); await wait(0.5)
		var quiet := p.loaded(1.0) == 4 and not p.in_guns_free
		await key(KEY_SPACE, 0.1)
		var space_ok := p.volley_cd > 0.0 and p.loaded(1.0) == 4
		await key(KEY_Q, 0.05); await wait(0.3)
		print("input: Space without a target keeps the volley %s, with one fires it %s, Q holds fire %s, Q again lets the guns fire %s" % [none_ok, space_ok, quiet, p.loaded(1.0) < 4])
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
		await press(KEY_E, true)
		await point(a1.pos); await snap("aim_hit")
		await point(p.pos + p.starboard() * 60.0 + p.forward() * 30.0); await snap("aim_water")
		await point(p.pos + p.forward() * 50.0); await snap("aim_blind")
		g.rig.set_view(0.6, 55, 190); await wait(0.5); await point(p.pos + p.starboard() * 60.0); await snap("aim_range"); g.rig.set_view(0.6, 52, 120); await wait(0.5)
		refit("majesty"); await point(p.pos + p.starboard().rotated(-0.62) * 60.0); await snap("aim_part")
		await press(KEY_E, false); await wait(0.2); await snap("aim_part_fired")
		refit("resolve")
		p.volley_cd = 6.0; await press(KEY_E, true); await point(a1.pos); await snap("aim_reload"); g._called_off = true; await press(KEY_E, false)
		g.rig.set_view(1.6, 34, 90); await wait(0.6); await snap("aim_low")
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
	if want("looks"):
		refit("majesty"); place(Vector2(-60, 20), 0.3); p.in_sail = 2; p.speed = 8.0; sky(10.0, 0.0)
		var mark := foe("wayfarer", Vector2(4, 50), 0.3); mark.in_sail = 2; mark.speed = 8.0
		g.rig.set_view(1.5, 55, 150); await wait(0.6)
		await press(KEY_E, true)
		for i in 3:
			g.guide.look = i + 1
			await point(p.pos + p.starboard().rotated(0.12) * 62.0); await wait(0.1); await snap("look%d_hit" % (i + 1))
			await point(p.pos + p.starboard().rotated(-0.60) * 60.0); await wait(0.1); await snap("look%d_part" % (i + 1))
		g._called_off = true
		await press(KEY_E, false); mark.alive = false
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
		print("input: click picks the far ship %s, click on water clears %s, no volley fired %s" % [picked, p.in_target == 0, p.volley_cd == 0.0])
		near_one.alive = false; far_one.alive = false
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
		await point(a.pos); await click(0.3)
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
		var pick: OptionButton = g.hud._menu.find_children("*", "OptionButton", true, false)[0]
		pick.show_popup(); await wait(0.2); await snap("menu")
		var list := pick.get_popup()
		list.set_focused_item(2); await wait(0.1)
		list.id_pressed.emit(2); list.hide(); pick.select(2); pick.item_selected.emit(2)
		await wait(0.2)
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
		print("input: Esc opens the menu %s, world waits %s, dropdown sets the look %s, Esc closes and sails on %s" % [opened, paused, g.guide.look == 2, not g.hud.menu_open() and p.pos != stood])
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
		await wait(0.4); g.hud.toggle_port(); await wait(0.3); await snap("port"); g.hud.toggle_port()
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
		var n := 0
		var worst := 0.0
		var t0 := Time.get_ticks_usec(); var last := t0
		while Time.get_ticks_usec() - t0 < 3000000:
			await process_frame
			var now := Time.get_ticks_usec(); worst = maxf(worst, (now - last) / 1000.0); last = now; n += 1
		print("perf: avg %.2f ms, worst %.1f ms, %d draw calls, %dk primitives" % [3000.0 / n, worst, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
	quit()
