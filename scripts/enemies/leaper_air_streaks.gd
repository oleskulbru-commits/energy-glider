class_name LeaperAirStreaks
extends MeshInstance3D

## Short world-space ribbons shed by the carapace and both claws during a leap.

const ANCHORS := [&"spine.009", &"hand.L", &"hand.R"]
const LIFETIME_SEC := 0.16


class Sample:
	var age := 0.0
	var points := PackedVector3Array()


var _bones := PackedInt32Array()
var _history: Array[Sample] = []
var _ribbons := ImmediateMesh.new()
var _was_flying := false

@onready var _host := get_node_or_null("../..") as LeaperPill
@onready var _anim := get_node("../LeaperAnimController") as LeaperAnimController
@onready var _skeleton := get_node("../Model/Leaper_Rig/Skeleton3D") as Skeleton3D


func _ready() -> void:
	mesh = _ribbons
	set_process(false)
	hide()
	for anchor in ANCHORS:
		var bone := _skeleton.find_bone(anchor)
		if bone < 0:
			push_warning("Missing leaper trail anchor: %s" % anchor)
			set_physics_process(false)
			return
		_bones.append(bone)


func _physics_process(delta: float) -> void:
	if _host == null or delta <= 0.0:
		return
	var flying := _host.leap_state == LeaperPill.LeapState.LEAP and _anim.is_air_streak_active()
	if not flying and _history.is_empty():
		return

	if flying and not _was_flying:
		_history.clear()
	for sample in _history:
		sample.age += delta
	while not _history.is_empty() and _history.back().age >= LIFETIME_SEC:
		_history.pop_back()

	# The body reaches the impact point and enters RECOVER in the same physics tick.
	var landed := _was_flying and _host.leap_state == LeaperPill.LeapState.RECOVER
	if flying or landed:
		var sample := Sample.new()
		for bone in _bones:
			sample.points.append(_skeleton.to_global(_skeleton.get_bone_global_pose(bone).origin))
		_history.push_front(sample)
	_was_flying = flying
	# Keep every physics sample, but upload the three strips only once
	# when multiple physics steps run before the next rendered frame.
	set_process(true)


func _process(_delta: float) -> void:
	set_process(false)
	_draw_ribbons()


func _draw_ribbons() -> void:
	_ribbons.clear_surfaces()
	visible = _history.size() >= 2
	if not visible:
		return

	# At the apex of a vertical practice hop the wake collapses before reversing.
	var head := _history.front() as Sample
	var tail := _history.back() as Sample
	var strength := smoothstep(0.08, 1.6, head.points[0].distance_to(tail.points[0]))
	strength *= 1.0 - smoothstep(0.0, LIFETIME_SEC * 0.7, head.age)
	var world_to_local := global_transform.affine_inverse()
	for strand in _bones.size():
		_ribbons.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		_ribbons.surface_set_uv2(Vector2(strand, strength))
		for i in _history.size():
			var sample := _history[i]
			var newer := _history[maxi(i - 1, 0)].points[strand]
			var older := _history[mini(i + 1, _history.size() - 1)].points[strand]
			# The shader expands each pair towards the camera, perpendicular to the path.
			var tangent := world_to_local.basis * (newer - older)
			var direction := Vector3.UP if tangent.is_zero_approx() else tangent.normalized()
			_ribbons.surface_set_normal(direction)
			var center := world_to_local * sample.points[strand]
			var along := (sample.age - head.age) / (tail.age - head.age)
			_ribbons.surface_set_uv(Vector2(along, -1.0))
			_ribbons.surface_add_vertex(center)
			_ribbons.surface_set_uv(Vector2(along, 1.0))
			_ribbons.surface_add_vertex(center)
		_ribbons.surface_end()
