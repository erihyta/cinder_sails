class_name ShipState
extends RefCounted
## Everything the server needs to know about one ship. Plain data, 2D only.

enum Faction { PLAYER, MERCHANT, PIRATE }
enum Ammo { ROUND, CHAIN }

var id := 0
var def: Dictionary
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
var in_aim := Vector2.INF ## world point, or INF for auto-aim
var in_ammo := Ammo.ROUND

# Condition
var hp := 1.0
var sail_hp := 1.0 ## 0..1
var reload_port := 0.0
var reload_starboard := 0.0
var ability_cd := 0.0
var ability_time := 0.0
var alive := true
var dead_time := 0.0
var last_hit_by := 0
var since_hit := 99.0
var ground_cd := 0.0

# Economy
var gold := 0
var xp := 0
var cargo := {}

# AI
var ai := false
var ai_goal := Vector2.INF
var ai_target := 0
var ai_think := 0.0
var ai_side := 1.0

func setup(ship_id: String) -> void:
	def = ShipCatalog.by_id(ship_id)
	hp = def.hp
	sail_hp = 1.0
	reload_port = 0.0
	reload_starboard = 0.0
	ability_cd = 0.0
	ability_time = 0.0
	alive = true
	dead_time = 0.0

func forward() -> Vector2:
	return Vector2.from_angle(heading)

## Starboard is +90 degrees because y points "down" the map (3D +z).
func starboard() -> Vector2:
	return Vector2.from_angle(heading + PI / 2.0)

func cargo_used() -> int:
	var n := 0
	for k: String in cargo:
		n += int(cargo[k])
	return n

func hostile_to(o: ShipState) -> bool:
	return (faction == Faction.PIRATE) != (o.faction == Faction.PIRATE)
