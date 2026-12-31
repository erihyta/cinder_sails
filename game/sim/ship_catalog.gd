class_name ShipCatalog
extends RefCounted
## Read-only ship table (data/ships.json). Shared by the sim and the client.

const MAX_TIER := 7

static var _all: Array[Dictionary] = []
static var _by_id := {}

static func all() -> Array[Dictionary]:
	_load()
	return _all

static func playable() -> Array[Dictionary]:
	return all().filter(func(s: Dictionary) -> bool: return s.status == "playable")

static func by_id(id: String) -> Dictionary:
	_load()
	return _by_id[id]

static func has(id: String) -> bool:
	_load()
	return _by_id.has(id)

## Highest tier that this much captain XP unlocks.
static func tier_for_xp(xp: int) -> int:
	var best := 1
	for s in all():
		if xp >= int(s.xp):
			best = maxi(best, int(s.tier))
	return best

static func xp_for_tier(tier: int) -> int:
	for s in all():
		if int(s.tier) == tier:
			return int(s.xp)
	return 0

static func _load() -> void:
	if not _all.is_empty():
		return
	var parsed: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/ships.json"))
	for s: Dictionary in parsed:
		_all.append(s)
		_by_id[s.id] = s
