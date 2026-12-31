class_name Gear
extends RefCounted
## What a captain can fit to a ship: one item in each of six places. Gear belongs to the
## captain and fits any ship. `fit` is the only place that turns items into numbers; the
## rest of the sim just reads ShipState.def.

const PLACES: Array[String] = ["Guns", "Sails", "Hull", "Bow", "Officer", "Charm"]
const GRADES: Array[String] = ["", "Fine", "Master"]
const PRICE: Array[int] = [250, 700, 1800] ## what a grade costs in all; less what you paid for the one before
const CHARM_PRICE := 2500

## by = per cent for each grade. how: "more" multiplies a number every ship has, "is" sets
## one of EXTRA. also = a fixed change on top. Charms have one grade and change a rule.
## Plain numbers stay small here, because upgrades (Upgrades) already give those.
const ITEMS := {
	long_guns = { place = "Guns", name = "Long guns", text = "+%d%% range", how = "more", stat = "range", by = [4, 6, 8] },
	quick_crews = { place = "Guns", name = "Quick crews", text = "loads in %d%% less time", how = "less", stat = "reload", by = [3, 4, 5] },
	heavy_shot = { place = "Guns", name = "Heavy shot", text = "+%d%% damage, 6%% less range", how = "more", stat = "ball", by = [4, 6, 8], also = { range = -6 } },
	studding_sails = { place = "Sails", name = "Studding sails", text = "+%d%% speed downwind", how = "is", stat = "downwind", by = [4, 6, 8] },
	lateen_cut = { place = "Sails", name = "Lateen cut", text = "+%d%% speed into the wind", how = "is", stat = "upwind", by = [10, 15, 20] },
	storm_canvas = { place = "Sails", name = "Storm canvas", text = "sails take %d%% less damage", how = "is", stat = "sail_guard", by = [25, 38, 50] },
	copper_bottom = { place = "Hull", name = "Copper bottom", text = "+%d%% speed", how = "more", stat = "speed", by = [2, 3, 4] },
	oak_ribs = { place = "Hull", name = "Oak ribs", text = "+%d%% hull", how = "more", stat = "hp", by = [3, 4, 5] },
	wet_hides = { place = "Hull", name = "Wet hides", text = "fire hurts %d%% less", how = "is", stat = "fire_guard", by = [25, 38, 50] },
	iron_ram = { place = "Bow", name = "Iron ram", text = "+%d%% ramming, half the harm to you", how = "is", stat = "ram", by = [25, 38, 50], sets = { ram_back = 0.25 } },
	spritsail = { place = "Bow", name = "Spritsail", text = "+%d%% turning", how = "more", stat = "turn", by = [4, 6, 8] },
	bow_anchor = { place = "Bow", name = "Bow anchor", text = "hold Space: turn %d%% faster, lose way", how = "is", stat = "anchor", by = [80, 115, 150] },
	master_gunner = { place = "Officer", name = "Master gunner", text = "guns swing %d%% wider", how = "more", stat = "traverse", by = [10, 15, 20] },
	carpenter = { place = "Officer", name = "Carpenter", text = "mends %d%% of the hull a minute, even in a fight", how = "is", stat = "mend", by = [8, 12, 16] },
	quartermaster = { place = "Officer", name = "Quartermaster", text = "+%d%% hold", how = "more", stat = "cargo", by = [10, 15, 20] },
	alchemist = { place = "Officer", name = "Alchemist", text = "patches on the water last %d%% longer", how = "is", stat = "brew", by = [15, 22, 30] },
	fog_bell = { place = "Charm", name = "Fog bell", text = "your fog follows your ship", how = "is", stat = "fog_follows", by = [100] },
	fire_chain = { place = "Charm", name = "Fire chain", text = "fire barrels burn in a line", how = "is", stat = "fire_line", by = [100] },
	sea_glass = { place = "Charm", name = "Sea glass", text = "your ship puts out the fires it sails through", how = "is", stat = "douses", by = [100] },
}
## What a ship has without gear, besides the numbers in the catalog. Shares, 1 = 100%.
const EXTRA := { downwind = 0.0, upwind = 0.0, sail_guard = 0.0, fire_guard = 0.0, ram = 0.0, ram_back = SimWorld.RAM_BACK, anchor = 0.0, mend = 0.0, brew = 0.0, fog_follows = 0.0, fire_line = 0.0, douses = 0.0, traverse = SimWorld.TRAVERSE }

## Every port sells the plain grade of everything but charms. Its own trade it sells up to Fine,
## from level 2 in all grades (charms start there), and at level 3 it has the rest up to Fine too.
const TRADES: Array[Array] = [["Guns"], ["Sails", "Bow"], ["Hull", "Officer"], ["Charm"]]

static func top_grade(id: String) -> int:
	return ITEMS[id].by.size()

## The best grade the port with this number sells, 0 for none.
static func sold_at(port: int, id: String, level := 3) -> int:
	if ITEMS[id].place in TRADES[port % TRADES.size()]:
		if ITEMS[id].place == "Charm":
			return int(level >= 2)
		return top_grade(id) if level >= 2 else 2
	return 0 if ITEMS[id].place == "Charm" else (2 if level >= 3 else 1)

static func price(id: String, grade: int) -> int:
	if grade <= 0:
		return 0
	return CHARM_PRICE if ITEMS[id].place == "Charm" else PRICE[grade - 1]

static func title(id: String, grade: int) -> String:
	var prefix: String = GRADES[clampi(grade - 1, 0, 2)]
	return ITEMS[id].name if prefix == "" else prefix + " " + (ITEMS[id].name as String).to_lower()

static func about(id: String, grade: int) -> String:
	var item: Dictionary = ITEMS[id]
	return item.text % item.by[maxi(grade, 1) - 1] if "%d" in item.text else item.text

## The catalog's ship with these items aboard. fitted: place -> id, owned: id -> grade.
static func fit(ship: Dictionary, fitted: Dictionary, owned: Dictionary, levels := {}) -> Dictionary:
	var d := ship.duplicate()
	d.merge(EXTRA)
	for place: String in fitted:
		var id: String = fitted[place]
		var item: Dictionary = ITEMS[id]
		var share: float = item.by[int(owned[id]) - 1] / 100.0
		match item.how:
			"more": d[item.stat] *= 1.0 + share
			"less": d[item.stat] *= 1.0 - share
			"is": d[item.stat] = share
		for stat: String in item.get("also", {}):
			d[stat] *= 1.0 + item.also[stat] / 100.0
		d.merge(item.get("sets", {}), true)
	Upgrades.fit(d, levels)
	d.hp = roundf(d.hp)
	d.cargo = roundf(d.cargo)
	return d
