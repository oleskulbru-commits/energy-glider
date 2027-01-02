extends SceneTree

## Export the generated sandstone in metres. Repack the unscaled source with
## the Blender transfer attached so the high and low LOD share one light field.
const Rocks := preload("res://scripts/test/canyons_rocks.gd")
const Plan := preload("res://scripts/test/canyons_plan.gd")
const Bake := preload("res://scripts/test/canyons_light.gd")
const Bridge := preload("res://scripts/test/canyons_bridge.gd")
const Banks := preload("res://scripts/test/canyons_bank_light.gd")
const Spires := preload("res://scripts/test/canyons_spire_light.gd")
const CanyonHeight := preload("res://scripts/test/canyons_height.gd")
const Talus := preload("res://scripts/test/badlands_talus.gd")
const TARGET := "res://resources/meshes/canyons/spans.res"
const BANK_TARGET := "res://resources/meshes/canyons/banks.res"
const SPIRE_TARGET := "res://resources/meshes/canyons/spires.res"
# Representative wash dimensions. The bridge and slab stretch to the actual banks.
var _profiles := [
	Plan.Span.new(Plan.Roof.BRIDGE, 0, 0, 84, 104, 37),
	Plan.Span.new(Plan.Roof.SHELF, 0, 0, 62, 62, 31),
	Plan.Span.new(Plan.Roof.SLAB, 0, 0, 51, 106, 46),
	Plan.Span.new(Plan.Roof.VAULT, 0, 0, 162, 103, 32),
]


static func write_sandstone(path: String, pose: Transform3D, arrays: Array, dimensions: String,
		pigment := Color(0.53, 0.37, 0.25)) -> bool:
	var file := FileAccess.open(path + ".bin", FileAccess.WRITE)
	if not file:
		return false
	var points: PackedVector3Array = pose * arrays[Mesh.ARRAY_VERTEX]
	var normal_basis := pose.basis.inverse().transposed()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL].duplicate()
	var tones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var colors := PackedColorArray()
	for i in points.size():
		normals[i] = (normal_basis * normals[i]).normalized()
		colors.append(pigment * clampf(tones[i].x, 0.22, 1.15))
	file.store_line("Sandstone")
	file.store_32(points.size())
	file.store_32(indices.size())
	file.store_buffer(points.to_byte_array())
	file.store_buffer(normals.to_byte_array())
	file.store_buffer(colors.to_byte_array())
	file.store_buffer(indices.to_byte_array())
	file.close()
	var layout := FileAccess.open(path + ".layout", FileAccess.WRITE)
	if not layout:
		return false
	layout.store_line(dimensions)
	layout.close()
	return true


func _banks(args: PackedStringArray) -> bool:
	var kit := Rocks.new()
	var bake := Banks.new()
	for id in Rocks.ROOF:
		var path := args[1].path_join("bank_%02d" % id)
		var mesh := kit.mesh_for(id, null)
		# Contour pieces have a unit footprint. Trace one representative
		# mid-wall fit, then transform its grid back into mesh coordinates.
		var scale := Vector3(16, 22, 6) if id >= Rocks.FIRST and id < Rocks.SPLIT else Vector3.ONE
		var pose := Transform3D(Basis.from_scale(scale), Vector3.ZERO)
		var box := pose * mesh.get_aabb()
		var pad := clampf(0.48 * box.size.y, 3.5, 17.0)
		box.position -= Vector3(pad, 0.0, pad)
		box.size += Vector3(pad * 2.0, 0.0, pad * 2.0)
		if args[0] == "export-banks":
			var layout := "%d %f %f %f %f" % [Banks.SIDE, box.position.x, box.position.z, box.size.x, box.size.z]
			if not write_sandstone(path, pose, mesh.surface_get_arrays(0), layout):
				return false
		else:
			var transfer := FileAccess.get_file_as_bytes(path + "-0.rgba")
			var cover := FileAccess.get_file_as_bytes(path + ".cover")
			if transfer.size() != 4 * mesh.surface_get_array_len(0) or cover.size() != Banks.SIDE * Banks.SIDE:
				push_error("Missing or mismatched bake for " + path)
				return false
			bake.transfer.append(transfer)
			bake.coverage.append(cover)
			bake.bounds.append(pose.affine_inverse() * box)
		print(args[0], " ", id, " ", mesh.surface_get_array_len(0), " vertices")
	# Tiny loose fragments share one receiver. They don't shade the floor.
	var fragment := Talus.build_sandstone(null)
	var path := args[1].path_join("bank_talus")
	if args[0] == "export-banks":
		return write_sandstone(path, Transform3D.IDENTITY, fragment.surface_get_arrays(0), "33 -2 -2 4 4")
	bake.talus = FileAccess.get_file_as_bytes(path + "-0.rgba")
	if bake.talus.size() != 4 * fragment.surface_get_array_len(0):
		push_error("Missing or mismatched talus bake")
		return false
	var target := args[2] if args.size() > 2 else BANK_TARGET
	return ResourceSaver.save(bake, target, ResourceSaver.FLAG_COMPRESS) == OK


func _spires(args: PackedStringArray) -> bool:
	var bake := Spires.new()
	for tall: bool in [false, true]:
		var path := args[1].path_join("spire_tall" if tall else "spire_short")
		if args[0] == "export-spires":
			var height := Spires.RADIUS * (Spires.TALL if tall else Spires.SHORT)
			var extent := Spires.RADIUS * Spires.EXTENT
			var layout := "%d %f" % [Bake.SIDE, extent]
			if not write_sandstone(path, Transform3D.IDENTITY, _spire_core(height), layout):
				return false
			continue
		var cover := FileAccess.get_file_as_bytes(path + ".cover")
		if cover.size() != Bake.SIDE * Bake.SIDE:
			push_error("Missing or mismatched spire bake for " + path)
			return false
		if tall:
			bake.tall_cover = cover
		else:
			bake.short_cover = cover
	if args[0] == "export-spires":
		return true
	var target := args[2] if args.size() > 2 else SPIRE_TARGET
	return ResourceSaver.save(bake, target, ResourceSaver.FLAG_COMPRESS) == OK


# A representative eroded core on a level wash. The fitted faces and broken
# caps already have their own transfer in banks.res, so omit them here.
func _spire_core(height: float) -> Array:
	var field := CanyonHeight.new(7241)
	var points := PackedVector3Array()
	for row in Bake.SIDE:
		for col in Bake.SIDE:
			var x := (4.0 * col / (Bake.SIDE - 1) - 2.0) * Spires.RADIUS
			var z := (4.0 * row / (Bake.SIDE - 1) - 2.0) * Spires.RADIUS
			var bank := Plan.SpireRun.depth_at(absf(x) * Plan.SpireRun.LONG_AXIS, absf(z), Spires.RADIUS)
			var bed := field._shelf.get_noise_2d(x, z)
			var grain := field._erosion.get_noise_2d(x, z)
			points.append(Vector3(x, field._spire_height(x, z, bank, bed, grain, height), z))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_INDEX] = ChunkBuilder._build_indices(Bake.SIDE)
	arrays[Mesh.ARRAY_NORMAL] = ChunkBuilder._compute_normals_from_indices(points, arrays[Mesh.ARRAY_INDEX])
	var tones := PackedVector2Array()
	tones.resize(points.size())
	tones.fill(Vector2.ONE)
	arrays[Mesh.ARRAY_TEX_UV] = tones
	return arrays


func _crossings(folder: String, bake: Bake, exporting: bool) -> bool:
	# An infinite turning radius removes only the wash curvature. The
	# two diagonal meshes still have the exact runtime row and bed order.
	var extent := Bake.CROSSING_EXTENT
	for side: float in [-1.0, 1.0]:
		var bridge := Bridge.new(0.0, INF, side)
		var path := folder.path_join("crossing_%d" % bridge.light_profile())
		var mesh := bridge.build_mesh()
		if exporting:
			var arrays := mesh.surface_get_arrays(0)
			# UV carries the trail in game. Use solid sandstone for the solve.
			var tones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			tones.fill(Vector2.ONE)
			arrays[Mesh.ARRAY_TEX_UV] = tones
			var pose := Transform3D(Basis.IDENTITY, Vector3.UP * Bridge.SOFFIT)
			var layout := "%d %f %f" % [Bake.SIDE, extent.x, extent.y]
			if not write_sandstone(path, pose, arrays, layout):
				return false
			var bed := FileAccess.open(path + ".bed", FileAccess.WRITE)
			if not bed:
				return false
			for row in Bake.SIDE:
				var z := extent.y * (2.0 * row / (Bake.SIDE - 1) - 1.0)
				for col in Bake.SIDE:
					var x := extent.x * (2.0 * col / (Bake.SIDE - 1) - 1.0)
					bed.store_float(bridge.floor_height(-x, z, 8.0, 1.0))
			bed.close()
		else:
			var transfer := FileAccess.get_file_as_bytes(path + "-0.rgba")
			var cover := FileAccess.get_file_as_bytes(path + ".cover")
			if transfer.size() != 4 * mesh.surface_get_array_len(0) or cover.size() != Bake.SIDE * Bake.SIDE:
				push_error("Missing or mismatched crossing bake for " + path)
				return false
			bake.crossing_transfer.append(transfer)
			bake.crossing_coverage.append(cover)
	return true


func _bake(args: PackedStringArray) -> bool:
	var folder := args[1]
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return false
	if args[0].ends_with("-banks"):
		return _banks(args)
	if args[0].ends_with("-spires"):
		return _spires(args)
	var bake := Bake.new()
	if not _crossings(folder, bake, args[0] == "export"):
		return false
	for span: Plan.Span in _profiles:
		var name: String = Plan.Roof.keys()[span.kind].to_lower()
		var path := folder.path_join(name)
		var model := Rocks.build_roof(span.kind)
		if args[0] == "export":
			var layout := "%d %f %f %f" % [Bake.SIDE, span.length, span.radius, span.soffit]
			if not write_sandstone(path, span.placement(), model._surface, layout):
				return false
		else:
			var transfer := FileAccess.get_file_as_bytes(path + "-0.rgba")
			var cover := FileAccess.get_file_as_bytes(path + ".cover")
			if transfer.size() != 4 * model._surface[Mesh.ARRAY_VERTEX].size() or cover.size() != Bake.SIDE * Bake.SIDE:
				push_error("Missing or mismatched bake for " + name)
				return false
			model._surface[Mesh.ARRAY_CUSTOM0] = transfer
			bake.meshes.append(model.upload(null))
			bake.coverage.append(cover)
		print(args[0], " ", name, " ", model._surface[Mesh.ARRAY_VERTEX].size(), " vertices")
	if args[0] == "export":
		return true
	var target := args[2] if args.size() > 2 else TARGET
	return DirAccess.make_dir_recursive_absolute(target.get_base_dir()) == OK \
			and ResourceSaver.save(bake, target, ResourceSaver.FLAG_COMPRESS) == OK


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or args[0] not in ["export", "pack", "export-banks", "pack-banks", "export-spires", "pack-spires"]:
		push_error("Expected -- export|pack|export-banks|pack-banks|export-spires|pack-spires <bake directory> [output resource]")
		quit(1)
		return
	quit(0 if _bake(args) else 1)
