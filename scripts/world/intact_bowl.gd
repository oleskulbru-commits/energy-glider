extends "res://scripts/world/causeway_bowl.gd"

enum Kind { UPRIGHT, TILTED, BURIED }
var kind: Kind
var extent: float
var uphill: Vector2
var slope: float
var depth: float
var ground: TerrainManager
var route_axis: Vector2
var link := -1
var pitch := 0.0

class BowlFlow extends Tunnel.Route:
	var surface_height: Callable

	func offset_at(t: float) -> float:
		return bend*sin(PI*t)

	func deck_height_at(t: float, _rise: float) -> float:
		return surface_height.call(point_at(t))

# All three surfaces use the same parabola for the visible stone, hover
# height, bank normal and the path of the wind.
func _profile(d: Vector2) -> float:
	return slope*d.dot(uphill)+pitch*d.dot(route_axis)+depth*d.length_squared()/(extent*extent)

func _vertex(angle: float, ring: int, _whole: bool) -> Vector3:
	var d := Vector2.from_angle(angle)*extent*ring/RINGS
	return Vector3(d.x,_profile(d),d.y)

func height(point: Vector2) -> float:
	var d := point-mouth
	if d.length_squared()>extent*extent:
		return -INF
	var top := position.y+_profile(d)
	if top<=ground.natural_height(point.x,point.y):
		return -INF
	return top

func normal(point: Vector2) -> Vector3:
	var gradient := slope*uphill+pitch*route_axis+2*depth*(point-mouth)/(extent*extent)
	return Vector3(-gradient.x,1,-gradient.y).normalized()

func configure(terrain: TerrainManager, center: Vector2, outward: Vector2, size: float, style: Kind, deck: float, stone: Material) -> void:
	ground = terrain
	mouth = center
	kind = style
	extent = size
	uphill = -outward if kind==Kind.BURIED else outward
	slope = tan(deg_to_rad([0.0,16.0,30.0][kind]))
	depth = extent*[0.22,0.34,0.21][kind]
	if link>=0:
		# A shallow basin lets the rider keep speed while traversing the bank.
		slope = tan(deg_to_rad(15))
		depth = extent*0.27
		if link==0:
			pitch = 0.10
		elif link==1:
			pitch = 0.065
		elif link==2:
			pitch = 0.09
		elif link==3:
			pitch = 0.04
	# Keep the jump-in edge just below the route. Bury the recovery
	# edge in the actual local sand, independent of the route elevation.
	var low := center-uphill*extent
	var lip := terrain.natural_height(low.x,low.y)-5 if kind==Kind.BURIED else deck-2
	if link>=0:
		lip = deck-(3 if link==0 else 5)
	if link==3:
		lip = deck-extent*slope+1
	grade = lip+extent*slope-depth
	if kind!=Kind.BURIED:
		for ring in 6:
			for sector in 20:
				var d := Vector2.from_angle(TAU*sector/20.0)*extent*ring/5.0
				grade = maxf(grade,terrain.natural_height(center.x+d.x,center.y+d.y)+1.0-_profile(d))
	position = Vector3(center.x,SUBMERGED,center.y)
	material_override = stone
	mesh = _geometry(true,true)

func _flow_height(point: Vector2) -> float:
	return maxf(_profile(point-mouth),ground.natural_height(point.x,point.y)-grade)

func activate(terrain: TerrainManager) -> void:
	set_rise(1)
	_add_walls()
	if kind==Kind.UPRIGHT:
		return
	var route := BowlFlow.new(mouth-uphill*(extent-1),mouth+uphill*(extent-1),extent*0.16)
	if link>=0:
		var entry := (-route_axis*0.6-uphill*0.8) if link!=1 else (-route_axis*0.96-uphill*0.28)
		var exit := (route_axis*0.6-uphill*0.8) if link!=0 else (route_axis*0.96-uphill*0.28)
		var bend := route_axis.orthogonal().dot(uphill)*extent*0.19
		route = BowlFlow.new(mouth+entry*(extent-1),mouth+exit*(extent-1),bend)
	route.surface_height = _flow_height
	wind = Tunnel.new()
	add_child(wind)
	wind.add_to_group("causeway_wind")
	wind.build(terrain,route,grade,extent*0.21)
