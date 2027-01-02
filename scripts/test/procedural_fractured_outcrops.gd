extends RefCounted

## The big rocks share one unique mesh per chunk. Repeated rim details
## and sandfalls still use the same instanced meshes across the basin.
const Builder := preload("res://scripts/test/badlands_rock_mesh.gd")
const Formations := preload("res://scripts/test/fractured_rock_formations.gd")
const Abyss := preload("res://scripts/test/fractured_abyss.gd")
const Talus := preload("res://scripts/test/badlands_talus.gd")
const Light := preload("res://scripts/test/fractured_light.gd")
const Shadows := preload("res://scripts/world/terrain_shadows.gd")
enum { SHINGLE, VEIN, LEDGE, WEDGE, CASCADE, FORMATIONS, ABYSS, BROKEN_SPAN, FALLEN_SPAN, ANCHOR, RIMS }
const SPANS := {
	BROKEN_SPAN: preload("res://resources/meshes/fractured_wasteland/broken_span.res"),
	FALLEN_SPAN: preload("res://resources/meshes/fractured_wasteland/fallen_span.res"),
}
const SPLINTER := [-1.0, 1.24, 0.12, 1.0, 0.38, 0.95, 0.46, 0.79,
	0.52, 0.84, 0.86, 0.67, 1.0, 0.37]
const SHEET := [-1.48, 0.86, -0.13, 0.91, 0.14, 0.81, 0.29, 1.04,
	0.52, 1.0, 0.63, 0.92, 0.76, 0.97, 1.0, 0.78]

var strata := ShaderMaterial.new()
var _lighting := Light.new()
var _models: Dictionary[int, ArrayMesh] = {}
var _deep_models: Array[ArrayMesh] = []
var _wall: ShaderMaterial
var _stone := ShaderMaterial.new()
var _cascade := ShaderMaterial.new()
var _steel := ShaderMaterial.new()


func configure(surface: ShaderMaterial, density: float) -> void:
	_wall = surface
	_lighting = load(Light.PATH)
	surface.set_shader_parameter("plate_light", _lighting.plates)
	strata.shader = preload("res://shaders/test/fractured_strata.gdshader")
	strata.set_shader_parameter("formation_light", _lighting.formations)
	for channel: String in ["plate_color", "plate_surface", "sand", "sand_tint", "weathering"]:
		strata.set_shader_parameter(channel, surface.get_shader_parameter(channel))
	_stone.shader = preload("res://shaders/test/fractured_basalt.gdshader")
	_stone.set_shader_parameter("density", density)
	for channel: String in ["cliff_color", "cliff_surface", "sand", "sand_tint", "weathering"]:
		_stone.set_shader_parameter(channel, surface.get_shader_parameter(channel))
	_cascade.shader = preload("res://shaders/test/fractured_sandfall.gdshader")
	_cascade.set_shader_parameter("density", density)
	_cascade.set_shader_parameter("weathering", surface.get_shader_parameter("weathering"))
	_steel.shader = preload("res://shaders/test/fractured_span.gdshader")
	_steel.set_shader_parameter("steel", preload("res://assets/materials/tower_steel.tres").albedo_texture)
	_steel.set_shader_parameter("weathering", surface.get_shader_parameter("weathering"))


func bind_shadows(shadows: Shadows) -> void:
	shadows.bind(strata)
	shadows.bind(_stone)


func set_sun(direction: Vector3) -> void:
	strata.set_shader_parameter("fault_sun", direction)
	_stone.set_shader_parameter("fault_sun", direction)
	_steel.set_shader_parameter("fault_sun", direction)


func set_atmosphere(atmosphere: Color) -> void:
	strata.set_shader_parameter("atmosphere", atmosphere)
	_stone.set_shader_parameter("atmosphere", atmosphere)
	_steel.set_shader_parameter("atmosphere", atmosphere)
	_cascade.set_shader_parameter("day", smoothstep(0.055, 0.42, atmosphere.r))


func _model(id: int) -> ArrayMesh:
	if _models.has(id):
		return _models[id]
	if id == CASCADE:
		_models[id] = _sandfall()
		return _models[id]
	var b := Builder.new(430 + id)
	match id:
		SHINGLE, VEIN:
			# Fragments of one fractured bed rather than rows of identical pebbles.
			var ore := 1.0 if id == VEIN else 0.0
			b.slab(PackedVector2Array([Vector2(-0.93, -0.17), Vector2(-0.47, -0.52),
				Vector2(0.20, -0.68), Vector2(0.06, 0.48), Vector2(-0.54, 0.78),
				Vector2(-0.82, 0.36)]), 0.88, Vector2(0.27, -0.14), ore)
			b.slab(PackedVector2Array([Vector2(0.33, -0.57), Vector2(0.72, -0.45),
				Vector2(1.0, 0.11), Vector2(0.65, 0.39), Vector2(0.19, 0.33)]),
				0.65, Vector2(-0.22, 0.27))
			if id == VEIN:
				b.rock(Vector3(-0.73, 0, -0.42), Vector3(0.21, 1.2, 0.41),
					SPLINTER, 7, 0.5, 0.19, 1.0, -0.53)
		LEDGE, WEDGE:
			# These blocks are viewed from below as well as above.
			b.rock(Vector3(0, 0.01, 0), Vector3.ONE, SHEET, 12, 0.09, -0.12)
			b.rock(Vector3(0.36, 0.34, -0.18), Vector3(0.49, 0.94, 0.77),
				SPLINTER if id == WEDGE else SHEET, 9, 0.28, 0.19, 0.0, -0.14)
	_models[id] = _lighting.finish(b, _stone, 0.15, id)
	return _models[id]


func attach(chunk: Node3D, details: Dictionary, collision: PackedVector3Array) -> void:
	for id: int in details:
		if id == RIMS:
			continue
		if id == ABYSS:
			(details[id] as Abyss).attach(chunk, _deep_models, _stone, _wall, _lighting)
			continue
		if id == FORMATIONS:
			var rocks: Formations = details[id]
			var instance := MeshInstance3D.new()
			instance.name = "RockFormations"
			instance.mesh = rocks.upload(strata)
			instance.visibility_range_end = 1240.0
			instance.visibility_range_end_margin = 16.0
			chunk.add_child(instance)
			collision.append_array(rocks.contact_faces())
			continue
		var placements: Array[Transform3D] = details[id]
		if id == ANCHOR:
			var ties := Talus.instances(preload("res://resources/meshes/fractured_wasteland/anchor.res"), placements)
			ties.name = "SpanAnchors"
			ties.material_override = _steel
			ties.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ties.visibility_range_end = 165.0
			chunk.add_child(ties)
			continue
		if SPANS.has(id):
			# At most one per takeoff. Cull each independently on forked routes.
			for pose in placements:
				var span := MeshInstance3D.new()
				span.name = "SeveredSpan"
				span.mesh = SPANS[id]
				span.material_override = _steel
				span.transform = pose
				span.visibility_range_end = 320.0
				span.visibility_range_end_margin = 20.0
				chunk.add_child(span, true)
			continue
		var batch: MultiMeshInstance3D
		if id == LEDGE or id == WEDGE:
			batch = Abyss.instances(_model(id), placements, details[RIMS][id])
		else:
			batch = Talus.instances(_model(id), placements)
		batch.name = ["Shingle", "Minerals", "Undercuts", "LodgedDebris", "Sandfalls"][id]
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		batch.visibility_range_end = 285.0 if id == CASCADE else 220.0
		chunk.add_child(batch)


# One batch per chunk. The last quad carries dust rising off selected falls.
func _sandfall() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 6:
		for uv: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE,
				Vector2.ZERO, Vector2.ONE, Vector2.DOWN]:
			st.set_uv(uv)
			st.set_uv2(Vector2(i, 0))
			st.add_vertex(Vector3(uv.x - 0.5, -uv.y, 0.0))
	st.set_material(_cascade)
	var mesh := st.commit()
	mesh.custom_aabb = AABB(Vector3(-5, -1.74, -12), Vector3(10, 2.24, 24))
	return mesh
