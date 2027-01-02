extends Node

## Sand persists until a tower rest. The folded sail receives less exposure.
## The rider and deployed sail share the same apparent wind.
const SKIN := preload("res://shaders/glider_sand.gdshader")
const FRAME := preload("res://shaders/glider_frame.gdshader")
const MAST := preload("res://shaders/glider_mast.gdshader")
const SLEEVE := preload("res://assets/materials/glider_skin/sleeve.res")
const RiderWind := preload("res://scripts/player/rider_wind.gd")
const SailWind := preload("res://scripts/player/sail_wind.gd")
const PANEL := preload("res://shaders/glider_sail_sand.gdshader")
const GROUND := preload("res://assets/materials/sand.tres")
const BODY_MASK := preload("res://assets/materials/glider_sand/body.res")
const HEAD_MASK := preload("res://assets/materials/glider_sand/head.res")
const GOGGLES_MASK := preload("res://assets/materials/glider_sand/goggles.res")
const BOARD_MASK := preload("res://assets/materials/glider_sand/gliderboard.res")
const MAST_MASK := preload("res://assets/materials/glider_sand/mastbase.res")
const PANEL_MASK := preload("res://assets/materials/glider_sand/solar_panel.res")
const HULL_DAMAGE := preload("res://assets/materials/glider_damage/gliderboard.res")
const SUIT_STAINS := preload("res://assets/materials/glider_damage/body.res")
const SAIL_TEARS := preload("res://assets/materials/glider_damage/solar_panel.res")
const SAMPLE_SEC := 0.25

## Time to full buildup skimming the dunes at normal cruise speed in still air.
@export_range(1.0, 60.0, 0.5) var cruise_minutes := 12.0

@onready var _glider := get_parent() as GliderPlayer
@onready var _deploy: SailAnimController = $"../Visual/GliderSkin/SailAnimController"
var _wind: WindField
var _motion: RiderWind
var _sail_motion: SailWind
var _gear: Array[ShaderMaterial] = []
var _sail: Array[ShaderMaterial] = []
var _damage_surfaces: Array[ShaderMaterial] = []
var _bounce_surfaces: Array[ShaderMaterial] = []
var _bounce := Vector4.ZERO
var _elapsed := 0.0
var _exposure := 0.0
var _sail_exposure := 0.0


func _ready() -> void:
	var model := _glider.get_node("Visual/GliderSkin/Model/GliderRoot")
	var hero := model.get_node("Hero_Rig/Skeleton3D")
	var hull := finish_board(model.get_node("GliderBoard"))
	_motion = dress_rider(hero)
	_gear.append_array([hull, _motion.jacket, _motion.hair])
	var goggles := hero.get_node("mixamorig_Head/Goggles") as MeshInstance3D
	_gear.append(finish_goggles(goggles))
	# The mirrored lenses have their own optical shader.
	_bounce_surfaces.append_array(_gear)
	var lenses := goggles.get_node("Lenses") as MeshInstance3D
	var glass := lenses.get_active_material(0) as ShaderMaterial
	_bind_dust(glass)
	_gear.append(glass)

	var mast := model.get_node("SailPivot/MastBase") as MeshInstance3D
	_sail.append(finish_mast(mast))
	_sail_motion = rig_sail(mast)
	_sail.append(_sail_motion.material)
	_bounce_surfaces.append_array(_sail)
	_damage_surfaces = [hull, _motion.jacket, _sail_motion.material]
	_glider.landed.connect(_on_landed)
	_glider.run_ended.connect(reset_wind)


## The title also uses the riding skin, with its own wind and no sand buildup.
static func finish_board(board: MeshInstance3D) -> ShaderMaterial:
	return _apply(board, SKIN, BOARD_MASK, 0.91, HULL_DAMAGE)


static func finish_goggles(goggles: MeshInstance3D) -> ShaderMaterial:
	return _apply(goggles, FRAME, GOGGLES_MASK, 0.29)


static func finish_mast(mast: MeshInstance3D) -> ShaderMaterial:
	var frame := _apply(mast, MAST, MAST_MASK, 0.85)
	frame.set_shader_parameter(&"surface_finish", Vector2(0.48, 0.425))
	for mesh: MeshInstance3D in mast.find_children("*", "MeshInstance3D", true, false):
		# The battens and joints all use the same atlas as the mast.
		if mesh.get_active_material(0).resource_name == "Mast_mat":
			mesh.set_surface_override_material(0, frame)
	return frame


static func dress_rider(hero: Skeleton3D) -> RiderWind:
	var jacket := _apply(hero.get_node("Body"), RiderWind.SHADER, BODY_MASK, 0.94, SUIT_STAINS)
	jacket.set_shader_parameter(&"fabric", true)
	jacket.set_shader_parameter(&"sleeve_ink", SLEEVE)
	var hair := _apply(hero.get_node("Head"), RiderWind.HEAD_SHADER, HEAD_MASK, 0.36)
	return RiderWind.new(hero, jacket, hair)


static func rig_sail(mast: MeshInstance3D) -> SailWind:
	var panel := mast.get_node("SailDeployRig/Skeleton3D/Solar Panel") as MeshInstance3D
	return SailWind.new(panel, _apply(panel, PANEL, PANEL_MASK, 0.94, SAIL_TEARS))


static func _bind_dust(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter(&"sand_texture", GROUND.albedo_texture)
	mat.set_shader_parameter(&"sand_tint", SandMaterial.dune_tint(GROUND))


static func _apply(mesh: MeshInstance3D, shader: Shader, mask: Texture2D, limit: float,
		damage_mask: Texture2D = null) -> ShaderMaterial:
	var source := mesh.get_active_material(0) as StandardMaterial3D
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter(&"base_map", source.albedo_texture)
	mat.set_shader_parameter(&"orm_map", source.roughness_texture)
	mat.set_shader_parameter(&"normal_map", source.normal_texture)
	if shader != FRAME:
		mat.set_shader_parameter(&"surface_finish", Vector2(source.normal_scale, source.metallic_specular))
	mat.set_shader_parameter(&"sand_mask", mask)
	# The occlusion bake is supersampled. Pick the mip on the skin's pixel grid.
	var ratio := float(mask.get_width()) / source.albedo_texture.get_width()
	# The face stores extra boundary coverage to keep hair off the skin.
	ratio *= float(source.get_meta(&"coverage_samples", 1))
	mat.set_shader_parameter(&"sand_mask_lod", maxf(0.0, roundf(log(ratio) / log(2.0))))
	_bind_dust(mat)
	mat.set_shader_parameter(&"coat_limit", limit)
	if damage_mask != null:
		mat.set_shader_parameter(&"damage_mask", damage_mask)
	if mat.shader == PANEL:
		var scale := source.uv1_scale
		var offset := source.uv1_offset
		mat.set_shader_parameter(&"panel_uv", Vector4(scale.x, scale.y, offset.x, offset.y))
		mat.set_shader_parameter(&"panel_alpha", source.albedo_color.a)
	mesh.set_surface_override_material(0, mat)
	return mat


## Damage and sand share a pass, but repairs and tower cleaning are independent.
func set_damage_fraction(fraction: float) -> void:
	for mat in _damage_surfaces:
		mat.set_shader_parameter(&"damage", fraction)


## Illumination follows the moving body even when sand buildup has stopped.
func update_bounce(teleported := false) -> void:
	var terrain := _glider.get_terrain_manager()
	var light := Vector4.ZERO
	if terrain:
		light = terrain.sample_rider_bounce(_glider.global_position, _glider.get_bounce_clearance(teleported))
	if light == _bounce:
		return
	_bounce = light
	for mat in _bounce_surfaces:
		mat.set_shader_parameter(&"sandstone_bounce", light)


func _physics_process(delta: float) -> void:
	update_bounce()
	if _glider.is_run_ended() or not _glider.is_piloted():
		_sail_motion.reset()
		return
	if not is_instance_valid(_wind):
		_wind = get_tree().get_first_node_in_group(&"wind_field") as WindField
	var wind := _wind.get_wind_at(_glider.global_position) if _wind else Vector3.ZERO
	_motion.advance(delta, wind, _glider.velocity, _glider.get_yaw_velocity(),
			not _glider.is_grounded(), _glider.is_boost_active())
	_sail_motion.advance(delta, _motion.get_airflow(), _deploy.get_extension())
	if _sail_exposure >= 1.0:
		return
	_elapsed += delta
	if _elapsed < SAMPLE_SEC:
		return
	var rate := exposure_rate(_glider.velocity, wind, _glider.get_smoothed_clearance())
	_deposit(_elapsed * rate)
	_elapsed = 0.0


static func exposure_rate(velocity: Vector3, wind: Vector3, height: float) -> float:
	var cruise := GliderPhysics.FLAT_MAX_SPEED
	var speed := minf(MathUtil.horizontal_speed(velocity) / cruise, 1.65)
	var airflow := minf(MathUtil.horizontal_speed(velocity - wind) / cruise, 1.65)
	var low := 1.0 - smoothstep(GliderPhysics.HOVER_ZONE, 6.0, height)
	# Suspended fines reach the rider even above the layer kicked up by the deck.
	return 0.025 + 0.10 * airflow + low * (0.05 + 0.70 * speed + 0.125 * airflow)


func _on_landed(approach_speed: float) -> void:
	if _glider.is_piloted() and not _glider.is_run_ended():
		_motion.land(approach_speed)
		_deposit(5.0 * smoothstep(3.0, 13.0, approach_speed))


func reset_wind() -> void:
	if _motion:
		_motion.reset()
	if _sail_motion:
		_sail_motion.reset()


func _deposit(cruise_seconds: float) -> void:
	var dose := cruise_seconds / (60.0 * cruise_minutes)
	_exposure = minf(_exposure + dose, 1.0)
	_sail_exposure = minf(_sail_exposure + dose * (1.0 if _glider.is_sail_deployed() else 0.25), 1.0)
	_update_materials()


func clear() -> void:
	_elapsed = 0.0
	_exposure = 0.0
	_sail_exposure = 0.0
	_update_materials()


func _update_materials() -> void:
	for mat in _gear:
		mat.set_shader_parameter(&"exposure", _exposure)
	for mat in _sail:
		mat.set_shader_parameter(&"exposure", _sail_exposure)
