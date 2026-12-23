extends Node

## Sand persists until a tower rest. The folded sail receives less exposure.
## Only material uniforms change during play. Meshes and textures stay shared.
const SKIN := preload("res://shaders/glider_sand.gdshader")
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
var _wind: WindField
var _gear: Array[ShaderMaterial] = []
var _sail: Array[ShaderMaterial] = []
var _damage_surfaces: Array[ShaderMaterial] = []
var _elapsed := 0.0
var _exposure := 0.0
var _sail_exposure := 0.0


func _ready() -> void:
	var model := _glider.get_node("Visual/GliderSkin/Model/GliderRoot")
	var hero := model.get_node("Hero_Rig/Skeleton3D")
	_gear.append(_apply(model.get_node("GliderBoard"), BOARD_MASK, 0.91, HULL_DAMAGE))
	_gear.append(_apply(hero.get_node("Body"), BODY_MASK, 0.94, SUIT_STAINS))
	_gear.append(_apply(hero.get_node("Head"), HEAD_MASK, 0.36))
	_gear.append(_apply(hero.get_node("mixamorig_Head/Goggles"), GOGGLES_MASK, 0.29))

	var mast := model.get_node("SailPivot/MastBase") as MeshInstance3D
	var frame := _apply(mast, MAST_MASK, 0.85)
	_sail.append(frame)
	for mesh: MeshInstance3D in mast.find_children("*", "MeshInstance3D", true, false):
		# The battens and joints all use the same atlas as the mast.
		if mesh.get_active_material(0).resource_name == "Mast_mat":
			mesh.set_surface_override_material(0, frame)
	var panel := mast.get_node("SailDeployRig/Skeleton3D/Solar Panel")
	_sail.append(_apply(panel, PANEL_MASK, 0.94, SAIL_TEARS))
	_glider.landed.connect(_on_landed)


func _apply(mesh: MeshInstance3D, mask: Texture2D, limit: float, damage_mask: Texture2D = null) -> ShaderMaterial:
	var source := mesh.get_active_material(0) as StandardMaterial3D
	var mat := ShaderMaterial.new()
	mat.shader = PANEL if mask == PANEL_MASK else SKIN
	mat.set_shader_parameter(&"base_map", source.albedo_texture)
	mat.set_shader_parameter(&"orm_map", source.roughness_texture)
	mat.set_shader_parameter(&"normal_map", source.normal_texture)
	mat.set_shader_parameter(&"sand_mask", mask)
	# The occlusion bake is supersampled. Pick the mip on the skin's pixel grid.
	var ratio := float(mask.get_width()) / source.albedo_texture.get_width()
	mat.set_shader_parameter(&"sand_mask_lod", maxf(0.0, roundf(log(ratio) / log(2.0))))
	mat.set_shader_parameter(&"sand_texture", GROUND.albedo_texture)
	mat.set_shader_parameter(&"sand_tint", GROUND.albedo_color)
	mat.set_shader_parameter(&"coat_limit", limit)
	if damage_mask != null:
		mat.set_shader_parameter(&"damage_mask", damage_mask)
		if damage_mask == SUIT_STAINS:
			mat.set_shader_parameter(&"fabric", true)
		_damage_surfaces.append(mat)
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


func _physics_process(delta: float) -> void:
	if _glider.is_run_ended() or not _glider.is_piloted() or _sail_exposure >= 1.0:
		return
	_elapsed += delta
	if _elapsed < SAMPLE_SEC:
		return
	if not is_instance_valid(_wind):
		_wind = get_tree().get_first_node_in_group(&"wind_field") as WindField
	var wind := _wind.get_wind_at(_glider.global_position) if _wind else Vector3.ZERO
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
		_deposit(5.0 * smoothstep(3.0, 13.0, approach_speed))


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
