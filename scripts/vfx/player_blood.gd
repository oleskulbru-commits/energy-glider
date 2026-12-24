extends MultiMeshInstance3D

## One reusable spray per rider. Light hits draw a subset of the same drops.
const RunRandom := preload("res://scripts/game/run_random.gd")
const SKELETON := ^"Visual/GliderSkin/Model/GliderRoot/Hero_Rig/Skeleton3D"
const LIGHT_DROPS := 10
const HEAVY_DROPS := 26
const REHIT_SEC := 0.10

var _glider: GliderPlayer
var _skeleton: Skeleton3D
var _torso := -1
var _origin := Vector3.ZERO
var _velocity := Vector3.ZERO
var _age := 0.0
var _heavy := false


func _init(glider: GliderPlayer) -> void:
	_glider = glider
	_skeleton = glider.get_node_or_null(SKELETON) as Skeleton3D
	if _skeleton:
		_torso = _skeleton.find_bone("mixamorig_Spine1")


func _ready() -> void:
	hide()
	set_physics_process(false)
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var material := ShaderMaterial.new()
	material.shader = CrawlerGoo.LIQUID
	material.set_shader_parameter(&"liquid_dark", Vector3(0.12, 0.001, 0.003))
	material.set_shader_parameter(&"liquid_light", Vector3(0.46, 0.003, 0.005))
	material.set_shader_parameter(&"liquid_rim", Vector3(0.68, 0.012, 0.014))
	material.set_shader_parameter(&"liquid_backlight", Vector3(0.06, 0.001, 0.002))
	var drop := QuadMesh.new()
	drop.material = material
	multimesh = _make_spray(drop)
	set_instance_shader_parameter(&"height", 0.0)
	set_instance_shader_parameter(&"hit_only", true)


static func _make_spray(drop: QuadMesh) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = drop
	batch.instance_count = HEAVY_DROPS
	batch.custom_aabb = AABB(Vector3(-3, -2, -2), Vector3(6, 5, 4))
	# A few heavier drops stay close while small flecks travel farther.
	var rng := RandomNumberGenerator.new()
	rng.seed = 237
	for i in HEAVY_DROPS:
		var speed := rng.randf_range(0.25, 1.0)
		var side := -1.0 if i % 2 == 0 else 1.0
		var v := Vector3(side * 6.4 * speed, rng.randf_range(-0.9, 5.3), rng.randf_range(-2.5, 0.5))
		var radius := lerpf(0.070, 0.019, speed) * rng.randf_range(0.7, 1.25)
		batch.set_instance_transform(i, Transform3D.IDENTITY)
		batch.set_instance_custom_data(i, Color(v.x, v.y, v.z, radius))
	return batch


func splash(heavy: bool) -> void:
	# Swarm contacts can arrive together. Let a heavy hit interrupt a light one.
	if visible and _age < REHIT_SEC and (_heavy or not heavy):
		return
	_heavy = heavy
	_age = 0.0
	_velocity = _glider.linear_velocity
	if _torso >= 0 and is_instance_valid(_skeleton):
		_origin = _skeleton.to_global(_skeleton.get_bone_global_pose(_torso).origin)
	else:
		_origin = _glider.to_global(Vector3(0.0, 1.3, 0.0))

	# Damage has no contact normal. Open the fan across the rider's silhouette.
	var camera := get_viewport().get_camera_3d()
	var outward := (camera.global_position - _origin).slide(Vector3.UP) if camera else Vector3.ZERO
	if outward.is_zero_approx():
		outward = Vector3.FORWARD
	var phase := RunRandom.effects.randf()
	var fan := Basis.looking_at(outward).rotated(Vector3.UP, phase - 0.5)
	var size := 0.78 if heavy else 0.58
	_origin -= fan.z * 0.12
	global_transform = Transform3D(fan.scaled(Vector3.ONE * size), _origin)
	multimesh.visible_instance_count = HEAVY_DROPS if heavy else LIGHT_DROPS
	set_instance_shader_parameter(&"twist", phase)
	set_instance_shader_parameter(&"seconds", 0.0)
	show()
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	_age += delta
	if _age >= CrawlerGoo.HIT_SEC:
		hide()
		set_physics_process(false)
		return
	# Inherit momentum at impact, then fall behind the board as the spray slows.
	# The liquid shader handles gravity and the breakup of each jet.
	global_position = _origin + _velocity * _age * (1.0 - 0.9 * _age)
	set_instance_shader_parameter(&"seconds", _age)
