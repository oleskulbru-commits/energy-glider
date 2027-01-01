extends MultiMeshInstance3D

## A single batch of tumbling chips. The approximate floor belongs to this
## impact, so even the bounce needs no physics objects or terrain queries.
const RunRandom := preload("res://scripts/game/run_random.gd")
const LIMIT := 16
const LIFETIME := 0.50

class Chip:
	var position: Vector3
	var velocity: Vector3
	var shape: Basis
	var axis: Vector3
	var spin: float
	var bounced: bool

var _pool: Array[Chip] = []
var _floor_y := 0.0
var _age := 0.0
var direction: Vector3
var emitting := false


func _ready() -> void:
	name = "ContactFragments"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _shard_mesh()
	multimesh.instance_count = LIMIT
	for i in LIMIT:
		_pool.append(Chip.new())
	clear()


func _shard_mesh() -> ArrayMesh:
	# Two offset tips and a broken rim keep even the thinnest metal flakes faceted.
	var rim := [Vector3(-0.51, 0.06, -0.27), Vector3(0.23, -0.12, -0.51),
			Vector3(0.48, 0.11, 0.06), Vector3(0.15, 0.02, 0.54), Vector3(-0.42, -0.08, 0.34)]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in rim.size():
		var a: Vector3 = rim[i]
		var b: Vector3 = rim[(i + 1) % rim.size()]
		for tip: Vector3 in [Vector3(-0.18, 0.48, 0.2), Vector3(0.16, -0.5, -0.03)]:
			surface.add_vertex(tip)
			surface.add_vertex(a if tip.y > 0 else b)
			surface.add_vertex(b if tip.y > 0 else a)
	surface.generate_normals()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	surface.set_material(material)
	return surface.commit()


func burst(origin: Vector3, outward: Vector3, floor_y: float, count: int,
		force: float, tint: Color, size: Vector3) -> void:
	global_position = origin
	direction = outward
	_floor_y = minf(0.0, floor_y - origin.y)
	_age = 0.0
	var rng := RunRandom.effects
	multimesh.visible_instance_count = mini(count, LIMIT)
	for i in multimesh.visible_instance_count:
		var chip := _pool[i]
		chip.bounced = false
		chip.axis = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		chip.spin = rng.randf_range(7.0, 21.0)
		chip.velocity = (outward + chip.axis * 0.68) * rng.randf_range(1.6, 4.0 + 5.0 * force)
		# Start separated so the first frame doesn't cover the pinpoint of light.
		chip.position = chip.velocity * 0.02
		chip.position.y = maxf(chip.position.y, _floor_y)
		# Vary the proportions separately, from splinters to broad, chipped plates.
		var stretch := Vector3(rng.randf_range(0.45, 1.2), rng.randf_range(0.42, 1.15), rng.randf_range(0.7, 1.55))
		chip.shape = Basis(chip.axis, rng.randf() * TAU).scaled_local(size * stretch)
		var color := tint.lerp(Color.WHITE, rng.randf_range(0.0, 0.18))
		multimesh.set_instance_color(i, color.srgb_to_linear())
		multimesh.set_instance_transform(i, Transform3D(chip.shape.scaled(Vector3.ONE * 0.25), chip.position))
	emitting = true
	set_process(true)


func _process(delta: float) -> void:
	_age += delta
	if _age >= LIFETIME:
		clear()
		return
	var size := lerpf(0.25, 1.0, smoothstep(0.0, 0.045, _age)) * (1.0 - smoothstep(0.32, LIFETIME, _age))
	for i in multimesh.visible_instance_count:
		var chip := _pool[i]
		chip.velocity.y -= 26.0 * delta
		chip.position += chip.velocity * delta
		if chip.position.y < _floor_y:
			chip.position.y = _floor_y
			chip.velocity *= Vector3(0.57, -0.32, 0.57) if not chip.bounced else Vector3.ZERO
			chip.bounced = true
			chip.spin *= 0.45
		chip.shape = chip.shape.rotated(chip.axis, chip.spin * delta)
		multimesh.set_instance_transform(i, Transform3D(chip.shape.scaled(Vector3.ONE * size), chip.position))


func clear() -> void:
	emitting = false
	multimesh.visible_instance_count = 0
	set_process(false)
