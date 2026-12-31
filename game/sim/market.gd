class_name Market
extends RefCounted
## What goods cost and how prices move. Each port keeps a `glut` per good: units above (or
## below) what it is used to. Selling adds to it, buying takes away, and it fades over some
## minutes. Prices follow the glut alone, so a trade undone at once costs and earns nothing.

const GOODS: Array[String] = ["Fish", "Sugar", "Timber", "Rum", "Iron", "Cloth", "Spice", "Powder"]
const BASE_PRICE := { Fish = 14, Sugar = 20, Timber = 30, Rum = 42, Iron = 50, Cloth = 58, Spice = 72, Powder = 88 }
## By port number: two goods it makes and sells cheaply, three it wants and pays well for.
const MAKES: Array[Array] = [["Rum", "Cloth"], ["Fish", "Sugar"], ["Timber", "Iron"], ["Powder", "Iron"], ["Sugar", "Spice"], ["Fish", "Timber"]]
const WANTS: Array[Array] = [["Timber", "Iron", "Spice"], ["Cloth", "Iron", "Powder"], ["Fish", "Rum", "Spice"], ["Fish", "Sugar", "Rum"], ["Timber", "Cloth", "Powder"], ["Sugar", "Rum", "Cloth"]]
const CHEAP := 0.75
const DEAR := 1.25
const DEPTH := 4500.0 ## gold's worth that moves a price by a factor e: dear goods sell out sooner than cheap ones
const FADE := 300.0 ## seconds for a glut to shrink to a third
const STORM := 0.25 ## how much more ports pay in a full storm for what they want
const NEWS_EVERY := 200.0
const SHORT := 0.5 ## a shortage, as a share of the good's depth

static func depth(good: String) -> float:
	return DEPTH / BASE_PRICE[good]

static func open(port: Dictionary, number: int) -> void:
	var glut := {}
	for g in GOODS:
		glut[g] = 0.0
	port.number = number
	port.glut = glut
	port.storm = 0.0

static func makes(port: Dictionary, good: String) -> bool:
	return good in MAKES[port.number % MAKES.size()]

static func wants(port: Dictionary, good: String) -> bool:
	return good in WANTS[port.number % WANTS.size()]

## Price of the next unit bought here. The next one sold brings price(port, good, 1).
static func price(port: Dictionary, good: String, more := 0) -> int:
	var usual := CHEAP if makes(port, good) else (DEAR * (1.0 + STORM * float(port.storm)) if wants(port, good) else 1.0)
	return maxi(1, roundi(BASE_PRICE[good] * usual * clampf(exp(-(float(port.glut[good]) + more) / depth(good)), 0.35, 2.5)))

static func fade(port: Dictionary, seconds: float, storm: float) -> void:
	port.storm = storm
	for g in GOODS:
		port.glut[g] *= exp(-seconds / FADE)

## Buys (n > 0) or sells (n < 0) unit by unit, each at its own price. Returns how many moved.
static func deal(port: Dictionary, s: ShipState, good: String, n: int) -> int:
	var moved := 0
	var held := int(s.cargo.get(good, 0))
	if n > 0:
		n = mini(n, int(s.def.cargo) - s.cargo_used())
		while moved < n and s.purse() >= price(port, good):
			var cost := price(port, good)
			s.pay(cost)
			s.paid[good] = float(s.paid.get(good, 0.0)) + cost
			port.glut[good] -= 1.0
			moved += 1
		s.cargo[good] = held + moved
		return moved
	n = mini(-n, held)
	var profit := 0.0
	if n > 0:
		var each := float(s.paid.get(good, 0.0)) / held
		while moved < n:
			var got := price(port, good, 1)
			s.gold += got
			profit += got - each
			port.glut[good] += 1.0
			moved += 1
		s.cargo[good] = held - moved
		s.paid[good] = each * (held - moved)
		s.xp += maxi(0, int(profit / 40.0)) # only a real gain teaches anything
		if wants(port, good):
			Towns.grow(port, maxf(0.0, profit) / 10.0)
	return moved

# --- Merchants of the computer ----------------------------------------------

## Unloads here, loads something this port makes and picks a port that wants it. A ship that
## was `afloat` when the world began took nothing off the quay.
static func turn_round(s: ShipState, w: SimWorld, at: int, afloat := false) -> void:
	var port := w.map.ports[at]
	for g: String in s.cargo:
		port.glut[g] += float(s.cargo[g])
	s.cargo.clear()
	var good: String = MAKES[at % MAKES.size()][w.trade_rng.randi_range(0, 1)]
	var n := int(float(s.def.cargo) * 0.3)
	s.cargo[good] = n
	if not afloat:
		Towns.grow(port, 1.0)
		port.glut[good] -= n
	var to: Array[int] = []
	for p in w.map.ports:
		if wants(p, good) and p.number != at:
			to.append(p.number)
	s.errand = to[w.trade_rng.randi_range(0, to.size() - 1)]
