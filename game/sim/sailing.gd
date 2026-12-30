class_name Sailing
extends RefCounted
## Points of sail. Angles are measured off the wind: 0 = bow straight into the
## wind, 180 = running dead before it. The floors are arcade-friendly: you are
## never stuck in irons, only slow.

const ANGLES := [0.0, 30.0, 45.0, 60.0, 90.0, 135.0, 180.0]
const SQUARE := [0.24, 0.32, 0.46, 0.66, 0.90, 1.00, 0.94]
const FORE_AFT := [0.28, 0.48, 0.74, 0.90, 1.00, 0.92, 0.78]
## Thrust per sail notch: furled, quarter, half, full.
const SAIL_POWER := [0.0, 0.35, 0.68, 1.0]

## Share of the rig that is square, from a rig string such as "ssl".
static func square_share(rig: String) -> float:
	return float(rig.count("s")) / maxf(1.0, rig.length())

static func off_wind_degrees(heading: float, wind_to: float) -> float:
	return absf(rad_to_deg(angle_difference(heading, wind_to + PI)))

static func efficiency(off_wind: float, square: float) -> float:
	var i := 0
	while i < ANGLES.size() - 2 and off_wind > ANGLES[i + 1]:
		i += 1
	var t := clampf(inverse_lerp(ANGLES[i], ANGLES[i + 1], off_wind), 0.0, 1.0)
	return lerpf(lerpf(FORE_AFT[i], FORE_AFT[i + 1], t), lerpf(SQUARE[i], SQUARE[i + 1], t), square)

static func point_name(off_wind: float) -> String:
	if off_wind < 35.0: return "In irons"
	if off_wind < 60.0: return "Close-hauled"
	if off_wind < 80.0: return "Close reach"
	if off_wind < 105.0: return "Beam reach"
	if off_wind < 155.0: return "Broad reach"
	return "Running"
