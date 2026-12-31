class_name ShipState
extends RefCounted
## Everything the server needs to know about one ship. Plain data, 2D only.

enum Faction { PLAYER, MERCHANT, PIRATE, PATROL } ## merchants and patrols are the League's
enum Ammo { ROUND, CHAIN }

var id := 0
var def: Dictionary ## the catalog's numbers with upgrades and gear worked in, see Gear.fit
var faction := Faction.PIRATE
var captain := ""

# Motion (world plane: x -> 3D x, y -> 3D z; heading 0 points along +x)
var pos := Vector2.ZERO
var vel := Vector2.ZERO
var heading := 0.0
var rudder := 0.0
var speed := 0.0
var prev_pos := Vector2.ZERO
var prev_heading := 0.0

# Input: the only thing a client may send
var in_rudder := 0.0
var in_sail := 0
var in_reverse := false
var in_fire_port := false
var in_fire_starboard := false
var in_ability := false
var in_guns_free := false ## guns fire by themselves at whatever comes into range and arc
var in_aim := Vector2.INF ## world point for the mortar, or INF to let the gunners choose
var in_barrel := -1 ## barrel to throw now, an index into SimWorld.BARRELS; must be one of `carried`
var in_throw := Vector2.INF ## where to, or INF to let the crew choose
var in_ammo := Ammo.ROUND
var in_anchor := false ## hold the bow anchor down, if one is fitted
var in_black := false ## fly the black flag: League ships become prey
var in_dive := false ## hold while lying still over a wreck or treasure
var in_target := 0 ## ship the captain picked for auto-aim, or 0

# Condition
var hp := 1.0
var sail_hp := 1.0 ## 0..1
var shield: Array[float] = [0.0, 0.0] ## what the bars of each side still stop (0 port, 1 starboard)
var gun_clock := 0.0 ## seconds of loading done; runs double under Rapid Fire
var ready_at: Array = [[], []] ## per side (0 port, 1 starboard), per gun stern to bow: gun_clock when loaded
var ability_cd := 0.0
var barrels: Array[int] = [0, 1, 2, 3, 4, 5] ## every kind in the captain's order; the first `slots` are aboard
var slots := 0
var barrel_cd: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0] ## per entry of SimWorld.BARRELS
var mending := false ## lies in a friendly repair patch
var dash := 0.0 ## seconds of Ramming Speed left
var shiver := 0.0 ## seconds the sails shiver after a dash that hit nobody
var spin := 0.0 ## radians a second a ram still turns the ship
var anchored := false ## swinging round the bow anchor
var burn := 0.0 ## seconds the ship still burns
var burn_rate := 0.0 ## hull lost a second meanwhile
var burn_by := 0
var ability_time := 0.0
var alive := true
var dead_time := 0.0
var last_hit_by := 0
var since_hit := 99.0
var ground_cd := 0.0

# Economy
var gold := 0
var bank := 0 ## gold ashore: safe when the ship sinks, and any port pays from it
var xp := 0
var cargo := {}
var paid := {} ## good -> gold given for what is aboard; nothing for what was fished up
var standing: Array[float] = [0.0, 0.0] ## with the League and the Free Captains, see Towns
var black := false ## the black flag is up
var chart := {} ## sketch out of a bottle, see Salvage
var passed_bottle := 0 ## the last one left in the water because there is a chart already
var dive := 0.0 ## 0..1, how far the divers are
var rival := 0 ## the pirate who sank this captain last, while they are afloat
var contract := {} ## see Contracts, empty for none
var gear := {} ## place -> item fitted
var gear_owned := {} ## item -> grade 1..3
var upgrades := {} ## part -> level, see Upgrades; they belong to the ship

# AI
var ai := false
var ai_goal := Vector2.INF
var errand := -1 ## number of the port a merchant is bound for
var guest := false ## here for a contract only, not replaced when it goes
var ghost := false ## The Pale Lady: honours no flag, hard to make out
var loot := {} ## {gold, cargo} taken off a captain; goes into its wreck
var stricken := false ## a wreck waiting for help: lies still, mends only by repair barrels
var ai_target := 0
var ai_think := 0.0
var ai_side := 1.0
var ai_seen := Vector2.ZERO ## where the target was last in sight
var ai_ram := 0.0 ## seconds left to line up a ram
var ai_lost := 0.0 ## seconds since then

func setup(ship_id: String) -> void:
	def = Gear.fit(ShipCatalog.by_id(ship_id), gear, gear_owned, upgrades)
	hp = def.hp
	shield = [full_shield(), full_shield()]
	sail_hp = 1.0
	gun_clock = 0.0
	ready_at = [[], []]
	for guns: Array in ready_at:
		guns.resize(int(def.guns))
		guns.fill(0.0)
	ability_cd = 0.0
	slots = slots_for_tier(def.tier)
	barrel_cd.fill(0.0)
	mending = false
	dash = 0.0
	shiver = 0.0
	spin = 0.0
	anchored = false
	burn = 0.0
	ability_time = 0.0
	alive = true
	dead_time = 0.0

## Works upgrades and gear in again after a change. The hull keeps its share of damage, and a
## new gun has to be loaded first.
func refit() -> void:
	var share := hp / float(def.hp)
	def = Gear.fit(ShipCatalog.by_id(def.id), gear, gear_owned, upgrades)
	hp = share * float(def.hp)
	for i in 2:
		shield[i] = minf(shield[i], full_shield())
	for guns: Array in ready_at:
		while guns.size() < int(def.guns):
			guns.append(gun_clock + float(def.reload))
		guns.resize(int(def.guns))

func full_shield() -> float:
	return float(def.bars) * float(def.bar)

static func slots_for_tier(tier: int) -> int:
	return 1 + int(tier >= 3) + int(tier >= 5)

## The kinds of barrel aboard, by slot.
func carried() -> Array[int]:
	return barrels.slice(0, slots)

func carries(kind: int) -> bool:
	return barrels.find(kind) < slots

func forward() -> Vector2:
	return Vector2.from_angle(heading)

## Starboard is +90 degrees because y points "down" the map (3D +z).
func starboard() -> Vector2:
	return Vector2.from_angle(heading + PI / 2.0)

## Seconds until this gun is loaded. `side` is -1 port, 1 starboard, as everywhere.
func reload_left(side: float, gun: int) -> float:
	return maxf(0.0, float(ready_at[int(side > 0.0)][gun]) - gun_clock)

func loaded(side: float) -> int:
	var n := 0
	for t: float in ready_at[int(side > 0.0)]:
		n += int(t <= gun_clock)
	return n

func cargo_used() -> int:
	var n := int(contract.get("load", 0))
	for k: String in cargo:
		n += int(cargo[k])
	return n

func hostile_to(o: ShipState) -> bool:
	var pirate := faction == Faction.PIRATE
	if pirate != (o.faction == Faction.PIRATE):
		return ghost or o.ghost or not (o if pirate else self)._pact()
	return not pirate and (_raids(o) or o._raids(self))

func outlaw() -> bool:
	return standing[Towns.LEAGUE] <= Towns.OUTLAW

func _pact() -> bool:
	return black and standing[Towns.FREE] >= Towns.PACT

func _raids(o: ShipState) -> bool:
	if faction != Faction.PLAYER:
		return false
	return black and o.faction == Faction.MERCHANT or (black or outlaw()) and o.faction == Faction.PATROL

## Goes after enemies, instead of running from them.
func hunts() -> bool:
	return faction == Faction.PIRATE or faction == Faction.PATROL

## What the captain can pay with in port: the chest aboard and the bank.
func purse() -> int:
	return gold + bank

## Only for port business. The gold aboard goes first, since that is what can be lost.
func pay(n: int) -> void:
	var aboard := mini(gold, n)
	gold -= aboard
	bank -= n - aboard
