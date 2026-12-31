class_name ShipAI
extends RefCounted
## Writes a ship's inputs, exactly as a remote player would.

const AGGRO := 190.0
const GIVE_UP := 12.0 ## seconds without seeing the target

static func think(s: ShipState, w: SimWorld, dt: float) -> void:
	s.in_fire_port = false
	s.in_fire_starboard = false
	s.in_ability = false
	s.in_barrel = -1
	s.in_throw = Vector2.INF
	if s.stricken:
		s.in_sail = 0
		s.in_rudder = 0.0
		return
	s.ai_think -= dt
	var decide := s.ai_think <= 0.0
	if decide:
		s.ai_think = w.rng.randf_range(0.6, 1.1)
		_pick_target(s, w)
	var target: ShipState = w.ships.get(s.ai_target)
	if target != null and (not target.alive or target.pos.distance_to(s.pos) > AGGRO * 1.5):
		s.ai_target = 0
		target = null
	var seen := target != null and w.can_see(s, target)
	if seen:
		s.ai_seen = target.pos
		s.ai_lost = 0.0
	elif target != null:
		s.ai_lost += dt
		if s.ai_lost > GIVE_UP or s.hunts() and s.pos.distance_to(s.ai_seen) < 14.0:
			s.ai_target = 0
			target = null
	if decide and s.slots > 0:
		_use_barrel(s, target if seen else null, w)
	var want: Vector2
	if target != null and s.hunts():
		if seen:
			want = _fight(s, target)
		else: # lost in fog: sail to where they were last seen
			want = (s.ai_seen - s.pos).normalized()
			s.in_sail = 2
	elif target != null:
		want = (s.pos - s.ai_seen).normalized() # merchants run, shooting as they go
		s.in_sail = 3
		if seen:
			_shoot(s, target)
	else:
		if s.ai_goal == Vector2.INF or s.pos.distance_to(s.ai_goal) < 55.0:
			s.ai_goal = _next_goal(s, w)
		want = (s.ai_goal - s.pos).normalized()
		s.in_sail = 3 if s.guest and s.faction == ShipState.Faction.MERCHANT else 2 # an escort should not drag on
	if s.hunts() and seen and (s.dash > 0.0 or s.ai_ram > 0.0):
		want = _ram(s, target, w, dt)
	else:
		s.ai_ram = 0.0
	if s.mending and s.hp < float(s.def.hp) * 0.9:
		s.in_sail = 1 # stay in the patch
	_steer(s, w, _avoid_land(s, w, want))

static func _pick_target(s: ShipState, w: SimWorld) -> void:
	var best := AGGRO if s.hunts() else 100.0
	var old: ShipState = w.ships.get(s.ai_target)
	if old == null or not old.alive or w.in_safe_water(old) or w.can_see(s, old):
		s.ai_target = 0 # otherwise it is hidden, and remembered
	for o: ShipState in w.ships.values():
		if o.alive and not o.stricken and s.hostile_to(o) and not w.in_safe_water(o):
			var d := s.pos.distance_to(o.pos)
			if d < best and w.can_see(s, o):
				best = d
				s.ai_target = o.id

static func _fight(s: ShipState, t: ShipState) -> Vector2:
	var to := t.pos - s.pos
	var dist := to.length()
	var dir := to / maxf(dist, 0.01)
	var ideal: float = float(s.def.range) * 0.55
	s.in_sail = 3 if dist > ideal * 1.6 else 2
	s.in_ability = (s.def.ability != "repair_crew" or s.hp < float(s.def.hp) * 0.6) and dist < float(s.def.range) * 1.4
	_shoot(s, t)
	if dist > float(s.def.range) * 1.1:
		return dir
	# Circle, holding the target on the beam; keep the side we are already on.
	if absf(s.forward().cross(dir)) > 0.3:
		s.ai_side = signf(s.forward().cross(dir))
	var tangent := dir.rotated(-PI / 2.0 * s.ai_side)
	return (tangent + dir * clampf((dist - ideal) / ideal, -0.9, 0.9)).normalized()

## Swing the bow onto where the target will be, then go. The turn is the warning.
static func _ram(s: ShipState, t: ShipState, w: SimWorld, dt: float) -> Vector2:
	s.ai_ram -= dt
	s.in_sail = 3
	var dist := s.pos.distance_to(t.pos)
	var dir := (t.pos + t.vel * dist / maxf(w.top_speed(s, true), 6.0) - s.pos).normalized()
	if s.dash <= 0.0 and dist < w.dash_reach(s) * 0.8 and dist > float(s.def.length) and s.forward().dot(dir) > 0.98:
		s.in_barrel = SimWorld.Barrel.RAM
		s.ai_ram = 0.0
	return dir

## NPCs carry one kind at most. They decide only now and then, and throw less exactly
## than a player's crew.
static func _use_barrel(s: ShipState, t: ShipState, w: SimWorld) -> void:
	var kind := s.barrels[0]
	if s.barrel_cd[kind] > 0.0:
		return
	if kind == SimWorld.Barrel.REPAIR:
		if s.hp < float(s.def.hp) * 0.55:
			s.in_barrel = kind
		return
	if t == null or w.rng.randf() > 0.4:
		return
	var dist := s.pos.distance_to(t.pos)
	if kind == SimWorld.Barrel.RAM:
		if s.ai_ram <= 0.0 and s.hp > float(s.def.hp) * 0.35 and dist < w.dash_reach(s) * 1.3:
			s.ai_ram = 6.0
		return
	if kind == SimWorld.Barrel.FOG:
		if dist < 70.0 or s.since_hit < 3.0:
			s.in_barrel = kind
		return
	if dist > w.throw_range(s):
		return
	if kind == SimWorld.Barrel.WHIRL and dist < 32.0: # not to go down in it oneself
		return
	var at := t.pos + t.vel * w.throw_time(dist) * w.rng.randf_range(0.5, 1.2) + Vector2.from_angle(w.rng.randf() * TAU) * w.rng.randf() * 5.0
	if kind == SimWorld.Barrel.FIRE: # not on the own side
		for o: ShipState in w.ships.values():
			if o.alive and not s.hostile_to(o) and o.pos.distance_to(at) < 14.0 + float(o.def.length) * 0.5:
				return
	s.in_barrel = kind
	s.in_throw = at

static func _shoot(s: ShipState, t: ShipState) -> void:
	var to := t.pos - s.pos
	if to.length() > float(s.def.range):
		return
	s.in_aim = Vector2.INF
	var beam := s.starboard().dot(to.normalized())
	s.in_fire_starboard = beam > 0.88
	s.in_fire_port = beam < -0.88

static func _next_goal(s: ShipState, w: SimWorld) -> Vector2:
	if s.faction == ShipState.Faction.MERCHANT:
		if s.errand < 0: # at sea already: comes from somewhere
			Market.turn_round(s, w, w.trade_rng.randi_range(0, w.map.ports.size() - 1), true)
		elif s.pos.distance_to(w.map.ports[s.errand].pos) < 60.0:
			Market.turn_round(s, w, s.errand)
		return w.map.ports[s.errand].pos
	if s.faction == ShipState.Faction.PATROL and s.errand < 0: # from one League port to the next
		var league := w.map.ports.filter(func(p: Dictionary) -> bool: return Towns.side(p) == Towns.LEAGUE and p.pos.distance_to(s.pos) > 60.0)
		return league[w.trade_rng.randi_range(0, league.size() - 1)].pos
	if s.faction == ShipState.Faction.PATROL: # keeps watch over one port
		for i in 20:
			var p: Vector2 = w.map.ports[s.errand].pos + Vector2.from_angle(w.trade_rng.randf() * TAU) * w.trade_rng.randf_range(70, 170)
			if w.map.height_at(p) < -6.0:
				return p
	for i in 20:
		var p := s.pos + Vector2.from_angle(w.rng.randf() * TAU) * w.rng.randf_range(120, 320)
		if absf(p.x) < 700.0 and absf(p.y) < 700.0 and w.map.height_at(p) < -6.0:
			return p
	return Vector2.ZERO

static func _avoid_land(s: ShipState, w: SimWorld, want: Vector2) -> Vector2:
	var look: float = 28.0 + float(s.def.length) + s.speed * 2.2
	# Fan out from the wanted course and take the first clear one.
	for i in 9:
		for side: float in ([1.0] if i == 0 else [s.ai_side, -s.ai_side]):
			var d := want.rotated(side * i * 0.33)
			if w.map.height_at(s.pos + d * look) < -3.2 and w.map.height_at(s.pos + d * look * 0.5) < -3.2 and not w.danger_between(s.pos, s.pos + d * look, float(s.def.length) * 0.5):
				return d
	return w.map.downhill(s.pos)

static func _steer(s: ShipState, _w: SimWorld, dir: Vector2) -> void:
	var diff := angle_difference(s.heading, dir.angle())
	s.in_rudder = clampf(diff * 2.2, -1.0, 1.0)
	if absf(diff) > 1.4:
		s.in_sail = mini(s.in_sail, 2)
