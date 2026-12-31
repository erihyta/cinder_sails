class_name Towns
extends RefCounted
## Two sides, how they think of a captain, and how their towns grow. A captain's standing is
## ShipState.standing[side], -100..100. A port has `growth`, which never falls, and `level`.

enum { LEAGUE, FREE }
const SIDE_NAMES: Array[String] = ["Merchant League", "Free Captains"]
const SIDES: Array[int] = [LEAGUE, LEAGUE, LEAGUE, FREE, LEAGUE, FREE] ## by port number
const GROWTH: Array[int] = [0, 100, 300] ## needed for level 1, 2, 3
const OUTLAW := -30.0 ## League standing at which its patrols hunt you and its ports deal no more
const PACT := 20.0 ## Free Captains' standing at which pirates spare a black flag
const GRUMBLE := -20.0 ## sinking pirates never makes the Free Captains think worse than this
const FINE := 25 ## gold for each point below the line
const FAVOUR := 0.15 ## off the price of ships and gear at full standing (and on it at the worst)

static func side(port: Dictionary) -> int:
	return SIDES[port.number % SIDES.size()]

static func level_for(growth: float) -> int:
	var n := 0
	for g in GROWTH:
		n += int(growth >= g)
	return n

static func grow(port: Dictionary, by: float) -> void:
	port.growth += by # SimWorld sees to the level

## Ships of this tier are built from this level up.
static func level_for_tier(tier: int) -> int:
	return 1 if tier <= 2 else 2

static func refuses(s: ShipState, port: Dictionary) -> bool:
	return side(port) == LEAGUE and s.outlaw()

static func price_factor(s: ShipState, port: Dictionary) -> float:
	return (1.0 - FAVOUR * s.standing[side(port)] / 100.0) * (0.9 if port.level >= 3 else 1.0)

static func fine(s: ShipState) -> int:
	return ceili(OUTLAW + 1.0 - s.standing[LEAGUE]) * FINE

static func think(w: SimWorld, s: ShipState, which: int, by: float) -> void:
	var before := s.standing[which]
	var now := clampf(before + by, -100.0, 100.0)
	s.standing[which] = now
	var news := ""
	if which == LEAGUE and before > OUTLAW and now <= OUTLAW:
		news = "The League calls you an outlaw: its patrols will hunt you"
	elif which == LEAGUE and before <= OUTLAW and now > OUTLAW:
		news = "The League has forgiven you"
	elif which == FREE and before < PACT and now >= PACT:
		news = "Pirates will now leave you be under the black flag"
	elif which == FREE and before >= PACT and now < PACT:
		news = "Pirates no longer honour your black flag"
	if news != "":
		w.events.append({ type = "standing", ship = s.id, text = news })

## A captain sank this ship. `foul` = it was no enemy.
static func judge(w: SimWorld, killer: ShipState, victim: ShipState, foul: bool) -> void:
	match victim.faction:
		ShipState.Faction.PIRATE:
			think(w, killer, LEAGUE, 2.0)
			if killer.standing[FREE] > GRUMBLE:
				think(w, killer, FREE, -1.0)
		ShipState.Faction.MERCHANT:
			think(w, killer, LEAGUE, -10.0 if foul else -15.0)
			if not foul: think(w, killer, FREE, 8.0)
		ShipState.Faction.PATROL:
			think(w, killer, LEAGUE, -20.0)
			if not foul: think(w, killer, FREE, 10.0)
