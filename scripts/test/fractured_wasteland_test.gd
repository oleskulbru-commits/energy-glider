extends "res://scripts/test/badlands_test.gd"

## F6 comparison course. Inherit the rig, tower layout and checkpoint controls.
const WastelandGlider := preload("res://scripts/test/fractured_wasteland_glider.gd")
const Wasteland := preload("res://scripts/test/fractured_wasteland_terrain.gd")

var _dust: StandardMaterial3D
var _sand_color: Color
var _death_view: Transform3D

@onready var _fall: ColorRect = $HUD/Fall


func _ready() -> void:
	super._ready()
	process_physics_priority = 1 # Frame the drop after the normal chase camera.
	HUD.lettering($HUD/Fall/Message/Title, 52, HUD.GOLD)
	HUD.lettering($HUD/Fall/Message/Retry, 26, HUD.WHITE)
	# Make the third chase distance a high view of the plate field.
	var camera := rig.get_follow_camera()
	camera.distance_presets = [3.8, 6.0, 32.0]
	camera.max_zoom_distance = 32.0
	camera.zoom_wheel_step = 1.5
	camera.default_pitch_deg = 19.0
	camera.reset_follow_state()
	# Only change the emitter on this rig. The same quad is used in the campaign.
	var stream: GPUParticles3D = glider.get_node("HoverDust/Stream")
	var quad := stream.draw_pass_1.duplicate() as QuadMesh
	_dust = quad.material.duplicate() as StandardMaterial3D
	_sand_color = _dust.albedo_color
	quad.material = _dust
	stream.draw_pass_1 = quad


func _physics_process(_delta: float) -> void:
	var depth := (glider as WastelandGlider).fall_depth
	info.modulate.a = 1.0 - smoothstep(0.5, 3.0, depth)
	if depth <= 0.0 or loading.visible:
		return
	var camera := rig.get_follow_camera()
	if _fall.visible:
		camera.global_transform = _death_view
		return
	# Rise above the rim and look down the shaft as the player drops.
	# Keeping the lens above the opening prevents clipping through the wall.
	var p := glider.global_position
	var back := -camera.get_forward_flat()
	var weight := smoothstep(0.0, 4.0, depth)
	var overhead := p + Vector3.UP * (depth + 6.0) + back * 0.45
	camera.global_position = camera.global_position.lerp(overhead, weight)
	camera.look_at(p + Vector3.UP * lerpf(2.3, 0.0, weight), Vector3.UP)
	if glider.is_run_ended():
		_death_view = camera.global_transform
		_fall.modulate.a = 0.0
		_fall.show()


func _jump_to(point: Vector3) -> void:
	_fall.hide()
	super._jump_to((terrain as Wasteland).safe_checkpoint(point))


func _process(delta: float) -> void:
	if _fall.visible:
		_fall.modulate.a = minf(1.0, _fall.modulate.a + delta * 2.0)
		return
	if loading.visible:
		if not terrain.course_ready():
			return
		for tower in towers:
			tower.snap_to_terrain()
		rig.snap_camera_now()
		glider.freeze = false
		loading.hide()
	var point := glider.global_position
	var blend := terrain.region_at(point)
	if absf(_last_blend - blend) > 0.001:
		_last_blend = blend
		_dust.albedo_color = Color(_sand_color, lerpf(_sand_color.a, 0.5, blend))
		environment.fog_light_color = clear_haze.lerp(Color("a67864"), blend)
		environment.fog_density = lerpf(0.00085, 0.00105, blend)
		var horizon := clear_horizon.lerp(Color("e5b799"), 0.38 * blend)
		sky.set_shader_parameter("horizon_color", horizon)
		var haze := environment.fog_light_color.lerp(horizon, environment.fog_aerial_perspective)
		(terrain as Wasteland).set_haze(haze, environment.fog_density)
	var region := "DUNES"
	if blend > 0.93:
		region = "FRACTURED WASTELAND"
	elif blend > 0.07:
		region = "CRACKED DUNES"
	var target := "Route complete"
	for tower in towers:
		var west := point.x - tower.position.x
		if west >= 0.0:
			target = "Tower %d    %d m" % [tower.tower_index, ceili(west)]
			break
	title.text = "%s    /    %s    /    %d m/s" % [region, target, roundi(glider.get_horizontal_speed())]
