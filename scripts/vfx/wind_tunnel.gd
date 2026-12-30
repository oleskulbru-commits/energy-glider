extends MeshInstance3D

const WIND := preload("res://shaders/wind_tunnel.gdshader")
const SIDES := 32
const CENTER_HEIGHT := 2.4
const MIN_ALIGNMENT := 0.5 # cos(60 degrees)
const FEATHER := 0.32


class Gust:
	var formation: float
	var active: float
	var dissipation: float
	var dormant: float
	var phase: float

	func _init(rng: RandomNumberGenerator, size: float) -> void:
		formation = rng.randf_range(2.0, 4.0)
		active = rng.randf_range(20.0, 45.0) * (1.0 + 0.15 * (size - 1.0))
		dissipation = rng.randf_range(3.0, 5.0)
		dormant = rng.randf_range(15.0, 40.0)
		phase = rng.randf() * period()

	func period() -> float:
		return formation + active + dissipation + dormant

	# The leading and trailing edges both move from the mouth to the exit.
	func fronts(seconds: float) -> Vector2:
		var t := fposmod(seconds + phase, period())
		var head := clampf(t / formation, 0.0, 1.0)
		var tail := clampf((t - formation - active) / dissipation, 0.0, 1.0)
		return Vector2(head, tail) * (1.0 + FEATHER)


class Route:
	var start: Vector2
	var finish: Vector2
	var bend: float
	var size_multiplier := 1.0
	var gust: Gust
	var delay := 0.0

	func _init(entry: Vector2, exit_point: Vector2, amplitude := 0.0) -> void:
		start = entry
		finish = exit_point
		bend = amplitude

	func offset_at(t: float) -> float:
		# Opposite lobes with straight run-ins at both ends.
		return bend * sin(TAU * t) * sin(PI * t) * sin(PI * t)

	func point_at(t: float) -> Vector2:
		var heading := start.direction_to(finish)
		return start.lerp(finish, t) + Vector2(heading.y, -heading.x) * offset_at(t)

	func deck_height_at(t: float, rise: float) -> float:
		return rise*t


var _length: float
var _deck_radius := 0.0
var _size_multiplier := 1.0
var _centers := PackedVector2Array()
var _fronts := Vector2(1.0 + FEATHER, 0.0)
var sand_route: Route
var sand_opacity := 1.0


func update_gust(route: Route, seconds: float) -> void:
	var fronts := route.gust.fronts(seconds - route.delay)
	if fronts == _fronts:
		return
	_fronts = fronts
	visible = fronts.x > fronts.y
	if visible:
		(material_override as ShaderMaterial).set_shader_parameter("fronts", fronts)


func fade_out() -> Tween:
	remove_from_group("wind_tunnels")
	if not visible:
		queue_free()
		return null
	var fade := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var material := material_override as ShaderMaterial
	fade.tween_method(func(value: float):
		sand_opacity = value
		material.set_shader_parameter("opacity", value)
	, 1.0, 0.0, 2.0)
	fade.tween_callback(queue_free)
	return fade


func radius_at(distance: float) -> float:
	if _deck_radius > 0:
		return _deck_radius
	return _size_multiplier * lerpf(9.0, 5.0, smoothstep(0.0, 19.0, distance))


func flow_at(world_pos: Vector3, travel: Vector3) -> float:
	var point := to_local(world_pos)
	var d := -point.x
	if d < 0.0 or d > _length:
		return 0.0
	var t := d / _length
	var strength := smoothstep(t, t + FEATHER, _fronts.x) - smoothstep(t, t + FEATHER, _fronts.y)
	if strength <= 0.0:
		return 0.0
	var rows := _centers.size() - 1
	var sample := d / _length * rows
	var row := mini(int(sample), rows - 1)
	var center := _centers[row].lerp(_centers[row + 1], sample - row)
	if _deck_radius > 0 and point.y < center.x:
		return 0.0
	if Vector2(point.y, point.z).distance_to(center) > radius_at(d):
		return 0.0
	var direction := Vector3(travel.x, 0.0, travel.z).normalized()
	var tangent := Vector3(-_length / rows, 0, _centers[row + 1].y - _centers[row].y)
	var alignment := direction.dot(global_basis * tangent.normalized())
	return signf(alignment) * strength if absf(alignment) >= MIN_ALIGNMENT else 0.0


func build(terrain: TerrainManager, route: Route, deck_y := 0.0, deck_radius := 0.0, rise := 0.0) -> void:
	_deck_radius = deck_radius
	if deck_radius == 0:
		sand_route = route
		add_to_group("sand_tunnels")
	var heading := route.start.direction_to(route.finish)
	_length = route.start.distance_to(route.finish)
	_size_multiplier = route.size_multiplier
	global_rotation.y = atan2(heading.y, -heading.x)
	var base_y := deck_y if deck_radius > 0 else terrain.sample_height(route.start.x, route.start.y)
	global_position = Vector3(route.start.x, base_y, route.start.y)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Sample a common centerline for the shader mesh and wind physics.
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rows := ceili(_length / 2.0)
	for row in range(rows + 1):
		var t := float(row) / rows
		var distance := _length * t
		var point := route.point_at(t)
		var height := route.deck_height_at(t,rise) if deck_radius > 0 else terrain.sample_height(point.x, point.y) - global_position.y + CENTER_HEIGHT * _size_multiplier
		var radius := radius_at(distance)
		var lateral := route.offset_at(t)
		_centers.append(Vector2(height, lateral))
		for side in range(SIDES + 1):
			var turn := float(side) / SIDES
			# Deck tunnels occupy only the upper semicircle, edge to edge.
			var angle := PI * (turn - 0.5) if deck_radius > 0 else TAU * turn
			var radial := Vector3(0, cos(angle), sin(angle))
			surface.set_normal(radial)
			surface.set_uv(Vector2(distance, turn))
			surface.add_vertex(Vector3(-distance, height, lateral) + radius * radial)
			if row > 0 and side > 0:
				var i := row * (SIDES + 1) + side
				var prev := i - SIDES - 1
				for index in [prev - 1, prev, i, prev - 1, i, i - 1]:
					surface.add_index(index)
	mesh = surface.commit()
	var material := ShaderMaterial.new()
	material.shader = WIND
	material.set_shader_parameter("length_m", _length)
	material.set_shader_parameter("feather", FEATHER)
	material.set_shader_parameter("fronts", _fronts)
	material_override = material
	add_to_group("wind_tunnels")
