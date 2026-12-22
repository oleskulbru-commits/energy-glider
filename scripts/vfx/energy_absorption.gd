extends MultiMeshInstance3D

## One moving batch for the white pickup swirl and returns from Vampirism.
const MAX_RETURNS := 5
const TAIL := 9
const SWIRL := 18
const PICKUP_SEC := 0.32
const DRAIN_SEC := 0.40

var _sources: Array[Vector3] = []
var _ages: Array[float] = []
var _pickup_age := PICKUP_SEC
var _used := 0


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1.6, 1.6, 1.6)
	var shard := BoxMesh.new()
	shard.material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = shard
	multimesh.instance_count = MAX_RETURNS * TAIL + SWIRL
	clear()


func clear() -> void:
	_sources.clear()
	_ages.clear()
	_pickup_age = PICKUP_SEC
	multimesh.visible_instance_count = 0
	set_process(false)
	hide()


func collect() -> void:
	_pickup_age = 0.0
	set_process(true)


func drain(source: Vector3) -> void:
	if _ages.size() >= MAX_RETURNS or (not _ages.is_empty() and _ages.back() < 0.055):
		return
	_sources.append(source)
	_ages.append(0.0)
	set_process(true)


func _process(delta: float) -> void:
	_used = 0
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	if _pickup_age < PICKUP_SEC:
		_pickup_age += delta
		_swirl(_pickup_age / PICKUP_SEC, SWIRL / 2 if reduced else SWIRL)
	for i in range(_ages.size() - 1, -1, -1):
		_ages[i] += delta
		if _ages[i] >= DRAIN_SEC:
			_sources.remove_at(i)
			_ages.remove_at(i)
		else:
			_return_energy(to_local(_sources[i]), _ages[i] / DRAIN_SEC, 5 if reduced else TAIL)
	multimesh.visible_instance_count = _used
	visible = _used > 0
	if _pickup_age >= PICKUP_SEC and _ages.is_empty():
		set_process(false)


func _swirl(t: float, count: int) -> void:
	for i in count:
		var u := clampf(t * 1.25 - float(i % 4) * 0.075, 0.0, 1.0)
		var angle := i * 2.4 + u * 1.65
		var p := Vector3(cos(angle), sin(i * 4.1) * 0.7, sin(angle))
		var dir := Vector3(-p.z, 0.0, p.x) - p
		var radius := (1.25 + 0.35 * cos(i * 3.1)) * (1.0 - u * u)
		var width := 0.056 * sin(PI * u)
		_shard(p * radius, dir, width, width * 3.0, Color(0.8, 0.95, 1.0))


func _return_energy(source: Vector3, t: float, count: int) -> void:
	# Recompute the endpoint as the rider moves. The enemy may already be gone.
	var bend := Vector3.UP * clampf(source.length() * 0.1, 0.65, 3.5)
	bend += source.cross(Vector3.UP).normalized() * 0.7
	for i in count:
		var u := clampf(t * 1.24 - i * 0.028, 0.0, 1.0)
		var pos := source * (1.0 - u) + bend * sin(PI * u)
		var tangent := bend * (PI * cos(PI * u)) - source
		var fade := (1.0 - float(i) / count) * smoothstep(0.0, 0.07, u) * (1.0 - smoothstep(0.9, 1.0, u))
		_shard(pos, tangent, 0.09 * fade, clampf(tangent.length() * 0.032, 0.12, 0.85) * fade,
			Color(0.80, 0.003 + 0.01 * fade, 0.012))


func _shard(pos: Vector3, dir: Vector3, width: float, length: float, tint: Color) -> void:
	if width < 0.002 or dir.is_zero_approx():
		return
	var orientation := Basis(Quaternion(Vector3.UP, dir.normalized()))
	var pose := Transform3D(orientation.scaled_local(Vector3(width, length, width)), pos)
	multimesh.set_instance_transform(_used, pose)
	multimesh.set_instance_color(_used, tint)
	_used += 1
