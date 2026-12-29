extends MeshInstance3D

## The ridges flank the route. Each bank has a distant divide, a broken
## escarpment and lower spurs. The low saddle along X keeps towers in view.
const RockMesh := preload("res://scripts/test/badlands_rock_mesh.gd")
const Plan := preload("res://scripts/test/procedural_fractured_plan.gd")
# Allow for the chase camera beyond the 3550 m fade in fractured_range.
const VIEW_MARGIN_M := 3600.0

var stone := ShaderMaterial.new()
var _sky_color := Color.BLACK
var _haze := Color.TRANSPARENT
var _sun := Vector4.ZERO
var _view_span: Vector2


class Skyline extends RockMesh:
	# Distance from the divide, fraction of the local relief and exposure.
	# Hard lips project over recesses. Where a bed erodes away it runs
	# straight into the slope, leaving a broken ledge rather than a ring.
	const PROFILE := [
		Vector3(-1.00, -0.16, 1.00), Vector3(-0.73, 0.14, 0.91),
		Vector3(-0.56, 0.29, 0.82), Vector3(-0.49, 0.34, 0.51),
		Vector3(-0.48, 0.43, 0.86), Vector3(-0.45, 0.45, 1.11),
		Vector3(-0.34, 0.50, 0.74), Vector3(-0.28, 0.57, 0.47),
		Vector3(-0.27, 0.66, 0.76), Vector3(-0.28, 0.70, 1.14),
		Vector3(-0.19, 0.73, 0.94), Vector3(-0.12, 0.82, 0.48),
		Vector3(-0.10, 0.90, 0.76), Vector3(-0.12, 0.95, 1.03),
		Vector3(-0.07, 0.99, 1.13), Vector3(0.06, 1.00, 1.08),
		Vector3(0.22, 0.81, 0.92), Vector3(0.53, 0.38, 0.83),
		Vector3(1.00, -0.16, 1.00),
	]
	var _erosion := FastNoiseLite.new()
	var _normals := PackedVector3Array()

	func _init(id: int) -> void:
		super(id)
		_erosion.seed = id
		_erosion.frequency = 0.01
		_erosion.fractal_octaves = 3

	func bank(side: float) -> void:
		# The hazy divide is broad and worn down. Stagger the harder cliffs
		# and their detached spurs in front of it, leaving gaps to see through.
		_ridge(Vector2(-500, side * _rng.randf_range(2070, 2380)), side,
				_rng.randf_range(3900, 4900), 485, _rng.randf_range(310, 440), 158, 0.25)
		var high := _rng.randi_range(0, 2)
		for i in 3:
			var x := -1950.0 + 1360.0 * i + _rng.randf_range(-225, 225)
			var at := Vector2(x, side * _rng.randf_range(1150, 1390))
			var rise := _rng.randf_range(206, 281) + (100.0 if high == i else 0.0)
			_ridge(at, side, _rng.randf_range(1220, 1730), 337, rise, 152, _rng.randf_range(0.56, 1.0))
			var shoulder := _rng.randf_range(230, 530) * (-1 if _rng.randf() < 0.5 else 1)
			at += Vector2(shoulder, -side * _rng.randf_range(210, 286))
			_ridge(at, side, _rng.randf_range(710, 1130), 184,
					rise * _rng.randf_range(0.44, 0.76), 86, _rng.randf_range(0.28, 0.85))

	func _ridge(at: Vector2, side: float, length_m: float, depth: float, rise: float,
			steps: int, hardness: float) -> void:
		var along := Vector2(side, 0).rotated(_rng.randf_range(-0.16, 0.16))
		var across := Vector2(-along.y, along.x)
		var summit := _rng.randf_range(0.30, 0.70)
		var phase := _rng.randf_range(0.0, TAU)
		var dip := _rng.randf_range(-0.16, 0.16)
		var start := _points.size()
		# Broader valleys on the far divide keep the distant skyline quiet.
		var erosion_scale := minf(1.0, 1660.0 / length_m)
		for i in steps + 1:
			var u := float(i) / steps
			var t := (u - 0.5) * length_m
			var edge := smoothstep(0.0, 0.13, minf(u, 1.0 - u))
			var x := at.x + side * t * erosion_scale
			var fold := sin(t * 0.008 + phase) + 0.37 * sin(t * 0.021 - phase)
			var spur := _erosion.get_noise_2d(x * 0.38, at.y)
			var joint := _erosion.get_noise_2d(x * 1.22, at.y + 380.0)
			var split := _erosion.get_noise_2d(x * 3.1, at.y)
			var wash := smoothstep(0.02, 0.62, 0.64 * spur + 0.74 * joint + 0.19 * split)
			# Broken caprock survives in runs on top of a softer, uneven ridge.
			# Cut through several beds together where a deep wash reaches the crest.
			var fall := absf(u - summit) / (summit if u < summit else 1.0 - summit)
			var mass := 1.06 - 0.93 * pow(fall, 1.0 + hardness) + 0.09 * fold - 0.29 * spur
			var crown := minf(mass - 0.04 * joint, 0.99 + 0.024 * fold) - 0.078 * wash
			var step := crown * 6.0
			var shelf := floorf(step) + smoothstep(0.26, 0.71, step - floorf(step))
			crown = lerpf(crown, shelf / 6.0, 0.81 * hardness) + dip * (u - summit)
			var height := rise * edge * maxf(0.03, crown - 0.026 * split)
			var center := at + along * t + across * (depth * (0.15 * fold + 0.28 * spur))
			var fan := _erosion.get_noise_2d(x * 0.63, at.y - 630.0)
			var bed_strength := clampf(hardness + 0.57 * fan - 0.36 * wash, 0.0, 1.0)
			for bed: Vector3 in PROFILE:
				var h := bed.y
				var foot := 1.0 - smoothstep(0.12, 0.82, h)
				var wear := _erosion.get_noise_2d(x * 2.2 + 28.0 * h, at.y + 340.0 * h)
				var groove := (0.16 * wash + 0.13 * joint + 0.065 * split) * (1.0 - 0.57 * foot)
				var setback := bed.x + groove + 0.21 * foot * fan + 0.054 * wear
				if bed.x < 0.0:
					var slope := -0.06 - 0.71 * (1.0 - h) * (1.0 - h)
					setback += (slope - bed.x) * (1.0 - bed_strength) * smoothstep(0.04, 0.40, h)
				var p := center + across * (depth * setback)
				var tilt := (0.33 * fan - 0.22 * spur) * h * (1.0 - h)
				var elevation := height * (h + tilt + 0.016 * wear) - 14.0
				var tone := lerpf(0.9, bed.z, bed_strength) * (1.0 - 0.58 * wash - 0.18 * joint)
				_points.append(Vector3(p.x, elevation, p.y))
				_tones.append(Vector2(tone, h))
		_connect_ridge(start, steps)

	# The grid already identifies each vertex's neighbours. Derive a normal
	# directly from the two tangents instead of welding thousands of triangles.
	func _connect_ridge(start: int, steps: int) -> void:
		var row := PROFILE.size()
		var out := _indices.size()
		_indices.resize(out + steps * (row - 1) * 6)
		for i in steps + 1:
			for j in row:
				var a := start + i * row + j
				var width := _points[a + row if i < steps else a] - _points[a - row if i > 0 else a]
				var slope := _points[a + 1 if j + 1 < row else a] - _points[a - 1 if j > 0 else a]
				_normals.append(slope.cross(width).normalized())
				if i < steps and j + 1 < row:
					_indices[out] = a
					_indices[out + 1] = a + row
					_indices[out + 2] = a + row + 1
					_indices[out + 3] = a
					_indices[out + 4] = a + row + 1
					_indices[out + 5] = a + 1
					out += 6

	func prepare_surface(_error_m: float) -> void:
		_surface.resize(Mesh.ARRAY_MAX)
		_surface[Mesh.ARRAY_VERTEX] = _points
		_surface[Mesh.ARRAY_NORMAL] = _normals
		_surface[Mesh.ARRAY_TEX_UV] = _tones
		_surface[Mesh.ARRAY_INDEX] = _indices


## Build the two banks and their normals without accessing the renderer.
static func prepare_skyline(world_seed: int) -> Skyline:
	var model := Skyline.new(world_seed)
	model.bank(1.0)
	model.bank(-1.0)
	model.prepare_surface(0.0)
	return model


func _init(world_seed: int, weathering: Texture2D, prepared: Skyline = null) -> void:
	name = "FaultHorizon"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var model := prepared if prepared else prepare_skyline(world_seed)
	stone.shader = preload("res://shaders/test/fractured_horizon.gdshader")
	stone.set_shader_parameter("weathering", weathering)
	mesh = model.upload(stone)
	var bounds := mesh.get_aabb()
	_view_span = Vector2(bounds.position.x - VIEW_MARGIN_M, bounds.end.x + VIEW_MARGIN_M)


func in_view(track_x: float) -> bool:
	var offset := track_x - position.x
	return offset >= _view_span.x and offset <= _view_span.y


func sync_sky(dunes: TerrainManager.DistantDunes) -> void:
	if _sky_color != dunes._horizon_color:
		_sky_color = dunes._horizon_color
		stone.set_shader_parameter(&"horizon_color", _sky_color)
	if _haze != dunes._horizon_haze:
		_haze = dunes._horizon_haze
		stone.set_shader_parameter(&"horizon_haze", _haze)
	if _sun != dunes._dust_sun:
		_sun = dunes._dust_sun
		stone.set_shader_parameter(&"dust_sun", _sun)


func follow(track: Vector3) -> void:
	# Keep the ranges in world space from spawn through the final tower.
	# Beyond the course, only follow excess horizontal travel so the
	# visual-only peaks stay out of reach on the endless dunes.
	var dx := track.x + Plan.CENTER
	position = Vector3(track.x - clampf(dx, -Plan.CENTER, Plan.CENTER), 0.0,
		track.z - clampf(track.z, -300.0, 300.0))
	visible = true
