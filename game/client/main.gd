extends Node3D
## Client: owns a SimWorld, feeds it the player's input, draws the result.
## For multiplayer the SimWorld moves to a server and this node receives
## snapshots instead of stepping it (docs/ARCHITECTURE.md).

const SAVE := "user://captain.json"
const SETTINGS := "user://settings.cfg"

var sim: SimWorld
var player: ShipState
var views := {} ## ship id -> ShipView
var ocean := Ocean.new()
var rig := CameraRig.new()
var low := OS.has_feature("mobile") or OS.get_cmdline_user_args().has("low") ## phone settings
var touch := DisplayServer.is_touchscreen_available()
var steer := 0.0 ## from the touch controls
var ability := false
var anchor := false
var dive := false
var _finds: Array[MultiMeshInstance3D] = [] ## bottles, wrecks
var _glint := 0.0
var _fog_told := 0.0
var cursor := Vector2.INF ## the mouse on the sea; INF on touchscreens
var aiming_mortar := false
var aiming_barrel := -1 ## index into SimWorld.BARRELS while the key of its slot is held
var _barrel_for := 0.0 ## seconds it has been held
var _barrel_off := false ## called off: ignore the keys until they are let go
const BARREL_TINT: Array[Color] = [Color(1, 1, 1), Color(1.0, 0.62, 0.35), Color(0.55, 1.35, 0.75), Color(1.2, 1.9, 3.2), Color(1, 1, 1), Color(0.35, 1.0, 1.7)]
const TAP := 0.2 ## a shorter press throws without aiming
var _right_at := Vector2.INF
var _barrels: MultiMeshInstance3D
var _zone_views := {} ## zone id -> ZoneView
var showing_range := false
const PICK := 70.0 ## how close to a ship a click counts, in screen points
const FORGET := 320.0 ## metres at which a picked target is dropped
var _pressed_at := Vector2.INF
var _ability_held := false
var _taps := {} ## presses the sim has not seen yet; a frame can be shorter than a tick
var persist := true
var _acc := 0.0
var _balls: MultiMeshInstance3D
var _crates: MultiMeshInstance3D
var air := Atmosphere.new()
var land := Terrain.new()
var guide := AimGuide.new()
var _ripples: MultiMeshInstance3D
var _rings: Array[Dictionary] = []
var _marker: MeshInstance3D
var _marker_paint: StandardMaterial3D
var _saved := 0.0
@onready var hud: Hud = $UI/Hud

func _enter_tree() -> void:
	_bind("sail_up", [KEY_W]); _bind("sail_down", [KEY_S])
	_bind("left", [KEY_A]); _bind("right", [KEY_D])
	_bind("range", [KEY_E]); _bind("hold_fire", [KEY_Q])
	_bind("barrel0", [KEY_1]); _bind("barrel1", [KEY_2]); _bind("barrel2", [KEY_3]); _bind("anchor", [KEY_SPACE]); _bind("ability", [KEY_SHIFT]); _bind("ammo", [KEY_R]); _bind("port", [KEY_F]); _bind("menu", [KEY_ESCAPE]); _bind("admin", [KEY_F1]); _bind("flag", [KEY_B]); _bind("chart", [KEY_N])
	_bind("cam_left", [KEY_LEFT, KEY_Z]); _bind("cam_right", [KEY_RIGHT, KEY_C])

func _bind(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for k: Key in keys:
		var e := InputEventKey.new()
		e.physical_keycode = k
		InputMap.action_add_event(action, e)

func _ready() -> void:
	add_child(air)
	air.setup(low)
	Look.setup(air)
	air.track(ocean.material)
	sim = SimWorld.new()
	add_child(ocean)
	ocean.setup(sim.map, low)
	add_child(guide)
	guide.setup(ocean, air)
	ocean.share_seabed(Look.fire)
	ocean.share_seabed(Look.calm)
	ZoneView.low = low
	add_child(land)
	land.build(sim.map, low)
	add_child(rig)
	Fx.warm_up(self, low)
	_balls = _swarm(_ball_mesh(), 4096)
	_crates = _swarm(_crate_mesh(), 96)
	_barrels = _swarm(_barrel_mesh(), 64, false, true)
	_ripples = _swarm(_ripple_mesh(), 64, true)
	_finds = [_swarm(_bottle_mesh(), 16), _swarm(_wreck_mesh(), 32)]
	_target_marker()
	var home := sim.map.ports[0]
	player = sim.add_ship("wayfarer", ShipState.Faction.PLAYER, home.pos + (home.dir as Vector2) * 22.0, (home.dir as Vector2).angle(), false)
	player.gold = 150
	player.in_guns_free = true
	_load_captain()
	sim.populate()
	_drain_events()
	_load_settings()
	hud.setup(self)
	if not touch:
		hud.toast("W / S   Set sail     ·     A / D   Steer     ·     Click   Focus fire")
		hud.toast("1 – 3   Hold to aim or tap for a quick throw     ·     Choose skills in port")

# --- Per frame --------------------------------------------------------------

func _process(delta: float) -> void:
	_read_input(delta)
	if not hud.menu_open(): # the world waits behind the menu
		_acc = minf(_acc + delta, 0.2)
	while _acc >= SimWorld.TICK:
		_acc -= SimWorld.TICK
		sim.step()
		_taps.clear()
		_drain_events()
	var alpha := _acc / SimWorld.TICK
	ocean.set_whirlpools(sim.zones, player.pos)
	for id: int in views:
		var v: ShipView = views[id]
		v.update(alpha, delta, sim.wind_to, air.night, v.flat_pos.distance_to(player.pos) < 200.0)
	var pv: ShipView = views[player.id]
	rig.follow(pv.position, player.vel, delta)
	ocean.sea_state = lerpf(0.75, 1.10, clampf(sim.wind_strength - 0.5, 0.0, 1.0)) + sim.storm * 0.55
	ocean.advance(delta, rig.position)
	_check_target()
	guide.update(sim, player, views, rig.distance, cursor, showing_range, aiming_mortar, aiming_barrel)
	air.fit_shadows(rig.sea_depths())
	air.update(delta, sim, rig, ocean.focus())
	land.update(air.night, player.pos, ocean.time, sim.storm)
	_draw_rings(delta)
	_draw_swarms(alpha, delta)
	_draw_zones(alpha, delta)
	Fx.advance(delta, Vector2.from_angle(sim.wind_to) * sim.wind_strength)
	if not player.alive and player.dead_time > 5.0:
		var had := Upgrades.total(player.upgrades)
		sim.respawn(player)
		rig.jump()
		hud.toast("Towed back to port. What is left of your cargo and half the gold you had aboard lies in the wreck for five minutes.")
		hud.toast("The ship is badly holed%s. Port mends it slowly for free, or at once for gold." % (" and lost some of its upgrades" if player.def.tier > Upgrades.SPARED_TIER and had > Upgrades.total(player.upgrades) else ""))
	_saved += delta
	if _saved > 15.0:
		_save_captain()

func _read_input(delta: float) -> void:
	var busy := hud.panel_open()
	player.in_rudder = 0.0 if busy else clampf(Input.get_axis("left", "right") + steer, -1.0, 1.0)
	player.in_reverse = Input.is_action_pressed("sail_down") and player.in_sail == 0 and not busy
	player.in_ability = false
	player.in_anchor = (Input.is_action_pressed("anchor") or anchor) and not busy
	player.in_dive = (Input.is_action_pressed("port") or dive) and not busy
	player.in_barrel = -1
	player.in_aim = Vector2.INF
	aiming_mortar = false
	showing_range = Input.is_action_pressed("range") and not busy
	if busy:
		aiming_barrel = -1
		_barrel_off = true
		_ability_held = false
		_taps.clear()
		return
	if Input.is_action_just_pressed("sail_up"): change_sail(1)
	if Input.is_action_just_pressed("sail_down"): change_sail(-1)
	if Input.is_action_just_pressed("ammo"): toggle_ammo()
	if Input.is_action_just_pressed("flag"): toggle_flag()
	if Input.is_action_just_pressed("chart"): drop_chart()
	cursor = Vector2.INF if touch else rig.sea_point(get_viewport().get_mouse_position())
	if Input.is_action_just_pressed("hold_fire"): toggle_guns()

	# The mortar shows its mark while held and fires on release; the rest act at once.
	var held := Input.is_action_pressed("ability") or ability
	if player.def.ability == "mortar":
		aiming_mortar = held and player.alive
		if _ability_held and not held: _taps.ability = cursor
	elif held:
		_taps.ability = Vector2.INF
	_ability_held = held
	if _taps.has("ability"):
		player.in_ability = true
		if player.def.ability == "mortar":
			player.in_aim = _taps.ability
	_read_barrels(delta)

## Hold a barrel's key to see where it lands and let go to throw; a tap leaves the aim
## to the crew; a right click calls it off.
func _read_barrels(delta: float) -> void:
	var down := -1
	var any := false
	var carried := player.carried()
	for i in carried.size():
		var key := "barrel%d" % i
		any = any or Input.is_action_pressed(key)
		if Input.is_action_just_pressed(key) or carried[i] == aiming_barrel and Input.is_action_pressed(key):
			down = carried[i]
	if any:
		if _barrel_off: down = -1
	else:
		_barrel_off = false
	if not player.alive: down = -1
	if aiming_barrel >= 0 and down == -1 and not _barrel_off and player.alive:
		throw_barrel(aiming_barrel, cursor if _barrel_for >= TAP else Vector2.INF)
	_barrel_for = _barrel_for + delta if down == aiming_barrel else 0.0
	aiming_barrel = down
	if _taps.has("barrel"):
		player.in_barrel = _taps.barrel
		player.in_throw = _taps.throw

func throw_barrel(kind: int, at := Vector2.INF) -> void:
	if player.barrel_cd[kind] <= 0.0 and sim.throw_landing(player, kind, at) == Vector2.INF:
		hud.toast("Nobody close enough to throw at")
		return
	_taps.barrel = kind
	_taps.throw = at

func change_sail(by: int) -> void:
	player.in_sail = clampi(player.in_sail + by, 0, 3)

func toggle_guns() -> void:
	player.in_guns_free = not player.in_guns_free
	hud.toast("Guns firing freely" if player.in_guns_free else "Holding fire")

func toggle_flag() -> void:
	if player.since_hit < SimWorld.FLAG_CALM:
		hud.toast("Not in the middle of a fight")
	else:
		player.in_black = not player.black

func drop_chart() -> void:
	if not player.chart.is_empty():
		Salvage.throw_away(player)
		hud.toast("The sketch goes overboard. Another bottle will hold another one")

func toggle_ammo() -> void:
	player.in_ammo = ShipState.Ammo.CHAIN if player.in_ammo == ShipState.Ammo.ROUND else ShipState.Ammo.ROUND

func _unhandled_input(event: InputEvent) -> void:
	rig.handle(event)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT: # taps arrive here too
		if event.pressed:
			_pressed_at = Vector2.INF if aiming_mortar or aiming_barrel >= 0 else event.position
		elif _pressed_at.distance_to(event.position) < 14.0:
			_pick_target(event.position)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT: # a drag turns the camera
		if event.pressed: _right_at = event.position
		elif aiming_barrel >= 0 and _right_at.distance_to(event.position) < 14.0: _barrel_off = true
	if event.is_action_pressed("admin"):
		hud.toggle_admin()
	if event.is_action_pressed("menu"):
		hud.toggle_menu()
	if event.is_action_pressed("port"):
		hud.toggle_port()

## Touch buttons go by slot.
func throw_slot(slot: int) -> void:
	if slot < player.slots:
		throw_barrel(player.barrels[slot])

## Click a ship to make auto-aim prefer it; click open water to clear.
func _pick_target(at: Vector2) -> void:
	var best := PICK
	player.in_target = 0
	for id: int in views:
		var s: ShipState = views[id].state
		if not s.alive or not player.hostile_to(s) or s.pos.distance_to(player.pos) > FORGET or not sim.can_see(player, s):
			continue
		var mid: Vector3 = views[id].position + Vector3(0, views[id].model.mast_height * 0.3, 0)
		if rig.cam.is_position_behind(mid):
			continue
		var d := rig.cam.unproject_position(mid).distance_to(at)
		if d < best:
			best = d
			player.in_target = id

func _check_target() -> void:
	var t: ShipState = sim.ships.get(player.in_target)
	if t == null or not t.alive or t.pos.distance_to(player.pos) > FORGET:
		player.in_target = 0

# --- Sim events -> visuals --------------------------------------------------

func _drain_events() -> void:
	for e in sim.events:
		var near: bool = not e.has("pos") or (e.pos as Vector2).distance_to(player.pos) < 330.0
		match e.type:
			"spawn":
				var v := ShipView.new()
				add_child(v)
				v.setup(sim.ships[e.ship], ocean, low)
				views[e.ship] = v
			"remove":
				views[e.ship].queue_free()
				views.erase(e.ship)
			"refit":
				views[e.ship].rebuild()
			"flag":
				views[e.ship].rebuild()
				if e.ship == player.id:
					hud.toast("Black flag up: merchants are prey, patrols will fight you" if player.black else ("Black flag down, but the League still hunts you" if player.outlaw() else "Black flag down: you sail in peace with the League"))
			"standing":
				if e.ship == player.id: hud.toast(e.text)
			"town":
				land.show_level(e.port, e.level)
				hud.toast("%s has grown to level %d" % [sim.map.ports[e.port].name, e.level])
			"harm":
				hud.add_harm(e.ship, e.by, e.amount, e.stopped)
			"chart_full":
				if e.ship == player.id: hud.toast("A bottle, but you already follow a sketch" + ("" if touch else ". N throws it away"))
			"whirl":
				if e.ship == player.id: hud.toast("The storm has opened a whirlpool. Run with its stream, not into it")
			"dawn_fog":
				if e.ship == player.id and sim.time > _fog_told:
					_fog_told = sim.time + 300.0
					hud.toast("Fog banks drift in with the dawn. A good place to hide")
			"ghost":
				if e.ship == player.id: hud.toast("A pale light on the water, where no ship should be...")
			"vanish":
				if near:
					Fx.play("dust", _on_sea(e.pos, 2.0), 5.0)
					hud.toast("The Pale Lady is gone, as if she had never been")
			"robbed":
				if e.ship == player.id: hud.toast("%s took half your cargo. Find them and take it back!" % e.name)
			"revenge":
				if e.ship == player.id: hud.toast("%s is sunk!   +%d gold bounty   ·   your goods lie in the wreck" % [e.name, e.gold] if e.gold > 0 else "%s was sunk by others. Your goods lie in the wreck" % e.name)
			"watched":
				if e.ship == player.id: hud.toast("A patrol is looking at you. Get away or hide!")
			"bottle":
				if e.ship == player.id:
					Fx.play("loot", _on_sea(e.pos, 1.0), 1.5)
					hud.toast("A sketch in a bottle! Somewhere near %s" % sim.map.ports[e.near].name)
			"salvage":
				if e.ship == player.id:
					Fx.play("loot", _on_sea(e.pos, 1.0), 2.5)
					hud.toast("%s   +%d gold%s" % ["Treasure!   +40 XP" if e.chest else "From the wreck:", e.gold, "   +%d goods" % e.goods if e.goods > 0 else ""])
					if e.prize != "": hud.toast("Found: %s" % e.prize)
					_save_captain()
			"cannon":
				if near:
					var at: Vector3 = views[e.ship].muzzle(e.side, e.gun) + Vector3(e.dir.x, 0, e.dir.y) * 1.2
					Fx.play("muzzle", at, 2.3, -(e.dir as Vector2).angle())
					Fx.play("flash", at, 1.15)
					var s: ShipState = sim.ships.get(e.ship)
					if s != null:
						views[e.ship].kick(-signf(s.starboard().dot(e.dir)))
					if e.ship == player.id: rig.shake(0.10)
			"mortar":
				if near:
					Fx.play("muzzle", _on_sea(e.pos, 4.0), 3.2)
					Fx.play("flash", _on_sea(e.pos, 4.5), 1.4)
				if e.ship == player.id or (e.target as Vector2).distance_to(player.pos) < 60.0:
					_show_marker(e.target, e.radius, e.time)
			"throw":
				if near: Fx.play("muzzle", _on_sea(e.pos, 4.0), 1.4)
				if e.ship == player.id: _show_marker(e.target, e.radius, e.time, AimGuide.barrel_paint(e.barrel))
			"light":
				if near and e.kind != "fire":
					Fx.play("dust" if e.kind == "fog" else "splash", _on_sea(e.pos), 2.4)
					_ring(e.pos, 9.0, 2.4)
				elif near:
					Fx.play("flash", _on_sea(e.pos, 0.5), 3.0)
					Fx.play("dust", _on_sea(e.pos), 2.4)
			"splash":
				if near:
					Fx.play("splash", _on_sea(e.pos), 1.9)
					_ring(e.pos, 4.5, 2.4)
			"dust":
				if near: Fx.play("dust", Vector3(e.pos.x, maxf(0.0, sim.map.height_at(e.pos)), e.pos.y), 1.6)
			"hit":
				if near: Fx.play("hit", _on_sea(e.pos, maxf(1.0, e.height)), 1.8, PI - (e.dir as Vector2).angle())
				if e.ship == player.id: rig.shake(0.22)
				if e.by == player.id: hud.hit_confirm()
			"blast":
				if near:
					Fx.play("splash" if e.water else "dust", _on_sea(e.pos), float(e.radius) * 0.42)
					Fx.play("blast", _on_sea(e.pos, 1.0), float(e.radius) * 0.28)
					if e.water: _ring(e.pos, float(e.radius) * 1.5, 3.4)
					rig.shake(0.35)
			"ram":
				if near:
					var hard := clampf(float(e.damage) / 250.0, 0.2, 1.0)
					Fx.play("hit", _on_sea(e.pos, 1.5), 1.6 + hard * 2.0)
					Fx.play("splash", _on_sea(e.pos), 1.6 + hard * 1.6)
					_ring(e.pos, 7.0 + hard * 8.0, 2.8)
					if player.id in [e.ship, e.other]: rig.shake(0.3 + hard * 0.5)
				if e.ship == player.id: hud.toast("Rammed the %s   %d damage" % [sim.ships[e.other].def.name, roundi(e.damage)])
				elif e.other == player.id: hud.toast("Rammed by the %s   %d damage" % [sim.ships[e.ship].def.name, roundi(e.damage)])
			"dash":
				if near and sim.ships.has(e.ship):
					var at: Vector2 = sim.ships[e.ship].pos
					Fx.play("splash", _on_sea(at), 2.4)
					_ring(at, 12.0, 2.4)
			"anchor":
				if near and sim.ships.has(e.ship):
					var bow: ShipState = sim.ships[e.ship]
					var at: Vector2 = bow.pos + bow.forward() * float(bow.def.length) * 0.5
					Fx.play("splash", _on_sea(at), 1.6)
					_ring(at, 6.0, 2.4)
			"shiver":
				if e.ship == player.id: hud.toast("Missed! The sails shiver")
			"bump", "ground":
				if near:
					Fx.play("hit", _on_sea(e.pos, 1.0), 1.2)
					if e.type == "bump" or e.ship == player.id: rig.shake(0.2)
				if e.type == "ground" and e.ship == player.id: hud.toast("Aground! Steer for deeper water.")
			"ability":
				if near and sim.ships.has(e.ship):
					Fx.play("buff", _on_sea(sim.ships[e.ship].pos, 1.0), float(sim.ships[e.ship].def.length) * 0.35)
			"loot":
				Fx.play("loot", _on_sea(e.pos, 1.0), 1.5)
				hud.toast("+%d gold" % e.gold if e.good == "" else "+%d %s" % [e.n, e.good])
			"news":
				hud.toast("News: %s is short of %s and pays well" % [sim.map.ports[e.port].name, (e.good as String).to_lower()])
			"ambush":
				if e.ship == player.id: hud.toast("Pirates have been waiting for you!")
			"contract":
				if e.ship == player.id:
					if e.done:
						hud.toast("Contract done   +%d gold   +%d XP" % [e.gold, e.xp])
						if e.prize != "": hud.toast("Taken from the pirate: %s" % e.prize)
					else:
						hud.toast("Contract lost: %s" % e.why)
					_save_captain()
			"sink":
				if near:
					Fx.play("sink", _on_sea(e.pos, 2.0), 3.0)
					Fx.play("blast", _on_sea(e.pos, 2.0), 3.6)
					_ring(e.pos, 22.0, 5.0)
				if e.ship == player.id: hud.toast("Your ship is lost!")
				elif e.by == player.id: hud.toast("%s sunk   +%d XP" % [sim.ships[e.ship].def.name, e.xp] if e.xp > 0 else "You sank a friend: %s" % sim.ships[e.ship].def.name)
	sim.events.clear()

func _on_sea(p: Vector2, up := 0.0) -> Vector3:
	return Vector3(p.x, ocean.height(p) + up, p.y)

func _draw_swarms(alpha: float, delta: float) -> void:
	var mm := _balls.multimesh
	var n := 0
	var kegs := 0
	for b in sim.shots:
		var p: Vector2 = (b.prev as Vector2).lerp(b.pos, alpha)
		if p.distance_squared_to(player.pos) > 400.0 * 400.0: # too far to see a ball
			continue
		if b.barrel >= 0:
			if kegs < _barrels.multimesh.instance_count:
				var tumble := Basis(Vector3(b.dir.y, 0, -b.dir.x), -float(b.t) * float(b.dist) * 0.16)
				_barrels.multimesh.set_instance_color(kegs, BARREL_TINT[b.barrel])
				_barrels.multimesh.set_instance_transform(kegs, Transform3D(tumble.scaled(Vector3.ONE * 1.5), Vector3(p.x, lerpf(b.prev_h, b.h, alpha), p.y)))
				kegs += 1
			continue
		Fx.salvo.follow(b, p)
		mm.set_instance_transform(n, Transform3D(Basis().scaled(Vector3.ONE * (2.4 if b.radius > 0.0 else 1.0)), Vector3(p.x, lerpf(b.prev_h, b.h, alpha), p.y)))
		n += 1
		if n == mm.instance_count:
			break
	mm.visible_instance_count = n
	Fx.salvo.draw_paths(delta)
	_barrels.multimesh.visible_instance_count = kegs
	mm = _crates.multimesh
	mm.visible_instance_count = mini(sim.crates.size(), mm.instance_count)
	for i in mm.visible_instance_count:
		var c := sim.crates[i]
		var basis_ := Basis.from_euler(Vector3(sin(sim.time * 1.3 + c.id) * 0.25, float(c.id) + sim.time * 0.2, cos(sim.time * 1.1 + c.id) * 0.25))
		mm.set_instance_transform(i, Transform3D(basis_, _on_sea(c.pos, 0.25)))
	for k in 2:
		var list := sim.wrecks if k else sim.bottles
		mm = _finds[k].multimesh
		mm.visible_instance_count = mini(list.size(), mm.instance_count)
		for i in mm.visible_instance_count:
			var f := list[i]
			var sway := Vector3(sin(sim.time * 0.9 + f.id) * (0.05 if k else 0.3), f.id * 2.4, cos(sim.time * 0.7 + f.id) * (0.05 if k else 0.3))
			mm.set_instance_transform(i, Transform3D(Basis.from_euler(sway), _on_sea(f.pos, 0.0)))
	if sim.time > _glint: # rings on the water draw the eye
		_glint = sim.time + 1.6
		for f in sim.bottles + sim.wrecks:
			if (f.pos as Vector2).distance_to(player.pos) < 170.0: _ring(f.pos, 5.0, 1.5)
		if not player.chart.is_empty() and player.pos.distance_to(player.chart.pos) < Salvage.CLOSE: _ring(player.chart.pos, 14.0, 1.6)

func _draw_zones(alpha: float, delta: float) -> void:
	var live := {}
	for z in sim.zones:
		if z.kind == "whirl": continue # built into the ocean itself
		live[z.id] = true
		if not _zone_views.has(z.id):
			var v := ZoneView.new()
			add_child(v)
			v.setup(z, ocean)
			_zone_views[z.id] = v
		_zone_views[z.id].update(z, alpha, delta, ocean, views[player.id].flat_pos)
	for id: int in _zone_views.keys():
		if not live.has(id):
			_zone_views[id].queue_free()
			_zone_views.erase(id)

# --- Scene setup ------------------------------------------------------------

func _ring(at: Vector2, radius: float, life: float) -> void:
	if _rings.size() >= 64:
		_rings.pop_front()
	_rings.append({ pos = at, radius = radius, life = life, age = 0.0 })

func _draw_rings(delta: float) -> void:
	for r in _rings:
		r.age += delta
	_rings = _rings.filter(func(r: Dictionary) -> bool: return r.age < r.life)
	var mm := _ripples.multimesh
	mm.visible_instance_count = _rings.size()
	for i in _rings.size():
		var r := _rings[i]
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(r.radius, 1, r.radius)), Vector3(r.pos.x, 0.0, r.pos.y)))
		mm.set_instance_custom_data(i, Color(r.age / r.life, 0, 0, 0))

func _ripple_mesh() -> Mesh:
	var m := PlaneMesh.new()
	m.size = Vector2(2, 2)
	m.subdivide_width = 7
	m.subdivide_depth = 7
	m.material = Look.ripple
	return m

func _swarm(mesh: Mesh, count: int, custom := false, tinted := false) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = custom
	mm.use_colors = tinted
	mm.mesh = mesh
	mm.instance_count = count
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3(-900, -50, -900), Vector3(1800, 200, 1800))
	var n := MultiMeshInstance3D.new()
	n.multimesh = mm
	add_child(n)
	return n

func _ball_mesh() -> Mesh:
	var m := SphereMesh.new()
	m.radius = 0.36
	m.height = 0.72
	m.radial_segments = 8
	m.rings = 4
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.07, 0.07, 0.08)
	m.material = mat
	return m

func _barrel_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := Color(0.55, 0.33, 0.16)
	ShipBuilder._cylinder(st, Vector3(0, -0.75, 0), Vector3(0, 0, 0), 0.45, 0.62, wood, 10)
	ShipBuilder._cylinder(st, Vector3(0, 0, 0), Vector3(0, 0.75, 0), 0.62, 0.45, wood, 10)
	ShipBuilder._cylinder(st, Vector3(0, -0.76, 0), Vector3(0, -0.75, 0), 0.0, 0.45, wood, 10)
	for y: float in [-0.5, 0.3]:
		ShipBuilder._cylinder(st, Vector3(0, y, 0), Vector3(0, y + 0.2, 0), 0.60, 0.60, Color(0.85, 0.25, 0.12), 10)
	st.generate_normals()
	st.set_material(Look.solid)
	return st.commit()

func _crate_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	ShipBuilder._box(st, Vector3.ZERO, Vector3(0.95, 0.75, 0.95), Color(0.66, 0.45, 0.24))
	for y: float in [-0.5, 0.5]:
		ShipBuilder._box(st, Vector3(0, y, 0), Vector3(1.02, 0.12, 1.02), Color(0.92, 0.72, 0.30))
	st.generate_normals()
	st.set_material(Look.solid)
	return st.commit()

func _bottle_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var glass := Color(0.30, 0.75, 0.50)
	var tilt := Vector3(0.35, 1.0, 0.0).normalized()
	var at := func(h: float) -> Vector3: return tilt * h
	ShipBuilder._cylinder(st, at.call(-0.6), at.call(0.9), 0.55, 0.55, glass, 9)
	ShipBuilder._cylinder(st, at.call(0.9), at.call(1.35), 0.55, 0.2, glass, 9)
	ShipBuilder._cylinder(st, at.call(1.35), at.call(1.9), 0.2, 0.2, glass, 7)
	ShipBuilder._cylinder(st, at.call(1.9), at.call(2.2), 0.24, 0.2, Color(0.80, 0.58, 0.34), 7)
	ShipBuilder._cylinder(st, at.call(0.1), at.call(0.6), 0.58, 0.58, Color(0.97, 0.90, 0.70), 9)
	st.generate_normals()
	st.set_material(Look.solid)
	return st.commit()

func _wreck_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := Color(0.36, 0.25, 0.17)
	var lean := Vector3(0.45, 1.0, 0.15).normalized()
	ShipBuilder._cylinder(st, lean * -3.0, lean * 6.5, 0.32, 0.18, wood, 7)
	ShipBuilder._cylinder(st, lean * 4.4 + Vector3(-0.8, 0.5, -2.4), lean * 4.4 + Vector3(0.8, -0.5, 2.4), 0.13, 0.13, wood, 5)
	for i in 4: # what is left of the sail, and planks about it
		ShipBuilder._box(st, lean * 3.5 + Vector3(0.1 * i, -0.3 * (i % 2), -1.5 + i * 0.95), Vector3(0.08, 1.7 - 0.5 * (i % 3), 0.85), Color(0.86, 0.80, 0.66))
		ShipBuilder._box(st, Vector3(cos(i * 1.9) * 3.2, 0.1, sin(i * 1.9) * 3.2), Vector3(2.0 - i * 0.3, 0.16, 0.45), wood.lightened(0.12 * (i % 2)))
	st.generate_normals()
	st.set_material(Look.solid)
	return st.commit()

func _target_marker() -> void:
	var t := TorusMesh.new()
	t.inner_radius = 0.93
	t.outer_radius = 1.0
	t.ring_segments = 4
	t.rings = 40
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.45, 0.2, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	t.material = mat
	_marker_paint = mat
	_marker = MeshInstance3D.new()
	_marker.mesh = t
	_marker.visible = false
	add_child(_marker)

func _show_marker(at: Vector2, radius: float, time: float, paint := AimGuide.FIRE) -> void:
	_marker_paint.albedo_color = Color(paint, 0.9)
	_marker.position = Vector3(at.x, 0.8, at.y)
	_marker.visible = true
	_marker.scale = Vector3(radius * 1.8, 1, radius * 1.8)
	var tw := create_tween()
	tw.tween_property(_marker, "scale", Vector3(radius, 1, radius), time)
	tw.tween_callback(func() -> void: _marker.visible = false)

# --- Progress ---------------------------------------------------------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		_save_captain()

func quit_game() -> void:
	if not player.alive:
		sim.respawn(player) # leaving does not save what sinking costs
	_save_captain()
	get_tree().quit()

## Only what the player has changed is written, so the rest keeps its default.
func save_setting(key: String, value: Variant) -> void:
	if not persist:
		return
	var f := ConfigFile.new()
	f.load(SETTINGS)
	f.set_value("view", key, value)
	f.save(SETTINGS)

func is_fullscreen() -> bool:
	return get_window().mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]

func set_fullscreen(on: bool) -> void:
	if on != is_fullscreen():
		get_window().mode = Window.MODE_EXCLUSIVE_FULLSCREEN if on else Window.MODE_WINDOWED

func _load_settings() -> void:
	var f := ConfigFile.new()
	if persist and f.load(SETTINGS) == OK:
		hud.harm_shown = clampi(int(f.get_value("view", "damage", 1)), 0, 2)
		if f.has_section_key("view", "fullscreen") and not OS.has_feature("mobile"):
			set_fullscreen(bool(f.get_value("view", "fullscreen")))

func _save_captain() -> void:
	_saved = 0.0
	if not persist or player == null:
		return
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({ ship = player.def.id, gold = player.gold, bank = player.bank, xp = player.xp, cargo = player.cargo, paid = player.paid, contract = Contracts.to_save(player), barrels = player.barrels, gear = player.gear, gear_owned = player.gear_owned, upgrades = player.upgrades, hull = player.hp / float(player.def.hp), standing = player.standing, towns = sim.map.ports.map(func(p: Dictionary) -> float: return p.growth), chart = [player.chart.pos.x, player.chart.pos.y] if not player.chart.is_empty() else [], version = 1 }))

## Saves from before gear existed simply have none. Anything unknown is dropped.
func _load_gear(d: Dictionary) -> void:
	var owned: Dictionary = d.gear_owned if d.get("gear_owned") is Dictionary else {}
	var fitted: Dictionary = d.gear if d.get("gear") is Dictionary else {}
	for id: String in owned:
		if Gear.ITEMS.has(id) and int(owned[id]) > 0:
			player.gear_owned[id] = mini(int(owned[id]), Gear.top_grade(id))
	for place: String in fitted:
		var id := str(fitted[place])
		if player.gear_owned.has(id) and Gear.ITEMS[id].place == place:
			player.gear[place] = id

## Standing, towns and the sketch. Missing or broken values leave things as at the start.
func _load_world(d: Dictionary) -> void:
	var list := func(key: String, size: int) -> Array:
		var a: Array = d[key] if d.get(key) is Array else []
		return a if a.size() == size and a.all(func(v: Variant) -> bool: return v is float and is_finite(v)) else []
	var standing: Array = list.call("standing", 2)
	for i in standing.size():
		player.standing[i] = clampf(standing[i], -100.0, 100.0)
	var towns: Array = list.call("towns", sim.map.ports.size())
	for i in towns.size():
		sim.map.ports[i].growth = maxf(0.0, towns[i])
		sim.map.ports[i].level = Towns.level_for(sim.map.ports[i].growth)
		land.show_level(i, sim.map.ports[i].level)
	var chart: Array = list.call("chart", 2)
	if not chart.is_empty():
		var at := Vector2(chart[0], chart[1])
		player.chart = { pos = at, near = sim.map.nearest_port(at).number }

func _load_captain() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "nosave": persist = false
		if a == "touch": touch = true
	if not persist or not FileAccess.file_exists(SAVE):
		return
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	if d is Dictionary and ShipCatalog.has(str(d.get("ship", ""))):
		_load_gear(d)
		var levels: Dictionary = d.upgrades if d.get("upgrades") is Dictionary else {}
		for part in Upgrades.PARTS:
			var n := clampi(int(levels.get(part, 0)), 0, Upgrades.top(ShipCatalog.by_id(d.ship).tier))
			if n > 0: player.upgrades[part] = n
		player.setup(d.ship)
		player.hp = float(player.def.hp) * clampf(float(d.get("hull", 1.0)), 0.05, 1.0)
		player.gold = int(d.get("gold", 0))
		player.bank = maxi(0, int(d.get("bank", 0)))
		player.xp = int(d.get("xp", 0))
		var order: Array = d.get("barrels", []) if d.get("barrels") is Array else []
		for i in mini(order.size(), SimWorld.BARRELS.size()):
			var kind := int(order[i])
			if kind >= 0 and kind < SimWorld.BARRELS.size():
				sim.carry(player, i, kind)
		player.contract = Contracts.from_save(sim, d.get("contract"))
		_load_world(d)
		var paid: Dictionary = d.paid if d.get("paid") is Dictionary else {}
		for g in Market.GOODS:
			var n := int((d.get("cargo", {}) as Dictionary).get(g, 0))
			if n > 0:
				player.cargo[g] = n
				player.paid[g] = float(paid.get(g, 0.0))
