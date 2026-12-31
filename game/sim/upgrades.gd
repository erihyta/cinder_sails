class_name Upgrades
extends RefCounted
## Four parts of a ship that can be built up for gold. Levels belong to the ship: another ship
## starts without any, and sinking costs some. ShipState.upgrades = {part: level}.
## Upgrades give the plain numbers; gear is there to change how a ship is sailed.

const PARTS: Array[String] = ["Hull", "Cannons", "Crew", "Sails"]
const MOST := 6
const ABOUT := {
	Hull = "+3% hull and one more shield bar on each side. Levels 3 and 6: the bars come back faster",
	Cannons = "+2% damage and +2% range. Levels 3 and 6: one more cannon on each side",
	Crew = "loads in 2% less time, skills are ready 4% sooner. Levels 3 and 6: faster repairs at sea",
	Sails = "+1.5% speed and +3% turning. Levels 3 and 6: better into the wind",
}
const BAR := 0.04 ## of the catalog's hull that one shield bar stops
const PRICE: Array[int] = [30, 70, 130, 250, 450, 600, 900] ## first level on a ship, by tier
const CREEP := 0.05 ## below tier 6 every level bought adds this share of the first price
const GROWTH := 1.22 ## from tier 6 on every level bought multiplies the price by this
const LATE_TIER := 6
const SPARED_TIER := 2 ## ships up to this tier lose no levels when they sink

static func top(tier: int) -> int:
	return mini(tier, MOST)

static func total(levels: Dictionary) -> int:
	var n := 0
	for part: String in levels:
		n += int(levels[part])
	return n

## What the next level costs, of whatever part: it goes by all the levels the ship has.
static func cost(tier: int, have: int) -> int:
	var first := float(PRICE[clampi(tier, 1, PRICE.size()) - 1])
	return roundi(first * (pow(GROWTH, have) if tier >= LATE_TIER else 1.0 + CREEP * have) / 5.0) * 5

## A third of every part goes down with the ship, rounded up.
static func after_sinking(tier: int, levels: Dictionary) -> Dictionary:
	var left := {}
	for part: String in levels:
		var n := int(levels[part])
		if tier > SPARED_TIER:
			n -= ceili(n / 3.0)
		if n > 0:
			left[part] = n
	return left

## Works the levels into the numbers of a ship, in place.
static func fit(d: Dictionary, levels: Dictionary) -> void:
	var hull := int(levels.get("Hull", 0))
	var guns := int(levels.get("Cannons", 0))
	var crew := int(levels.get("Crew", 0))
	var sails := int(levels.get("Sails", 0))
	d.bars = hull
	d.bar = roundf(float(d.hp) * BAR)
	d.knit = 1.0 + 0.5 * (hull / 3)
	d.hp = float(d.hp) * (1.0 + 0.03 * hull)
	d.ball = float(d.ball) * (1.0 + 0.02 * guns)
	d.range = float(d.range) * (1.0 + 0.02 * guns)
	d.ports = int(d.guns) + top(d.tier) / 3 # gun ports on each side, some of them shut
	d.guns = int(d.guns) + guns / 3
	d.reload = float(d.reload) * (1.0 - 0.02 * crew)
	d.haste = 1.0 - 0.04 * crew
	d.tend = 1.0 + 0.75 * (crew / 3)
	d.speed = float(d.speed) * (1.0 + 0.015 * sails)
	d.turn = float(d.turn) * (1.0 + 0.03 * sails)
	d.upwind = float(d.upwind) + 0.05 * (sails / 3)
	d.built = [hull, sails] # for the look of the ship
