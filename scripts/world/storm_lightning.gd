extends MeshInstance3D

## One report per bolt, even when the same channel flashes twice.
signal discharged(point: Vector3, distance: float)
signal bolt_formed(path: PackedVector3Array)
var _rng := RandomNumberGenerator.new()
var _lines := ImmediateMesh.new()
var _arc := StandardMaterial3D.new()
var _light := OmniLight3D.new()
const LOCK_TIME := 0.5
var _next := 0.6 - LOCK_TIME
var _pending := false
var _target: Vector3
var _interior := false
var _horizontal := false
var _bolt_alpha := 1.0
var _flash_gain := 1.0
var _elapsed := 1.0
var _center: Vector3
var _eye: Vector3
var _width: float
var _intercepted := false
var _strike_origin: Vector3


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	mesh = _lines
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_arc.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_arc.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_arc.cull_mode = BaseMaterial3D.CULL_DISABLED
	_arc.vertex_color_use_as_albedo = true
	_arc.disable_fog = true
	_arc.render_priority = -18
	_light.light_color = Color("b1c8ff")
	_light.omni_range = 72.0
	_light.light_energy = 0.0
	add_child(_light)
	hide()


func advance(delta: float, wall, camera: Camera3D, terrain: TerrainManager,
		half_width: float, wake: float, intensity: float) -> void:
	_next -= delta
	_elapsed += delta
	if _next <= 0.0:
		if not _pending:
			_select_target(wall, camera.global_position, terrain, half_width, wake)
			_next = LOCK_TIME
			_pending = true
		else:
			_eye = camera.global_position
			_strike(wall)
			_elapsed = 0.0
			_next = _rng.randf_range(1.65, 4.2) - LOCK_TIME
			_pending = false
	var reduced := bool(GameSettings.preferences.get("reduced", false))
	var pulse := 1.0 - smoothstep(0.025, 0.44, _elapsed)
	if not reduced:
		pulse = maxf(exp(-_elapsed * 13.0), 0.72 * exp(-absf(_elapsed - 0.134) * 24.0))
	var power := pulse * intensity * (0.18 if reduced else 1.0)
	visible = power > 0.005
	if visible and _intercepted:
		# Keep the contact point attached to the moving curtain during the afterflash.
		global_position = wall.global_position - _strike_origin
	_arc.albedo_color = Color(1, 1, 1, power * _bolt_alpha)
	_light.light_energy = 38.0 * power
	var dust := wall.material_override as ShaderMaterial
	dust.set_shader_parameter("flash", power * _flash_gain)
	if visible:
		dust.set_shader_parameter("discharge", wall.to_local(_center + global_position))


static func band_for_roll(roll: int) -> Vector2:
	if roll < 25:
		return Vector2(0, 40)
	if roll < 65:
		return Vector2(40, 200)
	return Vector2(200, 1500)


func _sample_band(origin: Vector3, band: Vector2, half_width: float, wake: float) -> Vector3:
	# Uniform area in the annulus. Reject positions outside the moving wall
	# without clamping distant strikes onto a closer edge or rerolling the band.
	for attempt in 64:
		var radius := sqrt(_rng.randf_range(band.x * band.x, band.y * band.y))
		var point := origin + Vector3.RIGHT.rotated(Vector3.UP, _rng.randf_range(0.0, TAU)) * radius
		if absf(point.z) < half_width and point.x >= -wake - 30.0 and point.x <= 240.0:
			return point
	return origin + Vector3.FORWARD * signf(origin.z + 0.0001) * band.y


func _select_target(wall, eye: Vector3, terrain: TerrainManager, half_width: float, wake: float) -> void:
	var rider: Vector3 = wall._board.global_position
	_interior = wall.exposure(rider) >= 0.5
	var local: Vector3 = wall.to_local(eye)
	var lateral := half_width - 220.0
	_horizontal = not _interior and _rng.randf() < 0.35
	if _interior:
		var band := band_for_roll(_rng.randi_range(0, 99))
		local = _sample_band(wall.to_local(rider), band, half_width, wake)
	else:
		local.x = 126.0 if local.x > 0.0 else -wake + 35.0
		local.z = _rng.randf_range(-lateral, lateral)
	_target = wall.to_global(local)
	_target.y = _rng.randf_range(170.0, 265.0) if _horizontal else terrain.sample_height(_target.x, _target.z) - 1.0


func _strike(wall) -> void:
	global_position = Vector3.ZERO
	_strike_origin = wall.global_position
	# Resolve against the curtain at discharge, after the world-space lock delay.
	var end: Vector3 = _target if _horizontal else wall.intercept_lightning(_target)
	_intercepted = end != _target
	var distance := _eye.distance_to(end)
	_bolt_alpha = 1.0 - smoothstep(35.0, 200.0, distance) if _interior else 1.0
	_flash_gain = lerpf(1.1, 0.25, smoothstep(40.0, 1100.0, distance)) if _interior else 1.15
	_light.global_position = end + Vector3.UP * 8.0
	var side: Vector3 = wall.global_basis.z
	var start := end + Vector3.UP * _rng.randf_range(255.0, 345.0) + side * _rng.randf_range(-85.0, 85.0)
	if _intercepted:
		var outward := signf((end - _target).dot(side))
		start += side * outward * 110.0
		_light.global_position = end
	if _horizontal:
		start = end - side * signf(wall.to_local(end).z) * _rng.randf_range(300.0, 560.0) + Vector3.UP * 65.0
		_light.global_position = end
	_center = end.lerp(start, 0.035 if _interior else 0.52)
	discharged.emit(_center, _eye.distance_to(_center))
	_width = clampf(_eye.distance_to(end) * 0.00145, 0.09, 3.6)
	_lines.clear_surfaces()
	_lines.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _arc)
	_branch(start, end, 1.0, 8)
	_lines.surface_end()


func _branch(start: Vector3, end: Vector3, weight: float, forks: int) -> void:
	var points := PackedVector3Array([start,end])
	for step in (8 if forks and _width < 0.2 else (6 if forks else 4)):
		var refined := PackedVector3Array([start])
		for j in points.size() - 1:
			var a := points[j]
			var b := points[j + 1]
			var offset := Vector3(_rng.randf_range(-1,1), _rng.randf_range(-0.5,0.5), _rng.randf_range(-1,1))
			refined.append((a+b)*0.5 + offset * a.distance_to(b) * 0.19)
			refined.append(b)
		points = refined
	# The shield absorbs the whole bolt. Never redirect damage onto a nearby rider.
	if forks > 0 and not _intercepted:
		bolt_formed.emit(points)
	var previous := Vector3.ZERO
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var tangent := points[mini(i + 2, points.size() - 1)] - a
		var across := tangent.cross(_eye - a).normalized() * _width * weight
		if i == 0:
			previous = across
		if across.dot(previous) < 0.0:
			across = -across
		_strip(a, b, previous * 5.0, across * 5.0, Color(0.32, 0.46, 1.0, 0.08 * weight))
		_strip(a, b, previous * 2.2, across * 2.2, Color(0.42, 0.6, 1.0, 0.22 * weight))
		_strip(a, b, previous, across, Color(1, 1, 1, weight))
		previous = across
	for i in forks:
		var root := points[_rng.randi_range(6, points.size() - 10)]
		var fork := (end-start).rotated(Vector3.FORWARD, _rng.randf_range(-1.2,1.2))
		fork = fork.rotated(Vector3.RIGHT, _rng.randf_range(-1.1,1.1))
		_branch(root, root + fork * _rng.randf_range(0.11,0.33), 0.47, 0)


func _strip(a: Vector3, b: Vector3, first: Vector3, last: Vector3, tint: Color) -> void:
	_lines.surface_set_color(tint)
	for vertex in [a-first, a+first, b+last, a-first, b+last, b-last]:
		_lines.surface_add_vertex(vertex)
