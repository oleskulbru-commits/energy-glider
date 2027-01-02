extends RefCounted

## A vertical profile in local west-positive metres. Built with the plan and
## shared, read-only, by the terrain, skyline, collision and scatter workers.
const Bridge := preload("res://scripts/test/canyons_bridge.gd")
const LEDGE_LINE := 32.0
const CUT_MARGIN := 13.0

var start: float
var finish: float
var terrace := 0.0
var channel := 0.0
var bridge: Bridge
var climb := Vector2.ZERO
var descent := Vector2.ZERO
var rise := 0.0
var tower := false
var ledge_side := 0.0
var run_up := 0.0
var lip := 0.0


func _init(east: float, west: float) -> void:
	start = east
	finish = west


func label() -> String:
	if bridge:
		return "Rock bridge · high left" if bridge.bend > 0.0 else "Rock bridge · high right"
	if tower:
		return "Tower overlook"
	if ledge_side != 0.0:
		var approach := "Descent · jump" if rise > 0.0 else "Rock jump"
		return approach + (" left" if ledge_side > 0.0 else " right")
	if rise > 0.0:
		return "Long descent"
	if channel > 0.0:
		return "Eroded channel"
	if terrace > 0.0:
		return "Elevated outer bank"
	return ""


func checkpoint() -> float:
	if bridge:
		return bridge.west - bridge.HALF_SPAN - bridge.APPROACH - 46.0
	if rise > 0.0:
		return climb.y - (170.0 if tower else 80.0)
	if ledge_side != 0.0:
		return jump_checkpoint()
	return start + 0.12 * (finish - start)


func jump_checkpoint() -> float:
	return run_up - 50.0


# Ease into a near-constant climb. Putting all the grade in the middle of
# a smoothstep would cost the rider too much cruise speed.
static func _ramp(t: float) -> float:
	const EASE := 0.16
	t = clampf(t, 0.0, 1.0)
	if t < EASE:
		return t * t / (2.0 * EASE * (1.0 - EASE))
	if t > 1.0 - EASE:
		return 1.0 - (1.0 - t) * (1.0 - t) / (2.0 * EASE * (1.0 - EASE))
	return (t - 0.5 * EASE) / (1.0 - EASE)


func lift(west: float) -> float:
	if rise == 0.0 or west <= climb.x or west >= descent.y:
		return 0.0
	if west < climb.y:
		return rise * _ramp(inverse_lerp(climb.x, climb.y, west))
	return rise * (1.0 - smoothstep(descent.x, descent.y, west))


# In an open bowl, bend just the takeoff bank in towards the wash. Narrow
# bends keep both original banks. Cut the high trail into the toe below.
func bank_width(west: float, width: float) -> float:
	const TOE := LEDGE_LINE + 2.0
	if width <= TOE:
		return width
	var spur := smoothstep(run_up - 235.0, run_up, west) * (1.0 - smoothstep(lip + 15.0, lip + 172.0, west))
	return lerpf(width, TOE, spur)


func ledge_offset(west: float) -> float:
	var entry := smoothstep(run_up - 160.0, run_up - 40.0, west)
	var turn := smoothstep(lip - 35.0, lip + 55.0, west)
	return ledge_side * LEDGE_LINE * entry * (1.0 - turn)


# Negative inside the riding strip. Both rock placement and the height
# field use the same clearance, including the two ends of a bridge.
func trail_offset(west: float) -> float:
	return bridge.upper_offset(west) if bridge else ledge_offset(west)


func cut_distance(west: float, across: float) -> float:
	return absf(across - trail_offset(west)) - CUT_MARGIN


# The inner edge breaks first. The rock facing follows the same stagger
# as the terrain where the shelf runs back into the bank.
func ledge_end(across: float) -> float:
	var outside := smoothstep(31.0, 55.0, across)
	return lip + outside * (15.0 + 4.0 * sin(across * 0.47))


func _ledge_height(west: float, across: float, bed: float) -> float:
	if west < run_up - 24.0 or west > lip + 52.0 or across <= 9.0:
		return bed
	# Shape the ramp, the broken rock face and the runout in the collision
	# heightfield itself. Launch velocity comes from the last uphill metres.
	var line := maxf(22.0, absf(ledge_offset(west)))
	var rib := sin(west * 0.15) + 0.62 * sin(west * 0.39)
	var edge := maxf(9.0, line - 19.0 + 1.7 * rib)
	var shoulder := 0.32 * smoothstep(edge, edge + 4.0, across) + 0.68 * smoothstep(edge + 5.0, line - 7.0, across)
	# Smooth the runout under the inward turn even on a banked S-bend.
	shoulder = lerpf(shoulder, smoothstep(9.0, 13.0, across), smoothstep(lip + 8.0, lip + 13.0, west))
	var apron := smoothstep(run_up - 24.0, run_up + 14.0, west) * (1.0 - smoothstep(lip + 16.0, lip + 52.0, west))
	var height := 11.0 * _ramp(inverse_lerp(run_up, lip - 24.0, west))
	height += 2.8 * smoothstep(lip - 18.0, lip + 2.0, west)
	var end := ledge_end(across)
	height *= 1.0 - smoothstep(end, end + 8.0, west)
	return lerpf(bed, 8.0 + height, apron * shoulder * (1.0 - smoothstep(57.0, 82.0, across)))


func floor_height(west: float, z: float, lines: Vector2, bed: float) -> float:
	var elevation := lift(west)
	if west <= start or west >= finish:
		return bed + elevation
	var t := inverse_lerp(start, finish, west)
	var envelope := smoothstep(0.0, 0.23, minf(t, 1.0 - t))
	if bridge:
		return bridge.floor_height(west, z - lines.x, bed, envelope)
	# Retain the natural camber, but damp short ripples on long grades.
	if elevation > 0.0:
		bed = lerpf(bed, 8.0, 0.74 * envelope * smoothstep(0.0, 9.0, elevation))
	if ledge_side != 0.0:
		bed = _ledge_height(west, (z - lines.x) * ledge_side, bed)
	if terrace > 0.0:
		var separation := lines.x - lines.y
		# A broad shoulder joins the low line between the freestanding stacks.
		# Collapse the height difference wherever the lines run together.
		var crest := smoothstep(0.09, 0.5, minf(t, 1.0 - t))
		var gap := absf(separation)
		var side := (z - lines.y) * signf(separation)
		var high := smoothstep(0.22 * gap, maxf(1.0, 0.82 * gap), side)
		var shelf := terrace * high * smoothstep(24.0, 115.0, gap)
		bed = lerpf(bed, 4.0 + shelf, crest)
	elif channel > 0.0:
		# Follow the cut through a fork, leaving an open shoulder for passing.
		var cross := absf(z - lines.y)
		var scour := 1.0 - smoothstep(10.0, 49.0, cross)
		bed = lerpf(bed, 8.0 - channel, envelope * scour)
	return bed + elevation
