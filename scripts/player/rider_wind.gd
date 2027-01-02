extends RefCounted

## Secondary motion shared by the game and title. All offsets are world-space
## metres so the hair lags the head even when Eve looks away from the mast.
const SHADER := preload("res://shaders/rider_wind.gdshader")
const HEAD_SHADER := preload("res://shaders/menu_head.gdshader")
const JACKET := preload("res://assets/materials/rider_wind/body.res")
const HAIR := preload("res://assets/materials/rider_wind/head.res")
const WISPS := preload("res://resources/meshes/glider_skin/menu_wisps.res")
const WISP_SHADER := preload("res://shaders/rider_wisps.gdshader")

var jacket: ShaderMaterial
var hair: ShaderMaterial
var _strands := ShaderMaterial.new()
var _head: BoneAttachment3D
var _back := Vector3.ZERO
var _bun := Vector3.ZERO
var _bun_velocity := Vector3.ZERO
var _flow := Vector3.ZERO
var _lift := 0.0
var _lift_speed := 0.0
var _flutter := 0.0
var _time := 0.0
var _phase := 0.0


func _init(hero: Skeleton3D, coat: ShaderMaterial, hair_mat: ShaderMaterial) -> void:
	jacket = coat
	hair = hair_mat
	jacket.set_shader_parameter(&"wind_mask", JACKET)
	hair.set_shader_parameter(&"wind_mask", HAIR)
	_head = hero.get_node("mixamorig_Head")
	var skin := (hero.get_node("Head") as MeshInstance3D).skin
	var wisps := MeshInstance3D.new()
	wisps.name = "LooseHair"
	wisps.mesh = WISPS
	wisps.extra_cull_margin = 0.14
	wisps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_strands.shader = WISP_SHADER
	wisps.material_override = _strands
	# The bind pose includes the offset from the board to the head.
	for i in skin.get_bind_count():
		if skin.get_bind_name(i) == _head.bone_name:
			wisps.transform = skin.get_bind_pose(i)
			break
	_head.add_child(wisps)


func reset() -> void:
	_back = Vector3.ZERO
	_bun = Vector3.ZERO
	_bun_velocity = Vector3.ZERO
	_lift = 0.0
	_lift_speed = 0.0
	_flow = Vector3.ZERO
	_flutter = 0.0
	_publish()


func land(speed: float) -> void:
	var impact := smoothstep(3.0, 14.0, speed)
	_bun_velocity.y = maxf(-0.55, _bun_velocity.y - 0.50 * impact)
	_lift_speed = maxf(-0.72, _lift_speed - 0.68 * impact)


func advance(delta: float, wind: Vector3, velocity := Vector3.ZERO, yaw_speed := 0.0,
		airborne := false, boost := false) -> void:
	# Ignore load stalls and subdivide the two springs on slow frames.
	var dt := clampf(delta, 0.0, 0.1)
	if dt <= 0.0:
		return
	_time += dt
	var gust := 1.0 + 0.19 * sin(_time * 1.74) + 0.12 * sin(_time * 3.27 + 1.3)
	var eddy := wind.cross(Vector3.UP) * (0.16 * sin(2.35 * _time + 0.2))
	var air := wind * gust + eddy - velocity
	var pressure := 1.0 - exp(-air.length() / 23.0)
	var target := air.normalized() * pressure
	# Fabric and hair drift to the outside of a carve.
	var turn := velocity.cross(Vector3.UP) * yaw_speed
	target += (turn * 0.007).limit_length(0.46)
	_flow = _flow.lerp(target.limit_length(1.0), 1.0 - exp(-dt * 8.0))
	var strength := pressure * (1.18 if airborne else 1.0)
	_flutter = lerpf(_flutter, strength, 1.0 - exp(-dt * 10.0))
	_phase += dt * (5.6 + 20.0 * _flutter + (5.0 if boost else 0.0))
	var lift := (0.014 if boost else 0.006) + (0.018 if airborne else 0.0)
	var back := -_head.global_basis.z.normalized()
	if _back != Vector3.ZERO:
		# Cancel a fraction of the bun's movement as the animated head turns.
		_bun -= ((back - _back) * 0.043).limit_length(0.012)
	_back = back
	var rest := target * 0.015 + Vector3.UP * (lift + 0.005 * sin(_phase)) * strength
	var steps := ceili(dt * 120.0)
	var h := dt / steps
	for i in steps:
		_bun_velocity += ((rest - _bun) * 420.0 - _bun_velocity * 21.0) * h
		_bun = (_bun + _bun_velocity * h).limit_length(0.026)
		_lift_speed += ((lift * strength - _lift) * 240.0 - _lift_speed * 15.0) * h
		_lift = clampf(_lift + h * _lift_speed, -0.03, 0.038)
	_publish()


func get_airflow() -> Vector3:
	return _flow


func _publish() -> void:
	for mat: ShaderMaterial in [jacket, hair, _strands]:
		mat.set_shader_parameter(&"airflow", _flow)
		mat.set_shader_parameter(&"flutter", _flutter)
		mat.set_shader_parameter(&"phase", _phase)
	jacket.set_shader_parameter(&"lift", _lift)
	hair.set_shader_parameter(&"bun_offset", _bun)
	_strands.set_shader_parameter(&"bun_offset", _bun)
