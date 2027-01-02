extends RefCounted

## A landmark is built in its owner's tile coordinates. Workers generate only
## private buffers. Node creation and binding the live ground happen at upload.
const Density := preload("res://scripts/materials/texel_density.gd")
enum { DOME, UTILITY, CANYON, SALT }
const Drifts := preload("res://scripts/test/terraforming/drifts.gd")
const Wind := preload("res://scripts/test/terraforming/remnant_wind.gd")
const GRAIN := preload("res://scripts/test/terraforming/grain.tres")
const SAND := "Windblown sand"
const MINERALS := "Mineral deposits"
const GLASS := "Glass"
const CLAY := preload("res://assets/materials/salt_flats/dry_cracked_mud_wkfjbcu_surface.res")
const Field := preload("res://scripts/test/terraforming/light_field.gd")
const LIGHT := [
	[
		preload("res://resources/meshes/terraforming/dome_0.res"),
		preload("res://resources/meshes/terraforming/dome_1.res"),
		preload("res://resources/meshes/terraforming/dome_2.res"),
	],
	[
		preload("res://resources/meshes/terraforming/utility_0.res"),
		preload("res://resources/meshes/terraforming/utility_1.res"),
		preload("res://resources/meshes/terraforming/utility_2.res"),
	],
	[
		preload("res://resources/meshes/terraforming/canyon_0.res"),
		preload("res://resources/meshes/terraforming/canyon_1.res"),
		preload("res://resources/meshes/terraforming/canyon_2.res"),
	],
	[
		preload("res://resources/meshes/terraforming/salt_0.res"),
		preload("res://resources/meshes/terraforming/salt_1.res"),
		preload("res://resources/meshes/terraforming/salt_2.res"),
	],
]
# Ground bounce in linear space. The service vaults straddle a dark abyss.
const BED_TINTS := [
	Vector3(0.54,0.22,0.104), Vector3(0.19,0.077,0.042),
	Vector3(0.47,0.173,0.084), Vector3(0.82,0.77,0.65)
]

var bed := Drifts.new()
var family: int
var saline := false
var waterline := 8.6
var offsets := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var gates := PackedVector3Array()
var failures := PackedVector3Array()
var style: int
var seed_value: int
var parts: Dictionary[String, Array] = {}
var markings: Array[Dictionary] = []
var anchors := PackedVector3Array()


func _init(variation: int, value := 0) -> void:
	style = variation
	seed_value = value


func _mineral_material() -> ShaderMaterial:
	var surface := ShaderMaterial.new()
	surface.shader = preload("res://scripts/test/terraforming/minerals.gdshader")
	surface.set_shader_parameter("grain", GRAIN)
	surface.set_shader_parameter("crust", preload("res://assets/materials/salt_flats/salt_covered_mud_wb2jfbalw_color.res"))
	surface.set_shader_parameter("fines", preload("res://assets/materials/salt_flats/dry_cracked_mud_wkfjbcu_color.res"))
	surface.set_shader_parameter("saline", saline)
	surface.set_shader_parameter("crust_surface", preload("res://assets/materials/salt_flats/salt_covered_mud_wb2jfbalw_surface.res"))
	surface.set_shader_parameter("fines_surface", CLAY)
	surface.set_shader_parameter("waterline", waterline)
	return surface


func attach(parent: Node3D, ground: ShaderMaterial) -> MeshInstance3D:
	parent.transform = bed.frame
	# Independent of layout choice and the geometry generator's random stream.
	var weather := hash([seed_value, family, style, "abrasion"])
	var age := lerpf(0.33, 0.92, float(weather & 1023) / 1023.0)
	var wind := Vector2.from_angle(0.93 + 0.84 * float((weather >> 10) & 1023) / 1023.0)
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://scripts/test/terraforming/salvage.gdshader")
	paint.set_shader_parameter("age", age)
	paint.set_shader_parameter("scour_axis", wind)
	paint.set_shader_parameter("reservoir", family == CANYON)
	paint.set_shader_parameter("finish", preload("res://assets/materials/textures/upgrade_tower/tower_steel_albedo.png"))
	paint.set_shader_parameter("orm", preload("res://assets/materials/textures/upgrade_tower/tower_steel_orm.png"))
	paint.set_shader_parameter("grain", GRAIN)
	paint.set_shader_parameter("steel_normal", preload("res://assets/materials/textures/upgrade_tower/tower_steel_normal.png"))
	paint.set_shader_parameter("soil_surface", CLAY)
	paint.set_shader_parameter("saline", saline)
	paint.set_shader_parameter("waterline", waterline)
	var materials: Array[ShaderMaterial] = []
	var drift: MeshInstance3D
	for title in parts:
		var surface := ArrayMesh.new()
		surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[title])
		var part := MeshInstance3D.new()
		part.name = title
		part.mesh = surface
		part.material_override = paint
		if title == SAND:
			drift = part
			part.layers |= TerrainManager.GROUND_LIGHT_MASK
			part.material_override = ground
		elif title == MINERALS:
			part.material_override = _mineral_material()
		elif title == GLASS:
			var glazing := ShaderMaterial.new()
			glazing.shader = preload("res://scripts/test/terraforming/glass.gdshader")
			glazing.set_shader_parameter("age", age)
			glazing.set_shader_parameter("dirt", GRAIN)
			part.material_override = glazing
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if title != SAND and part.material_override not in materials:
			materials.append(part.material_override)
		parent.add_child(part)
	_light(parent,materials)
	if not failures.is_empty():
		parent.add_child(Wind.new(failures, weather, saline, paint))
	for mark in markings:
		var letters := Label3D.new()
		letters.font = preload("res://assets/fonts/Rajdhani-Bold.ttf")
		# The cap height of Rajdhani Bold is 52 pixels at 72 pt.
		letters.font_size = maxi(1,roundi(mark.height * Density.PROP * 72.0 / 52.0))
		letters.pixel_size = mark.height * 72.0 / (52.0 * letters.font_size)
		letters.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
		letters.alpha_cut = Label3D.ALPHA_CUT_DISCARD
		letters.modulate = mark.tint
		letters.outline_size = 0
		letters.shaded = true
		letters.double_sided = false
		letters.text = mark.text
		letters.transform = mark.transform
		letters.visibility_range_end = 145.0
		parent.add_child(letters)
	return drift


func _light(parent: Node3D, materials: Array[ShaderMaterial]) -> void:
	var field: Field = LIGHT[family][style]
	var sluices := PackedVector4Array()
	if gates.size() == 6 and field.gates.size() == gates.size():
		for i in gates.size():
			var delta := gates[i] - field.gates[i]
			sluices.append(Vector4(gates[i].x,gates[i].z,delta.y,delta.z))
	for material in materials:
		field.bind(material)
		material.set_shader_parameter(&"bed_reflectance", BED_TINTS[family])
		material.set_shader_parameter(&"left_offset", offsets[0])
		material.set_shader_parameter(&"right_offset", offsets[1])
		if not sluices.is_empty():
			material.set_shader_parameter(&"has_gates", true)
			material.set_shader_parameter(&"gate_offsets", sluices)
		if not anchors.is_empty():
			material.set_shader_parameter(&"gap_edges", Vector2(anchors[0].x,anchors[1].x))
	if parent.is_inside_tree():
		_bind_clock(parent, materials)
	else:
		parent.tree_entered.connect(_bind_clock.bind(parent, materials), CONNECT_ONE_SHOT)


static func _bind_clock(parent: Node3D, materials: Array[ShaderMaterial]) -> void:
	for clock: DayNightCycle in parent.get_tree().get_nodes_in_group(&"tower_lighting"):
		if clock.get_viewport() == parent.get_viewport():
			for material in materials:
				clock.waterworks_light.bind_daylight(material)
			break
