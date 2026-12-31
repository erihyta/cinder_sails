class_name Hud
extends Control
## Everything on the glass: captain card, wind rose, minimap, guns, port screen,
## and on-screen controls when there is a touchscreen.

const BOLD := preload("res://client/ui/fonts/Rajdhani-Bold.ttf")
const MEDIUM := preload("res://client/ui/fonts/Rajdhani-Medium.ttf")
const INK := Color(0.035, 0.095, 0.135, 0.80)
const LINE := Color(0.87, 0.72, 0.42, 0.75)
const GOLD := Color(1.0, 0.82, 0.42)
const PAPER := Color(0.95, 0.93, 0.86)
const DIM := Color(0.68, 0.76, 0.78)
const RED := Color(0.90, 0.33, 0.25)
const GREEN := Color(0.45, 0.78, 0.45)
const ABILITY_NAMES := { press_sail = "Press Sail", rapid_fire = "Rapid Fire", repair_crew = "Repair Crew", brace = "Brace", mortar = "Mortar" }

const SHIELD := Color(0.45, 0.78, 1.0)
const HARM_LIFE := 1.3 ## seconds a damage number stays after it last grew
const BARREL_SHORT: Array[String] = ["Blast", "Fire", "Repair", "Fog", "Ram", "Whirl"]
const BARREL_ABOUT: Array[String] = [
	"Blows up where it lands: heavy damage, shoves ships and clears fog.",
	"Burning patch that drifts downwind. Hurts everyone, you too.",
	"Patch that mends you and your friends while inside, and puts out fire.",
	"Nobody can aim into it, out of it or through it, except from close by.",
	"Four seconds of half as much speed again, with little rudder. A ram with it does double damage; hit nobody and your sails shiver.",
	"Pulls ships in and turns them, small ones most, you too. Run with it along the rim for speed."]

var game: Node3D
var _map_tex: ImageTexture
var _toasts: Array[Dictionary] = []
var _hit := 0.0
var _panel: PanelContainer
var _body: VBoxContainer
var _prompt: Button
var harm_shown := 1 ## 0 no damage numbers, 1 what you deal and take, 2 everyone's
var _harm: Array[Dictionary] = [] ## {ship, by, amount, born, told, at, side}
var _clock := 0.0
var _forget: Button ## throws the treasure sketch away
var _menu: Control
var _full: CheckButton
var _numbers: OptionButton
var _admin: Control
var _purse: Label
var _giving_up := "" ## ship asked for once, while the one in hand has upgrades to lose
var _tab := "Market" ## page of the port screen
var _deal_note := "" ## what the last trade came to
var _stale := 0.0 ## seconds since the port screen was filled
var _dive: Button
var _drop: Button ## touch button of the bow anchor
var _throws: Array[Button] = [] ## touch buttons of the barrel slots

func setup(g: Node3D) -> void:
	game = g
	theme = _make_theme()
	_map_tex = _bake_map(g.sim.map)
	_prompt = Button.new()
	_prompt.text = "Enter port  [F]"
	_prompt.pressed.connect(toggle_port)
	_prompt.visible = false
	_prompt.focus_mode = Control.FOCUS_NONE
	add_child(_prompt)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 206)
	_forget = Button.new()
	_forget.text = "Throw away" if g.touch else "Throw away  [N]"
	_forget.focus_mode = Control.FOCUS_NONE
	_forget.visible = false
	_forget.pressed.connect(func() -> void: game.drop_chart())
	add_child(_forget)
	_dive = Button.new()
	_dive.visible = false
	_dive.text = "Dive"
	_dive.focus_mode = Control.FOCUS_NONE
	_dive.custom_minimum_size.x = 260
	_dive.button_down.connect(func() -> void: game.dive = true)
	_dive.button_up.connect(func() -> void: game.dive = false)
	add_child(_dive)
	_dive.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM, Control.PRESET_MODE_MINSIZE, 206)
	_panel = PanelContainer.new()
	_panel.visible = false
	_panel.custom_minimum_size = Vector2(1400, 0) # as wide as the widest page, so the tabs stay put
	var solid := theme.get_stylebox("panel", "PanelContainer").duplicate() as StyleBoxFlat
	solid.bg_color.a = 0.95
	_panel.add_theme_stylebox_override("panel", solid)
	add_child(_panel)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 10)
	_panel.add_child(_body)
	if g.touch:
		_touch_controls()
	_make_menu()

func toast(text: String) -> void:
	for old in _toasts:
		if old.text == text:
			old.age = 0.18
			return
	_toasts.append({ text = text, age = 0.0 })
	if _toasts.size() > 4:
		_toasts.pop_front()

func hit_confirm() -> void:
	_hit = 1.0

## Either the port or the menu is up, so the keys must not steer the ship.
func panel_open() -> bool:
	return port_open() or menu_open()

func port_open() -> bool:
	return _panel != null and _panel.visible

func menu_open() -> bool:
	return _menu != null and (_menu.visible or _admin != null and _admin.visible)

func _process(delta: float) -> void:
	if game == null:
		return
	_hit = maxf(0.0, _hit - delta * 3.0)
	_clock += delta
	_harm = _harm.filter(func(n: Dictionary) -> bool: return _clock - n.told < HARM_LIFE)
	_forget.visible = not game.player.chart.is_empty() and not panel_open()
	for t in _toasts:
		t.age += delta
	_toasts = _toasts.filter(func(t: Dictionary) -> bool: return t.age < 5.0)
	var port: Dictionary = game.sim.port_in_reach(game.player)
	_prompt.visible = not port.is_empty() and not panel_open()
	var site := Salvage.site(game.sim, game.player) if port.is_empty() and game.player.alive else {}
	_dive.visible = not site.is_empty() and not panel_open()
	if _dive.visible:
		var what: String = "the treasure" if site.has("chest") else "the " + site.wreck.name
		_dive.text = "Diving   %d%%" % int(game.player.dive * 100.0) if game.player.dive > 0.0 else ("Dive for %s  [hold F]" % what if game.player.vel.length() < Salvage.STILL else "Stop to dive for %s" % what)
	else:
		game.dive = false
	if port_open() and port.is_empty():
		_panel.visible = false
	if port_open():
		_panel.position = Vector2((size.x - _panel.size.x) * 0.5, maxf(0.0, (size.y - 700.0) * 0.5))
		_stale += delta
		if _stale > 2.0 and _tab in ["Market", "Contracts"] and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not menu_open():
			_fill_port() # prices and boards move on while you look
	if _drop != null:
		_drop.visible = game.player.def.anchor > 0.0
	for i in _throws.size():
		_throws[i].visible = i < game.player.slots
		_throws[i].text = BARREL_SHORT[game.player.barrels[i]]
	queue_redraw()

# --- Drawing ----------------------------------------------------------------

func _draw() -> void:
	if game == null:
		return
	_ship_tags()
	_harm_numbers()
	_captain_card(Vector2(22, 22))
	_wind_rose(Vector2(size.x - 104, 112), 72.0)
	_contract_card(Vector2(22, 208))
	var below := 208.0 if game.player.contract.is_empty() else 292.0
	if _rival_card(Vector2(22, below)):
		below += 84.0
	_sketch(Vector2(22, below) if below < (210.0 if game.touch else 300.0) else Vector2(364, 22)) # clear of the touch buttons
	if not game.touch:
		_minimap(Rect2(size.x - 242, size.y - 242, 220, 220))
	_gunnery(Vector2(size.x * 0.5, size.y - 74))
	var y := 46.0
	for t in _toasts:
		var a := clampf(5.0 - t.age, 0.0, 1.0) * clampf(t.age * 6.0, 0.0, 1.0)
		var width := BOLD.get_string_size(t.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 23).x
		var px := clampi(int(23.0 * (size.x - 744.0) / maxf(1.0, width)), 17, 23)
		width = BOLD.get_string_size(t.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		draw_rect(Rect2((size.x - width) * 0.5 - 15, y - 23, width + 30, 31), Color(INK, a * 0.76))
		_text(Vector2(size.x * 0.5, y), t.text, px, Color(PAPER, a), BOLD, 0.5, Color(0, 0.05, 0.08, a * 0.8))
		y += 32.0

func _text(at: Vector2, s: String, px: int, col := PAPER, font: Font = MEDIUM, align := 0.0, outline := Color(0, 0.05, 0.08, 0.6)) -> float:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	at.x -= w * align
	draw_string_outline(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 5, outline)
	draw_string(font, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	return w

func _card(r: Rect2) -> void:
	draw_style_box(get_theme_stylebox("panel", "PanelContainer"), r)

func _bar(r: Rect2, v: float, col: Color) -> void:
	draw_rect(r, Color(0, 0, 0, 0.45))
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(v, 0.0, 1.0), r.size.y)), col)
	draw_rect(Rect2(r.position, Vector2(r.size.x * clampf(v, 0.0, 1.0), r.size.y * 0.4)), Color(1, 1, 1, 0.13))

func _captain_card(o: Vector2) -> void:
	var p: ShipState = game.player
	_card(Rect2(o, Vector2(330, 176)))
	o += Vector2(18, 32)
	var w := _text(o, p.def.name, 27, GOLD, BOLD)
	_text(o + Vector2(w + 10, 0), "%s · Tier %d" % [(p.def.cls as String).capitalize(), p.def.tier], 18, DIM)
	_bar(Rect2(o + Vector2(0, 14), Vector2(294, 18)), p.hp / float(p.def.hp), RED.lerp(GREEN, p.hp / float(p.def.hp)))
	_text(o + Vector2(6, 29), "Hull %d / %d" % [ceili(p.hp), p.def.hp], 16, PAPER, BOLD)
	_bar(Rect2(o + Vector2(0, 38), Vector2(294, 12)), p.sail_hp, Color(0.80, 0.77, 0.66))
	_text(o + Vector2(6, 49), "Sails", 13, PAPER, BOLD)
	_text(o + Vector2(0, 80), "%d gold" % p.gold, 21, GOLD, BOLD)
	_text(o + Vector2(294, 80), "Hold %d / %d" % [p.cargo_used(), p.def.cargo], 18, DIM, MEDIUM, 1.0)
	# Captain XP towards the next tier.
	var tier := ShipCatalog.tier_for_xp(p.xp)
	var from := ShipCatalog.xp_for_tier(tier)
	var to := ShipCatalog.xp_for_tier(tier + 1) if tier < ShipCatalog.MAX_TIER else from
	_bar(Rect2(o + Vector2(0, 98), Vector2(294, 8)), 1.0 if to == from else float(p.xp - from) / (to - from), Color(0.42, 0.68, 0.90))
	_text(o + Vector2(0, 126), "Captain, tier %d" % tier, 17, PAPER)
	_text(o + Vector2(294, 126), "%d / %d XP" % [p.xp, to], 17, DIM, MEDIUM, 1.0)

func _rival_card(o: Vector2) -> bool:
	var r: ShipState = game.sim.ships.get(game.player.rival)
	if r == null:
		return false
	_card(Rect2(o, Vector2(330, 74)))
	_text(o + Vector2(18, 30), "%s has your cargo" % r.captain, 18, RED.lightened(0.25), BOLD)
	_text(o + Vector2(18, 56), "%d m   ·   tier %d   ·   %d gold bounty" % [roundi(r.pos.distance_to(game.player.pos)), r.def.tier, Wonders.bounty(r)], 17, PAPER)
	return true

## A piece of coast without a name. The treasure is at the cross.
## Hits on the same ship by the same hand soon after each other add up in one number.
func add_harm(ship: int, by: int, amount: float, stopped := 0.0) -> void:
	var me: int = game.player.id
	if harm_shown == 0 or harm_shown == 1 and me not in [ship, by] or not game.views.has(ship):
		return
	for n in _harm:
		if n.ship == ship and n.by == by and _clock - n.born < 1.2:
			n.amount += amount + stopped
			n.stopped += stopped
			n.told = _clock
			return
	_harm.append({ ship = ship, by = by, amount = amount + stopped, stopped = stopped, born = _clock, told = _clock, at = game.views[ship].position, side = (_harm.size() * 7 % 5 - 2) * 13.0 })

func _harm_numbers() -> void:
	var cam: Camera3D = game.rig.cam
	var me: ShipState = game.player
	for n in _harm:
		if n.amount < 1.0:
			continue
		if game.views.has(n.ship):
			var v: ShipView = game.views[n.ship]
			n.at = v.position
			if n.by != me.id and me.hostile_to(v.state) and not game.sim.can_see(me, v.state):
				continue
		var at: Vector3 = n.at + Vector3(0, 5, 0)
		if cam.is_position_behind(at) or at.distance_to(cam.global_position) > 420.0:
			continue
		var age: float = _clock - n.told
		var pop := 1.0 + 0.35 * maxf(0.0, 1.0 - age / 0.15) # jumps when it grows
		var big := clampf(sqrt(float(n.amount)) * 1.1, 0.0, 16.0)
		var mine: bool = n.by == me.id and n.ship != me.id
		var paint := RED.lightened(0.15) if n.ship == me.id else (GOLD if mine else DIM)
		if n.stopped > float(n.amount) * 0.5: paint = SHIELD # the bars took most of it
		var a := clampf((HARM_LIFE - age) / 0.5, 0.0, 1.0)
		var c := cam.unproject_position(at) + Vector2(n.side, -30.0 - 34.0 * (_clock - n.born))
		_text(c, "%d" % roundi(n.amount), roundi((18.0 + big if n.ship == me.id or mine else 17.0) * pop), Color(paint, a), BOLD, 0.5, Color(0, 0.05, 0.08, a * 0.85))

func _sketch(o: Vector2) -> void:
	var chart: Dictionary = game.player.chart
	if chart.is_empty():
		return
	_card(Rect2(o, Vector2(300, 262)))
	_forget.position = o + Vector2(12, 218)
	_forget.size = Vector2(276, 34)
	var r := Rect2(o + Vector2(12, 12), Vector2(276, 146))
	var span := Vector2(210, 210.0 * r.size.y / r.size.x)
	var full := Vector2(WorldMap.SIZE, WorldMap.SIZE)
	draw_rect(r, Color(0.80, 0.70, 0.50))
	draw_texture_rect_region(_map_tex, r, Rect2((chart.pos + full * 0.5 - span * 0.5) / full * WorldMap.N, span / full * WorldMap.N), Color(1.0, 0.86, 0.62, 0.72))
	var c := r.get_center()
	for d: Vector2 in [Vector2(7, 7), Vector2(7, -7)]:
		draw_line(c - d, c + d, Color(0.75, 0.10, 0.06), 4.0, true)
	_text(o + Vector2(150, 206), "lie still over the X and dive" + ("" if game.touch else " [F]"), 16, PAPER, MEDIUM, 0.5)
	_text(o + Vector2(150, 182), "Treasure near " + game.sim.map.ports[chart.near].name, 17, GOLD, BOLD, 0.5)

func _contract_card(o: Vector2) -> void:
	var c: Dictionary = game.player.contract
	if c.is_empty():
		return
	_card(Rect2(o, Vector2(330, 74)))
	_text(o + Vector2(18, 30), Contracts.title(game.sim, c), 18, GOLD, BOLD)
	var left := maxi(0, int(c.left))
	_text(o + Vector2(18, 56), "%d m   ·   %d:%02d left" % [roundi(game.player.pos.distance_to(Contracts.goal(game.sim, c))), left / 60, left % 60], 17, PAPER if left > 45 else RED.lightened(0.25))

## Rotates with the camera, so "up" is always up-screen.
func _wind_rose(c: Vector2, r: float) -> void:
	var p: ShipState = game.player
	var turn: float = -game.rig.yaw
	var on_screen := func(world: float) -> Vector2: return Vector2.from_angle(world).rotated(-turn)
	draw_circle(c, r + 10.0, INK)
	draw_arc(c, r + 10.0, 0, TAU, 64, LINE, 2.0, true)
	draw_arc(c, r + 1.0, 0, TAU, 96, Color(LINE, 0.56), 1.0, true)
	draw_arc(c, r * 0.62, 0, TAU, 64, Color(LINE, 0.25), 1.0, true)
	for i in 64:
		var d: Vector2 = on_screen.call(TAU * i / 64.0)
		if i % 4:
			draw_line(c + d * (r + 6.0), c + d * (r + 3.0), Color(LINE, 0.53), 1.0, true)
			continue
		draw_line(c + d * (r + 5.0), c + d * (r - (4.0 if i % 16 == 0 else -1.0)), Color(LINE, 0.8), 2.0, true)
	_text(c + (on_screen.call(-PI / 2.0) as Vector2) * (r - 13.0) + Vector2(0, 6), "N", 18, GOLD, BOLD, 0.5)
	# Dead zone into the wind.
	var into: float = (on_screen.call(game.sim.wind_to + PI) as Vector2).angle()
	var fan := PackedVector2Array([c])
	for i in 13:
		fan.append(c + Vector2.from_angle(into + lerpf(-0.62, 0.62, i / 12.0)) * (r - 4.0))
	draw_colored_polygon(fan, Color(RED, 0.26))
	# Wind streamers.
	var wd: Vector2 = on_screen.call(game.sim.wind_to)
	for k: float in [-0.32, 0.0, 0.32]:
		var tip := c + wd * r * (0.80 if k == 0.0 else 0.62) + wd.orthogonal() * r * k
		var tail := tip - wd * r * (1.35 if k == 0.0 else 1.0)
		draw_line(tail, tip, Color(0.62, 0.88, 0.95, 0.85), 3.0, true)
		draw_colored_polygon(PackedVector2Array([tip + wd * 9.0, tip + wd.orthogonal() * 6.0, tip - wd.orthogonal() * 6.0]), Color(0.62, 0.88, 0.95))
	# The way to the contract.
	if not p.contract.is_empty():
		var g: Vector2 = on_screen.call((Contracts.goal(game.sim, p.contract) - p.pos).angle())
		var tip := c + g * (r + 8.0)
		draw_colored_polygon(PackedVector2Array([tip + g * 9.0, tip + g.orthogonal() * 9.0 - g * 7.0, tip - g.orthogonal() * 9.0 - g * 7.0]), GREEN)
	var rival: ShipState = game.sim.ships.get(p.rival)
	if rival != null:
		var g: Vector2 = on_screen.call((rival.pos - p.pos).angle())
		var tip := c + g * (r + 8.0)
		draw_colored_polygon(PackedVector2Array([tip + g * 9.0, tip + g.orthogonal() * 9.0 - g * 7.0, tip - g.orthogonal() * 9.0 - g * 7.0]), RED)
	# Our hull.
	var h: Vector2 = on_screen.call(p.heading)
	var s := h.orthogonal()
	draw_colored_polygon(PackedVector2Array([c + h * 27.0, c + s * 9.0 + h * 6.0, c + s * 8.0 - h * 21.0, c - s * 8.0 - h * 21.0, c - s * 9.0 + h * 6.0]), GOLD)
	var off := Sailing.off_wind_degrees(p.heading, game.sim.wind_to)
	_text(c + Vector2(0, r + 36), Sailing.point_name(off), 20, PAPER, BOLD, 0.5)
	_text(c + Vector2(0, r + 58), "%.1f kn   ·   drive %d%%" % [absf(p.speed), roundi(Sailing.efficiency(off, Sailing.square_share(p.def.rig)) * 100.0)], 17, DIM, MEDIUM, 0.5)
	var hour: float = game.sim.hour
	var sky := "Storm" if game.sim.storm > 0.5 else ("Squalls" if game.sim.storm > 0.1 else "Fair")
	_text(c + Vector2(0, r + 80), "%02d:%02d   ·   %s" % [int(hour), int(fmod(hour, 1.0) * 6.0) * 10, sky], 17, DIM, MEDIUM, 0.5)

static func skill_name(kind: int) -> String:
	return SimWorld.BARRELS[kind].name + ("" if kind == SimWorld.Barrel.RAM else " barrel")

func _gunnery(c: Vector2) -> void:
	var p: ShipState = game.player
	_card(Rect2(c - Vector2(300, 118), Vector2(600, 174)))
	_text(c + Vector2(0, -54), "Guns free  [Q]" if p.in_guns_free else "Holding fire  [Q]", 17, PAPER if p.in_guns_free else RED.lightened(0.25), BOLD, 0.5)
	if p.def.anchor > 0.0:
		_text(c + Vector2(-194, -54), "Bow anchor  [Space]", 17, GREEN if p.anchored else GOLD, BOLD, 0.5)
	_text(c + Vector2(194, -54), "Black flag  [B]" if p.black else "True colours  [B]", 17, RED.lightened(0.25) if p.black else PAPER, BOLD, 0.5)
	var carried := p.carried()
	for i in carried.size():
		var b: Dictionary = SimWorld.BARRELS[carried[i]]
		var at := c + Vector2((i - (carried.size() - 1) * 0.5) * 194.0, -92)
		var wait := p.barrel_cd[carried[i]]
		var held: bool = game.aiming_barrel == carried[i]
		_text(at, "%s  %s" % [skill_name(carried[i]), "[%d]" % (i + 1) if wait <= 0.0 else "%.0fs" % ceilf(wait)], 17, GREEN if carried[i] == SimWorld.Barrel.RAM and p.dash > 0.0 else PAPER if held else (GOLD if wait <= 0.0 else DIM), BOLD, 0.5)
		_bar(Rect2(at + Vector2(-88, 8), Vector2(176, 5)), 1.0 - wait / (float(b.cd) * float(p.def.haste)), GOLD if wait <= 0.0 else Color(0.70, 0.56, 0.32))
	for side in 2:
		var way := side * 2.0 - 1.0
		var n: int = p.def.guns
		var full := p.loaded(way) == n
		var x := c.x - 282 if side == 0 else c.x + 106
		_text(Vector2(x + 88, c.y - 18), ("PORT" if side == 0 else "STARBOARD"), 17, PAPER if full else DIM, BOLD, 0.5)
		# One cell a gun, stern on the left; each fills as it loads.
		var step := 176.0 / n
		for i in n:
			var done := 1.0 - p.reload_left(way, i) / float(p.def.reload)
			var cell := Rect2(x + i * step + 1.0, c.y - 8, maxf(2.0, step - 3.0), 16)
			draw_rect(cell, Color(0, 0, 0, 0.45))
			var tall := cell.size.y * clampf(done, 0.0, 1.0)
			draw_rect(Rect2(cell.position.x, cell.end.y - tall, cell.size.x, tall), GOLD if done >= 1.0 else Color(0.70, 0.56, 0.32))
		_shield_bars(p, side, Rect2(x, c.y + 11, 176, 6))
	_text(Vector2(c.x - 194, c.y + 34), "%s shot  [R]" % ("Round" if p.in_ammo == ShipState.Ammo.ROUND else "Chain"), 17, PAPER, MEDIUM, 0.5)
	var ready_ab := p.ability_cd <= 0.0
	var label: String = ABILITY_NAMES[p.def.ability]
	_text(Vector2(c.x + 194, c.y + 34), label + (("  [hold Shift]" if p.def.ability == "mortar" else "  [Shift]") if ready_ab else "  %.0fs" % p.ability_cd), 17, GREEN if p.ability_time > 0.0 else (GOLD if ready_ab else DIM), BOLD, 0.5)
	# Sail setting, as canvas being let down from a yard.
	for i in 3:
		var set_ := p.in_sail > i
		var w := 62.0 - i * 13.0
		var r := Rect2(c.x - w * 0.5, c.y + 13 - i * 19, w, 15)
		draw_rect(r, Color(0.94, 0.89, 0.76) if set_ else Color(0, 0, 0, 0.40))
		draw_line(r.position, r.position + Vector2(w, 0), LINE, 2.0)
	_text(Vector2(c.x, c.y + 46), ["Furled", "Quarter sail", "Half sail", "Full sail"][p.in_sail] if p.shiver <= 0.0 else "Sails shiver", 16, PAPER if p.shiver <= 0.0 else RED.lightened(0.25), BOLD, 0.5)

## The bars left on one side, 0 port or 1 starboard.
func _shield_bars(s: ShipState, side: int, r: Rect2) -> void:
	var n: int = s.def.bars
	for i in n:
		var cell := Rect2(r.position.x + i * r.size.x / n + 1.0, r.position.y, r.size.x / n - 2.0, r.size.y)
		draw_rect(cell, Color(0, 0, 0, 0.45))
		draw_rect(Rect2(cell.position, Vector2(cell.size.x * clampf(s.shield[side] / float(s.def.bar) - i, 0.0, 1.0), cell.size.y)), SHIELD)

func _minimap(r: Rect2) -> void:
	_card(r.grow(6.0))
	var p: ShipState = game.player
	var span := 640.0 # metres across
	var full := WorldMap.SIZE
	var src := Rect2((p.pos + Vector2(full, full) * 0.5 - Vector2(span, span) * 0.5) / full * WorldMap.N, Vector2(span, span) / full * WorldMap.N)
	draw_rect(r, Color(0.05, 0.22, 0.31))
	draw_texture_rect_region(_map_tex, r, src)
	for i in range(1, 8):
		var q := r.position + r.size * (i / 8.0)
		draw_line(Vector2(q.x, r.position.y), Vector2(q.x, r.end.y), Color(PAPER, 0.09))
		draw_line(Vector2(r.position.x, q.y), Vector2(r.end.x, q.y), Color(PAPER, 0.09))
	var k := r.size.x / span
	var c := r.get_center()
	for port: Dictionary in game.sim.map.ports:
		var d: Vector2 = (port.pos - p.pos) * k
		var lim := r.size * 0.5 - Vector2(8, 8)
		var off := absf(d.x) > lim.x or absf(d.y) > lim.y
		draw_circle(c + d.clamp(-lim, lim), 3.0 if off else 5.0, Color(GOLD, 0.6 if off else 1.0))
	for f: Dictionary in game.sim.bottles + game.sim.wrecks:
		var d: Vector2 = (f.pos - p.pos) * k
		if absf(d.x) < r.size.x * 0.5 - 4 and absf(d.y) < r.size.y * 0.5 - 4:
			draw_rect(Rect2(c + d - Vector2(2.5, 2.5), Vector2(5, 5)), Color(0.35, 0.95, 0.85) if not f.has("left") else Color(0.80, 0.62, 0.40))
	for s: ShipState in game.sim.ships.values():
		var d := (s.pos - p.pos) * k
		if s == p or not s.alive or p.hostile_to(s) and not game.sim.can_see(p, s) or absf(d.x) > r.size.x * 0.5 - 4 or absf(d.y) > r.size.y * 0.5 - 4:
			continue
		draw_circle(c + d, 3.5, RED if p.hostile_to(s) else Color(0.70, 0.90, 0.75))
	for z: Dictionary in game.sim.zones:
		var d: Vector2 = (z.pos - p.pos) * k
		if z.kind == "whirl" and absf(d.x) < r.size.x * 0.5 - 8 and absf(d.y) < r.size.y * 0.5 - 8:
			draw_arc(c + d, 5.0, 0, TAU * 0.8, 14, Color(0.75, 0.95, 1.0), 2.0, true)
			draw_circle(c + d, 1.5, Color(0.75, 0.95, 1.0))
	var rival: ShipState = game.sim.ships.get(p.rival)
	if rival != null:
		var edge := r.size * 0.5 - Vector2(8, 8)
		draw_arc(c + ((rival.pos - p.pos) * k).clamp(-edge, edge), 7.0, 0, TAU, 20, RED, 2.5, true)
	if not p.contract.is_empty():
		var lim := r.size * 0.5 - Vector2(8, 8)
		draw_arc(c + ((Contracts.goal(game.sim, p.contract) - p.pos) * k).clamp(-lim, lim), 7.0, 0, TAU, 20, GREEN, 2.5, true)
	var h := p.forward()
	draw_colored_polygon(PackedVector2Array([c + h * 10.0, c - h * 6.0 + h.orthogonal() * 5.5, c - h * 6.0 - h.orthogonal() * 5.5]), PAPER)
	# Camera direction.
	var look := Vector2.from_angle(-game.rig.yaw - PI / 2.0)
	draw_line(c + look * 14.0, c + look * 24.0, Color(PAPER, 0.5), 2.0, true)

func _ship_tags() -> void:
	var cam: Camera3D = game.rig.cam
	for id: int in game.views:
		var s: ShipState = game.views[id].state
		if s == game.player or not s.alive or s.pos.distance_to(game.player.pos) > 240.0:
			continue
		if game.player.hostile_to(s) and not game.sim.can_see(game.player, s):
			continue # lost in fog
		var at: Vector3 = game.views[id].position + Vector3(0, game.views[id].model.mast_height + 4.0, 0)
		if cam.is_position_behind(at):
			continue
		var c := cam.unproject_position(at)
		var hostile: bool = game.player.hostile_to(s)
		_text(c - Vector2(0, 6), "%s  T%d" % [s.def.name if s.captain == "" else s.captain, s.def.tier], 16, RED.lightened(0.25) if hostile else PAPER, BOLD, 0.5)
		if s.id == game.player.in_target:
			_text(c - Vector2(0, 26), "TARGET   %d m" % roundi(s.pos.distance_to(game.player.pos)), 17, GOLD, BOLD, 0.5)
		elif s.id == game.player.rival:
			_text(c - Vector2(0, 26), "HAS YOUR CARGO", 17, RED.lightened(0.25), BOLD, 0.5)
		elif s.id == game.player.contract.get("ship", 0):
			_text(c - Vector2(0, 26), { escort = "ESCORT", hunt = "WANTED", help = "NEEDS REPAIR", raid = "PRIZE" }[game.player.contract.kind], 17, GREEN, BOLD, 0.5)
		_bar(Rect2(c - Vector2(34, 0), Vector2(68, 6)), s.hp / float(s.def.hp), RED if hostile else GREEN)
		if s.def.bars > 0:
			_shield_bars(s, 0, Rect2(c + Vector2(-34, 8), Vector2(33, 4)))
			_shield_bars(s, 1, Rect2(c + Vector2(1, 8), Vector2(33, 4)))
	if _hit > 0.0:
		var m := get_local_mouse_position()
		for i in 4:
			var d := Vector2.from_angle(PI / 4.0 + i * PI / 2.0)
			draw_line(m + d * 9.0, m + d * 18.0, Color(1, 1, 1, _hit), 2.5, true)

func _bake_map(map: WorldMap) -> ImageTexture:
	var img := Image.create(WorldMap.N, WorldMap.N, false, Image.FORMAT_RGBA8)
	for y in WorldMap.N:
		for x in WorldMap.N:
			var h := map.heights[y * WorldMap.N + x]
			var c := Color(0.05, 0.22, 0.31).lerp(Color(0.16, 0.50, 0.55), clampf((h + 11.0) / 11.0, 0.0, 1.0))
			if h > 0.0: c = Color(0.86, 0.77, 0.55) if h < 1.7 else Color(0.40, 0.56, 0.28).lerp(Color(0.62, 0.60, 0.54), clampf((h - 8.0) / 14.0, 0.0, 1.0))
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

# --- Menu -------------------------------------------------------------------

## Esc closes the port if it is open, otherwise shows or hides the menu.
func toggle_menu() -> void:
	if _admin != null and _admin.visible:
		toggle_admin()
	elif port_open():
		_panel.visible = false
	else:
		_menu.visible = not _menu.visible
		_numbers.select(harm_shown)
		if _full:
			_full.set_pressed_no_signal(game.is_fullscreen())

func _make_menu() -> void:
	var rows := _dialog("Settings")
	_menu = rows.get_meta("root")
	if not OS.has_feature("mobile"): # phones are always full screen
		var line := HBoxContainer.new()
		rows.add_child(line)
		_label(line, "Fullscreen", 21, PAPER, true)
		_full = CheckButton.new()
		_full.focus_mode = Control.FOCUS_NONE
		_full.add_theme_color_override("button_checked_color", GOLD)
		_full.toggled.connect(func(on: bool) -> void:
			game.set_fullscreen(on)
			game.save_setting("fullscreen", on))
		line.add_child(_full)
	var shown := HBoxContainer.new()
	rows.add_child(shown)
	_label(shown, "Damage numbers", 21, PAPER, true)
	_numbers = OptionButton.new()
	_numbers.focus_mode = Control.FOCUS_NONE
	for choice: String in ["Off", "Mine", "Everyone's"]:
		_numbers.add_item(choice)
	_numbers.item_selected.connect(func(i: int) -> void:
		harm_shown = i
		game.save_setting("damage", i))
	shown.add_child(_numbers)
	_button(rows, "Resume  [Esc]", true, toggle_menu, false)
	if admin_allowed():
		_button(rows, "Admin panel  [F1]", true, func() -> void:
			_menu.visible = false
			toggle_admin(), false)
	_button(rows, "Save and quit", true, func() -> void: game.quit_game(), false)

## Dims the game, keeps clicks from reaching it, and returns the column to fill.
func _dialog(title: String) -> VBoxContainer:
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.04, 0.07, 0.55)
	shade.visible = false
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var middle := CenterContainer.new()
	shade.add_child(middle)
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _panel.get_theme_stylebox("panel"))
	card.custom_minimum_size = Vector2(520, 0)
	middle.add_child(card)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 16)
	rows.set_meta("root", shade)
	card.add_child(rows)
	_label(rows, title, 34, GOLD)
	return rows

# --- Admin ------------------------------------------------------------------

## Runs from the editor and debug builds have the panel; a released game does not.
func admin_allowed() -> bool:
	return OS.is_debug_build()

func toggle_admin() -> void:
	if not admin_allowed() or _menu.visible:
		return
	if _admin == null:
		_make_admin()
	_admin.visible = not _admin.visible
	_count_purse()
	if not _admin.visible and port_open():
		_fill_port() # what is affordable may have changed

func _make_admin() -> void:
	var rows := _dialog("Admin panel")
	_admin = rows.get_meta("root")
	_purse = Label.new()
	_purse.add_theme_font_size_override("font_size", 21)
	rows.add_child(_purse)
	for kind: String in ["Gold", "XP"]:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		rows.add_child(line)
		_label(line, kind, 21, PAPER, true)
		for n: int in ([-1000, 100, 1000, 10000] if kind == "Gold" else [-100, 100, 500, 5000]):
			_button(line, "%+d" % n, true, _give.bind(n if kind == "Gold" else 0, n if kind == "XP" else 0), false)
	_button(rows, "All gear, best grade", true, func() -> void:
		game.sim.grant_gear(game.player)
		game._save_captain()
		_count_purse(), false)
	_button(rows, "Close  [F1]", true, toggle_admin, false)

func _give(gold: int, xp: int) -> void:
	game.sim.grant(game.player, gold, xp)
	game._save_captain()
	_count_purse()

func _count_purse() -> void:
	var p: ShipState = game.player
	_purse.text = "%d gold   ·   %d in the bank   ·   %d XP   ·   captain tier %d" % [p.gold, p.bank, p.xp, ShipCatalog.tier_for_xp(p.xp)]

# --- Port screen ------------------------------------------------------------

func toggle_port() -> void:
	if menu_open():
		return
	if port_open():
		_panel.visible = false
	elif not game.sim.port_in_reach(game.player).is_empty():
		game.player.in_sail = 0
		_panel.visible = true
		_deal_note = ""
		_fill_port()

func _fill_port() -> void:
	_stale = 0.0
	for c in _body.get_children():
		_body.remove_child(c)
		c.queue_free()
	var p: ShipState = game.player
	var sim: SimWorld = game.sim
	var port: Dictionary = sim.port_in_reach(p)
	if port.is_empty():
		_panel.visible = false
		return
	var head := HBoxContainer.new()
	_body.add_child(head)
	_label(head, port.name, 34, GOLD, true)
	_label(head, "%d gold aboard   ·   %d in the bank   ·   hold %d / %d  " % [p.gold, p.bank, p.cargo_used(), p.def.cargo], 21, PAPER)
	_button(head, "Bank the gold", p.gold > 0, func() -> void: sim.bank_gold(p)).tooltip_text = "Safe when your ship sinks. Every port has this bank, and what you buy is paid from it too."
	var cost := sim.repair_cost(p)
	_button(head, "Repair  %d g" % cost if cost > 0 else "Hull sound", cost > 0 and p.purse() >= cost, func() -> void: sim.repair(p))
	_button(head, "Set sail  [F]", true, toggle_port, false)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	_body.add_child(tabs)
	for t: String in ["Market", "Contracts", "Shipyard", "Upgrades", "Skills", "Gear"]:
		var b := _button(tabs, t, t != _tab, func() -> void:
			_tab = t
			_giving_up = "")
		b.custom_minimum_size.x = 130
		b.add_theme_color_override("font_disabled_color", GOLD)
	var side := Towns.side(port)
	var next := float(Towns.GROWTH[port.level]) if port.level < Towns.GROWTH.size() else 0.0
	_label(_body, "%s town, level %d%s   ·   your standing: League %+d, Free Captains %+d" % [Towns.SIDE_NAMES[side], port.level, "  (%d of %d to the next)" % [port.growth, next] if next > 0.0 else "", roundi(p.standing[0]), roundi(p.standing[1])], 18, PAPER)
	if Towns.refuses(p, port) and _tab in ["Market", "Contracts", "Shipyard", "Upgrades"]:
		_label(_body, "The League does not deal with outlaws. Pay for the harm done, or trade with the Free Captains.", 21, RED.lightened(0.25))
		_button(_body, "Pay the fine  %d g" % Towns.fine(p), p.purse() >= Towns.fine(p), func() -> void: sim.pay_fine(p)).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_panel.reset_size()
		return
	match _tab:
		"Market": _fill_market(p, sim, port)
		"Contracts": _fill_board(p, sim, port)
		"Shipyard": _fill_yard(p, sim)
		"Upgrades": _fill_upgrades(p, sim)
		"Skills": _fill_skills(p, sim)
		"Gear": _fill_gear(p, sim, port)
	_panel.reset_size()

func _fill_market(p: ShipState, sim: SimWorld, port: Dictionary) -> void:
	var grid := GridContainer.new()
	grid.columns = 9
	grid.add_theme_constant_override("h_separation", 12)
	_body.add_child(grid)
	for g in Market.GOODS:
		_label(grid, g, 21, PAPER)
		var price := Market.price(port, g)
		var ratio: float = price / float(Market.BASE_PRICE[g])
		_label(grid, "%d g  %s" % [price, "cheap" if ratio < 0.88 else ("dear" if ratio > 1.15 else "fair")], 20, GREEN if ratio < 0.88 else (RED.lightened(0.25) if ratio > 1.15 else DIM))
		var held := int(p.cargo.get(g, 0))
		_label(grid, "aboard: %d" % held if held > 0 else "", 19, PAPER)
		_label(grid, "paid %d each" % roundi(float(p.paid.get(g, 0.0)) / held) if held > 0 else "", 18, DIM)
		var buyers: Array[String] = []
		for o in sim.map.ports:
			if Market.wants(o, g): buyers.append(o.name)
		_label(grid, "wanted here" if Market.wants(port, g) else ("made here, " if Market.makes(port, g) else "") + "wanted at " + ", ".join(buyers), 17, DIM, true)
		var room: bool = p.cargo_used() < int(p.def.cargo) and p.purse() >= price
		_button(grid, "Buy 5", room, _deal.bind(g, 5))
		_button(grid, "Buy max", room, _deal.bind(g, 9999))
		_button(grid, "Sell 5", held > 0, _deal.bind(g, -5))
		_button(grid, "Sell all", held > 0, _deal.bind(g, -9999))
	_label(_body, "Buying drives a price up and selling drives it down; it settles again over a few minutes. Storms make ports pay more.", 18, DIM)
	if _deal_note != "":
		_label(_body, _deal_note, 21, GOLD)
	if not sim.news.is_empty():
		_label(_body, "Latest news: %s ran short of %s." % [sim.map.ports[sim.news.port].name, (sim.news.good as String).to_lower()], 18, PAPER)

func _deal(good: String, n: int) -> void:
	var p: ShipState = game.player
	var gold := p.purse()
	var held := int(p.cargo.get(good, 0))
	var paid := float(p.paid.get(good, 0.0))
	if game.sim.trade(p, good, n):
		var moved := int(p.cargo.get(good, 0)) - held
		if moved > 0:
			_deal_note = ("Bought %d %s for %d g" % [moved, good, gold - p.purse()])
		else:
			_deal_note = ("Sold %d %s for %d g   ·   profit %d g" % [-moved, good, p.purse() - gold, p.purse() - gold - roundi(paid - float(p.paid[good]))])

func _fill_board(p: ShipState, sim: SimWorld, port: Dictionary) -> void:
	if not p.contract.is_empty():
		var line := HBoxContainer.new()
		_body.add_child(line)
		_label(line, "Yours: " + Contracts.title(sim, p.contract), 23, GREEN, true)
		_button(line, "Call it off", true, func() -> void: Contracts.end(sim, p, false, "called off"))
	for c: Dictionary in port.board:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 20)
		_body.add_child(line)
		var words := VBoxContainer.new()
		words.add_theme_constant_override("separation", -3)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(words)
		_label(words, Contracts.title(sim, c), 23, PAPER)
		_label(words, "%s   ·   %d m   ·   %d min" % [Contracts.about(c), roundi((port.pos as Vector2).distance_to(sim.map.ports[c.to].pos)), ceili(c.left / 60.0)], 18, DIM)
		_label(line, "%d g   ·   %d XP" % [c.pay, c.xp], 21, GOLD)
		var no := Contracts.refusal(p, c)
		_button(line, "Take" if no == "" else no, no == "", func() -> void: Contracts.take(sim, p, c.id)).custom_minimum_size.x = 210
	_label(_body, "One contract at a time. The board changes every minute or two.", 18, DIM)

func _fill_upgrades(p: ShipState, sim: SimWorld) -> void:
	var top := Upgrades.top(p.def.tier)
	var cost := sim.upgrade_cost(p)
	var rows := GridContainer.new()
	rows.columns = 4
	rows.add_theme_constant_override("h_separation", 26)
	rows.add_theme_constant_override("v_separation", 14)
	_body.add_child(rows)
	for part in Upgrades.PARTS:
		var have := int(p.upgrades.get(part, 0))
		_label(rows, part, 24, GOLD)
		var cells := HBoxContainer.new()
		cells.custom_minimum_size = Vector2(top * 30, 0)
		rows.add_child(cells)
		for i in top:
			var cell := ColorRect.new()
			cell.color = GOLD if i < have else Color(1, 1, 1, 0.12)
			cell.custom_minimum_size = Vector2(24, 12)
			cell.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			cells.add_child(cell)
		_label(rows, Upgrades.ABOUT[part], 18, PAPER, true)
		if have >= top:
			_button(rows, "Full", false, Callable()).custom_minimum_size.x = 170
		else:
			_button(rows, "Level %d   %d g" % [have + 1, cost], p.purse() >= cost, func() -> void: sim.upgrade(p, part)).custom_minimum_size.x = 170
	_label(_body, "A ship of tier %d takes %d level%s of each. Every level bought makes the next a little dearer%s." % [p.def.tier, top, "" if top == 1 else "s", ", and from tier 6 on much dearer" if p.def.tier < Upgrades.LATE_TIER else ""], 18, DIM)
	_label(_body, "Upgrades stay with the ship: another ship starts without them, and sinking costs a third of each from tier 3 on.", 18, DIM)

func _fill_skills(p: ShipState, sim: SimWorld) -> void:
	var racks := GridContainer.new()
	racks.columns = SimWorld.BARRELS.size() + 1
	racks.add_theme_constant_override("h_separation", 12)
	_body.add_child(racks)
	for slot in p.slots:
		_label(racks, "Key %d" % (slot + 1), 20, PAPER, true)
		for kind in SimWorld.BARRELS.size():
			var here := p.barrels[slot] == kind
			var b := _button(racks, ("✓  " if here else "") + str(SimWorld.BARRELS[kind].name), not here, func() -> void: sim.pick_barrel(p, slot, kind))
			b.tooltip_text = BARREL_ABOUT[kind]
			if here: b.add_theme_color_override("font_disabled_color", GOLD)
	if p.slots < 3:
		_label(_body, "Ships of tier %d carry one more kind." % (3 if p.slots == 1 else 5), 18, DIM)
	for kind in SimWorld.BARRELS.size():
		_label(_body, "%s   %s" % [skill_name(kind), BARREL_ABOUT[kind]], 18, PAPER if p.carries(kind) else DIM)

func _fill_yard(p: ShipState, sim: SimWorld) -> void:
	var ships := GridContainer.new()
	ships.columns = 4
	ships.add_theme_constant_override("h_separation", 16)
	_body.add_child(ships)
	_label(_body, "A new ship takes the place of the one you have, and its upgrades are lost with it. Gear and skills come along.", 18, DIM)
	for d in ShipCatalog.playable():
		_label(ships, "T%d   %s" % [d.tier, d.name], 20, GOLD if d.id == p.def.id else PAPER)
		_label(ships, "%s · %s" % [(d.cls as String).capitalize(), d.hull], 18, DIM, true)
		_label(ships, "hull %d   speed %.1f   guns %d×2   hold %d" % [d.hp, d.speed, d.guns, d.cargo], 18, DIM)
		if d.id == p.def.id:
			_button(ships, "Yours", false, Callable())
		elif p.xp < int(d.xp):
			_button(ships, "%d XP needed" % d.xp, false, Callable())
		else:
			var cost := sim.ship_cost(p, d)
			var sure: bool = _giving_up == d.id or p.upgrades.is_empty()
			var b := _button(ships, ("%d g" % cost if cost > 0 else "Take") if _giving_up != d.id else "Give up %d upgrade%s?" % [Upgrades.total(p.upgrades), "" if Upgrades.total(p.upgrades) == 1 else "s"], p.purse() >= cost and p.cargo_used() <= int(d.cargo), func() -> void:
				_giving_up = "" if sure else str(d.id)
				if sure: sim.buy_ship(p, d.id))
			if _giving_up == d.id: b.add_theme_color_override("font_color", RED.lightened(0.25))

## Six places in two columns. Every row: what it is, what it does, and what can be done here.
func _fill_gear(p: ShipState, sim: SimWorld, port: Dictionary) -> void:
	var trades: Array = Gear.TRADES[port.number % Gear.TRADES.size()]
	_label(_body, "%s is known for: %s.  %s  Gear is yours for good and fits any ship." % [port.name, ", ".join(trades).to_lower(), ["Level 2 brings Master grade and, at Fort Reverie, charms.", "Level 3 brings Fine grade of everything and lower prices.", "It sells the best there is."][port.level - 1]], 18, DIM)
	var columns := GridContainer.new()
	columns.columns = 2
	columns.add_theme_constant_override("h_separation", 34)
	columns.add_theme_constant_override("v_separation", 8)
	_body.add_child(columns)
	if Towns.refuses(p, port):
		_label(_body, "The League sells no gear to outlaws. Pay your fine on the Market page.", 18, RED.lightened(0.25))
		_body.move_child(_body.get_child(-1), columns.get_index())
	for place in Gear.PLACES:
		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 3)
		card.custom_minimum_size.x = 660
		columns.add_child(card)
		_label(card, place, 23, GOLD)
		for id: String in Gear.ITEMS:
			if Gear.ITEMS[id].place == place:
				_gear_row(card, p, sim, port, id)

func _gear_row(card: Control, p: ShipState, sim: SimWorld, port: Dictionary, id: String) -> void:
	var have := int(p.gear_owned.get(id, 0))
	var on: bool = p.gear.get(Gear.ITEMS[id].place, "") == id
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	line.custom_minimum_size.y = 33
	card.add_child(line)
	var words := VBoxContainer.new()
	words.add_theme_constant_override("separation", -5)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(words)
	_label(words, Gear.title(id, have), 19, GOLD if on else (PAPER if have > 0 else DIM))
	_label(words, Gear.about(id, have), 15, DIM)
	if have < Gear.top_grade(id):
		var cost := sim.gear_cost(p, id)
		if have < Gear.sold_at(port.number, id, port.level) and not Towns.refuses(p, port):
			var b := _button(line, "%s  %d g" % ["Buy" if have == 0 else Gear.GRADES[have], cost], p.purse() >= cost, func() -> void: sim.buy_gear(p, id))
			b.tooltip_text = "%s: %s" % [Gear.title(id, have + 1), Gear.about(id, have + 1)]
		else:
			_label(line, _where(sim, id, have) if not Towns.refuses(p, port) else "", 16, Color(DIM, 0.7))
	if have > 0:
		_button(line, "Take off" if on else "Fit", true, func() -> void:
			if not sim.fit_gear(p, id): toast("Too much cargo aboard for that"))

## The first port that sells a better one now, or could if it grew.
func _where(sim: SimWorld, id: String, have: int) -> String:
	for grown: bool in [false, true]:
		for o in sim.map.ports:
			if Gear.sold_at(o.number, id, 3 if grown else int(o.level)) > have:
				return "%s if it grows" % o.name if grown else "%s at %s" % ["sold" if have == 0 else "better", o.name]
	return ""

func _label(to: Control, text: String, px: int, col: Color, grow := false) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", col)
	if px >= 23: l.add_theme_font_override("font", BOLD)
	if grow: l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	to.add_child(l)

func _button(to: Control, text: String, on: bool, action: Callable, refresh := true) -> Button:
	var b := Button.new()
	b.text = text
	b.disabled = not on
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void:
		action.call()
		if refresh: _fill_port())
	to.add_child(b)
	return b

func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font = MEDIUM
	t.default_font_size = 19
	var box := func(bg: Color, border: Color, pad: float) -> StyleBoxFlat:
		var s := StyleBoxFlat.new()
		s.bg_color = bg
		s.border_color = border
		s.set_border_width_all(2)
		s.set_corner_radius_all(7)
		s.set_content_margin_all(pad)
		s.content_margin_left = pad * 1.7
		s.content_margin_right = pad * 1.7
		return s
	t.set_stylebox("panel", "PanelContainer", box.call(INK, Color(LINE, 0.45), 16.0))
	t.set_stylebox("normal", "Button", box.call(Color(0.10, 0.25, 0.32, 0.95), Color(LINE, 0.6), 5.0))
	t.set_stylebox("hover", "Button", box.call(Color(0.16, 0.37, 0.45, 0.98), GOLD, 5.0))
	t.set_stylebox("pressed", "Button", box.call(Color(0.40, 0.30, 0.14, 0.98), GOLD, 5.0))
	t.set_stylebox("disabled", "Button", box.call(Color(0.06, 0.13, 0.17, 0.7), Color(1, 1, 1, 0.08), 5.0))
	t.set_color("font_color", "Button", PAPER)
	t.set_color("font_disabled_color", "Button", Color(DIM, 0.55))
	t.set_stylebox("panel", "PopupMenu", box.call(Color(0.06, 0.15, 0.20, 0.98), Color(LINE, 0.6), 8.0))
	t.set_stylebox("hover", "PopupMenu", box.call(Color(0.16, 0.37, 0.45, 0.98), GOLD, 3.0))
	t.set_color("font_color", "PopupMenu", PAPER)
	return t

# --- Touch ------------------------------------------------------------------

func _touch_controls() -> void:
	var add := func(text: String, at: Vector2, preset: int, down: Callable, up := Callable()) -> Button:
		var b := Button.new()
		b.text = text
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(112, 92)
		b.button_down.connect(down)
		if up.is_valid(): b.button_up.connect(up)
		add_child(b)
		b.set_anchors_preset(preset)
		b.position = at + (Vector2(0, size.y) if preset == Control.PRESET_BOTTOM_LEFT else size)
		return b
	var bl := Control.PRESET_BOTTOM_LEFT
	var br := Control.PRESET_BOTTOM_RIGHT
	add.call("◄", Vector2(24, -124), bl, func() -> void: game.steer = -1.0, func() -> void: game.steer = 0.0)
	add.call("►", Vector2(148, -124), bl, func() -> void: game.steer = 1.0, func() -> void: game.steer = 0.0)
	add.call("Sail +", Vector2(24, -228), bl, func() -> void: game.change_sail(1))
	add.call("Sail −", Vector2(148, -228), bl, func() -> void: game.change_sail(-1))
	add.call("Ability", Vector2(-260, -124), br, func() -> void: game.ability = true, func() -> void: game.ability = false)
	add.call("Ammo", Vector2(-136, -228), br, func() -> void: game.toggle_ammo())
	add.call("Guns", Vector2(-136, -124), br, func() -> void: game.toggle_guns())
	for i in 3:
		_throws.append(add.call("", Vector2(-384, -124 - i * 104), br, func() -> void: game.throw_slot(i)))
	_drop = add.call("Anchor", Vector2(-260, -332), br, func() -> void: game.anchor = true, func() -> void: game.anchor = false)
	add.call("Flag", Vector2(-136, -332), br, func() -> void: game.toggle_flag())
	add.call("Menu", Vector2(-260, -228), br, toggle_menu)
