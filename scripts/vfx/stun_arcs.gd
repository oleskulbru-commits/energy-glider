extends MultiMeshInstance3D

## Two broken bands crawl along the actual hitbox while the enemy is stunned.
const SEGMENTS := 10
const MAX_ACTIVE := 24
const GROUP := &"tesla_stun_arcs"

static var _segment := _make_segment()
var _enemy: SwarmPill
var _angle := 0.0
var _refresh := 0.0


static func attach(enemy: SwarmPill) -> void:
	if not enemy.is_inside_tree() or not enemy.is_stunned() or enemy.is_queued_for_deletion():
		return
	if enemy.is_in_group(&"boss") or enemy.is_in_group(&"sun_eater_finger"):
		return
	if enemy.has_node("TeslaStun") or enemy.get_tree().get_node_count_in_group(GROUP) >= MAX_ACTIVE:
		return
	var arcs := new()
	arcs.name = "TeslaStun"
	enemy.add_child(arcs)


static func _make_segment() -> BoxMesh:
	var rod := BoxMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.4, 1.13, 2.6)
	rod.material = mat
	return rod


func _ready() -> void:
	add_to_group(GROUP)
	_enemy = get_parent() as SwarmPill
	_angle = float(_enemy.get_instance_id() % 64) * (TAU / 64.0)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _segment
	multimesh.instance_count = SEGMENTS * 2
	_process(0.0)


func _process(delta: float) -> void:
	if not _enemy.is_stunned() or not _enemy.is_alive():
		queue_free()
		return
	_refresh -= delta
	if _refresh > 0.0:
		return
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	_refresh = 0.12 if reduced else 0.065
	_angle += 0.41
	var center := _enemy.hit_center()
	var radius := _enemy.aim_bounds_radius()
	# The crawler's collision sphere sits below its carapace, between its feet.
	var crawler := _enemy.is_in_group(&"swarm_crawler") or _enemy.is_in_group(&"charger_pill")
	var width := clampf(radius * 0.034, 0.024, 0.065)
	var count := 0
	for band in (1 if reduced else 2):
		var prev := Vector3.ZERO
		for i in SEGMENTS + 1:
			var angle := _angle + PI * band + 0.23 * i
			var y := 0.44 * sin(angle * 2.0) + 0.31 * sin(i * 8.3 + _angle * 13.0)
			var dir := Vector3(cos(angle), y, sin(angle)).normalized()
			var surface: Vector3
			if crawler:
				surface = center + (Vector3.UP * 1.3 + dir * 2.05) * radius
			else:
				surface = _enemy.closest_aim_point(center + dir * (radius + 0.5))
			var lift := 0.105 + 0.055 * sin(17.0 * angle)
			var point := to_local(surface + dir * lift)
			var edge := point - prev
			if i > 0 and not edge.is_zero_approx():
				var pose := Basis(Quaternion(Vector3.UP, edge.normalized()))
				pose = pose.scaled_local(Vector3(width, edge.length() + width, width))
				multimesh.set_instance_transform(count, Transform3D(pose, prev.lerp(point, 0.5)))
				count += 1
			prev = point
	multimesh.visible_instance_count = count
