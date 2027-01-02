extends SceneTree

## Run with --headless --script res://scripts/materials/verify_texel_density.gd
## Use the same scenes, parent scales, skin binds and material overrides as gameplay.
const Density := preload("res://scripts/materials/texel_density.gd")
const FILTERS := [
	BaseMaterial3D.TEXTURE_FILTER_NEAREST,
	BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS,
]
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _run() -> void:
	_check(Density.WORLD == 25.6 and Density.PROP == 51.2 and Density.CHARACTER == 102.4,
			"Unexpected world, prop or character tier")
	_check_surface_shaders()
	for path in ["world/upgrade_tower", "world/home_tower"]:
		var scene := _spawn(path)
		var tower := scene.get_node("OutpostVisual")
		if tower.has_node("Quarters"):
			for part in ["ServiceWorks", "Quarters", "ForwardImpeller", "AftImpeller"]:
				var finish := tower.get_node(part).material_override as ShaderMaterial
				_check(is_equal_approx(finish.get_shader_parameter("texels_per_metre"), Density.PROP),
						"Check interior scale on " + part)
		for lod in ["Structure", "Approach", "Horizon"]:
			var mesh := tower.get_node(lod) as MeshInstance3D
			_measure(mesh, 1, Density.WORLD)
			if lod != "Horizon":
				_measure(mesh, 2, Density.WORLD)
		if tower.has_node("Foundations"):
			var foundation := tower.get_node("Foundations") as MeshInstance3D
			var steel := foundation.get_active_material(0) as StandardMaterial3D
			_check(steel.uv1_world_triplanar and steel.texture_filter in FILTERS
					and steel.uv1_scale.is_equal_approx(Vector3.ONE * Density.world_scale(steel.albedo_texture)),
					"Pier heights must not change the steel grid")
		scene.free()

	var rider := _spawn("player/the_glider_skin")
	_check_models(rider, ["Body", "Head", "Goggles"])
	rider.free()
	for path in ["crawler/swarm_pill", "crawler/charger_pill", "leaper_pill"]:
		var alien := _spawn("enemies/" + path)
		_check_models(alien, ["leaper_moidel" if path == "leaper_pill" else "Crawler_Model"])
		alien.free()
	var shards := CrawlerDeathBurst.FRACTURED_SCENE.instantiate() as Node3D
	root.add_child(shards)
	shards.scale = Vector3.ONE * CrawlerScaleUtil.death_burst_scale()
	var pieces := shards.find_children("*", "MeshInstance3D", true, false)
	_check(pieces.size() == 16, "Missing pieces of the fractured shell")
	for piece: MeshInstance3D in pieces:
		_measure(piece, 0, Density.CHARACTER)
	shards.free()
	var modules := {
		"machine_gun": "tripo_node_2ed2b918",
		"laser": "Drone_Laser_Cannon",
		"missile": "Missile_Launcher",
	}
	for kind: String in modules:
		var drone := _spawn("enemies/rebel_drones/" + kind + "_drone")
		var parts := ["Rebel_Drone", modules[kind]]
		if kind == "missile":
			for i in range(1, 7):
				parts.append("Missile_Projectile_%d" % i)
		_check_models(drone, parts)
		var pivot := drone.find_child("CSGCylinder3D", true, false) as CSGCylinder3D
		var mount := pivot.material_override as StandardMaterial3D
		var scale := mount.uv1_scale * mount.albedo_texture.get_width() / pivot.global_basis.get_scale().abs()
		_check(mount.uv1_triplanar and mount.texture_filter in FILTERS
				and scale.is_equal_approx(Vector3.ONE * Density.CHARACTER), "Check the " + kind + " pivot")
		drone.free()

	var homing := _spawn("weapons/rocket_missile")
	_check_models(homing, ["Missile_Projectile_1"])
	homing.free()
	var incoming := DroneRocket.new()
	root.add_child(incoming)
	incoming.launch_from_drone(Vector3.UP * 25.0, Vector3.FORWARD * 20.0)
	_check_models(incoming, ["Missile_Projectile_1"])
	incoming.free()
	if not _failed:
		print("Texel density and nearest filtering verified.")
	quit(int(_failed))


func _check_surface_shaders() -> void:
	_check(ProjectSettings.get_setting("rendering/textures/default_filters/use_nearest_mipmap_filter"),
			"Use nearest sampling between mip levels")
	var grids := preload("res://shaders/texel_density.gdshaderinc").code
	_check(grids.contains("#define WORLD_TEXELS_PER_M %.1f" % Density.WORLD),
			"Shader and material density settings differ")
	# Shader.code excludes the samplers in shared includes.
	for shared: ShaderInclude in [
		preload("res://shaders/glider_dust.gdshaderinc"),
		preload("res://shaders/glider_sand.gdshaderinc"),
		preload("res://shaders/tower_dust.gdshaderinc"),
		preload("res://shaders/test/dune_bed.gdshaderinc"),
		preload("res://shaders/test/campaign_ground.gdshaderinc"),
	]:
		_check_samplers(shared.code, shared.resource_path)
	for path in [
		"shaders/test/dunes", "shaders/test/badlands", "shaders/test/badlands_rocks", "shaders/test/badlands_sandstone",
		"shaders/test/canyons", "shaders/test/canyons_sun_shafts", "shaders/test/canyons_sun_dust",
		"shaders/enemy_sandstone",
		"shaders/menu_head", "shaders/rider_wisps",
		"shaders/test/fractured_wasteland", "shaders/test/fractured_strata",
		"shaders/test/fractured_basalt", "shaders/test/fractured_span", "shaders/test/salt_deposits", "shaders/test/salt_flats",
		"scripts/test/terraforming/salvage", "scripts/test/terraforming/glass", "scripts/test/terraforming/minerals",
		"shaders/tower_service", "shaders/tower_hull", "shaders/tower_drifts",
		"assets/vfx/shaders/eon_shell", "assets/vfx/shaders/eon_flux",
	]:
		var shader := load("res://%s.gdshader" % path) as Shader
		if DisplayServer.get_name() != "headless":
			_check(not shader.get_shader_uniform_list().is_empty(), "Shader failed to compile " + path)
		_check_samplers(shader.code, path)


func _check_samplers(code: String, path: String) -> void:
	for line in code.split("\n"):
		if line.strip_edges().begins_with("uniform sampler2D "):
			# Only the canyon silt blend weights interpolate. The visible
			# weathering sampler for the same map must still use nearest.
			if path == "shaders/test/canyons" and line.strip_edges() == "uniform sampler2D sediment_mask : repeat_enable, filter_linear;":
				continue
			_check(line.contains("filter_nearest"), "Check nearest sampling on " + path + " " + line)
			if line.get_slice(" ", 2) in ["sand", "sand_texture", "ripples", "occlusion", "roughness_map", "sand_noise"]:
				_check(line.contains("filter_nearest_mipmap"), "Missing sand mipmaps on " + path)


func _spawn(path: String) -> Node:
	var scene := (load("res://scenes/" + path + ".tscn") as PackedScene).instantiate()
	root.add_child(scene)
	return scene


func _check_models(scene: Node, names: Array) -> void:
	for rig: Skeleton3D in scene.find_children("*", "Skeleton3D", true, false):
		rig.force_update_all_bone_transforms()
	for model: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if String(model.name) in names:
			_measure(model, 0, Density.CHARACTER)
			names.erase(String(model.name))
	_check(names.is_empty(), "Missing meshes on %s %s" % [scene.name, names])


func _measure(model: MeshInstance3D, surface: int, target: float) -> void:
	var mat := model.get_active_material(surface) as StandardMaterial3D
	if not mat or not mat.albedo_texture:
		_check(false, "Missing texture on " + model.name)
		return
	var label := "%s / %s" % [model.name, mat.resource_name]
	_check(mat.texture_filter in FILTERS, "Use nearest filtering on " + label)
	# Extra face samples resolve island boundaries only, never additional detail.
	var size := mat.albedo_texture.get_size() / float(mat.get_meta(&"coverage_samples", 1))
	for map in [mat.normal_texture, mat.roughness_texture, mat.metallic_texture]:
		_check(map != null and map.get_size() == size, "Mismatched surface maps on " + label)
	size *= Vector2(mat.uv1_scale.x, mat.uv1_scale.y)
	var data := model.mesh.surface_get_arrays(surface)
	var vertices := _posed_vertices(model, data)
	var uv: PackedVector2Array = data[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = data[Mesh.ARRAY_INDEX]
	var areas: Array[Vector2] = []
	var total := 0.0
	var in_range := 0.0
	var missile := String(model.name).begins_with("Missile_Projectile_")
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i + 1]
		var c := indices[i + 2]
		var world := (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a]).length()
		if world < 1e-9:
			continue
		var texels := absf(((uv[b] - uv[a]) * size).cross((uv[c] - uv[a]) * size))
		var density := sqrt(texels / world)
		if missile:
			_check(texels > 1e-10, "Collapsed missile UV triangle on " + label)
		if absf(density / target - 1.0) <= Density.UV_TOLERANCE:
			in_range += world
		areas.append(Vector2(density, world))
		total += world
	# A correct median alone can hide an entire stretched barrel or fin.
	if missile or String(model.name) in ["tripo_node_2ed2b918", "Drone_Laser_Cannon", "Crawler_Model"]:
		var required := 0.95 if missile else 0.80
		_check(mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS,
				"Use nearest mipmaps on " + label)
		_check(in_range >= total * required, "Check local UV density on %s (%.1f%% in range)" % [
				label, 100.0 * in_range / maxf(total, 1e-9)])
	# Weight by surface area so dense bevels and tiny UV islands don't dominate.
	areas.sort()
	var half := total * 0.5
	for pair in areas:
		half -= pair.y
		if half <= 0.0:
			print("%s  %.1f texels/m" % [label, pair.x])
			_check(absf(pair.x / target - 1.0) <= Density.UV_TOLERANCE, "Check UV scale on " + label)
			return
	_check(false, "No measurable triangles on " + label)


func _posed_vertices(model: MeshInstance3D, data: Array) -> PackedVector3Array:
	var vertices: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
	var rig := model.get_node_or_null(model.skeleton) as Skeleton3D
	if not rig or not model.skin or data[Mesh.ARRAY_BONES] == null:
		return model.global_transform * vertices
	var binds: Array[Transform3D] = []
	for i in model.skin.get_bind_count():
		var bone := model.skin.get_bind_bone(i)
		if bone < 0:
			bone = rig.find_bone(model.skin.get_bind_name(i))
		binds.append(rig.global_transform * rig.get_bone_global_pose(bone) * model.skin.get_bind_pose(i))
	var bones: PackedInt32Array = data[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = data[Mesh.ARRAY_WEIGHTS]
	var stride := bones.size() / vertices.size()
	for i in vertices.size():
		var point := Vector3.ZERO
		for j in range(i * stride, (i + 1) * stride):
			if weights[j] > 0.0:
				point += (binds[bones[j]] * vertices[i]) * weights[j]
		vertices[i] = point
	return vertices
