extends SceneTree

## Run with --headless --script res://scripts/world/verify_color_grade.gd
## Checks that the game environment shows the look from the Resolve .cube.
const Bake := preload("res://scripts/tools/bake_color_grade.gd")
const ENVIRONMENT := preload("res://assets/environment/game_world_env.tres")

var _failed := false


func _initialize() -> void:
	_check(ENVIRONMENT.tonemap_mode == Environment.TONE_MAPPER_REINHARDT, "The LUT needs the Reinhard tonemapper")
	_check(is_equal_approx(ENVIRONMENT.tonemap_white, Bake.WHITE), "tonemap_white does not match the baked LUT")
	_check(ENVIRONMENT.adjustment_enabled, "Adjustments are off, so the LUT is ignored")
	var lut := ENVIRONMENT.adjustment_color_correction as Texture3D
	_check(lut != null and lut.resource_path == Bake.OUTPUT, "The environment does not use the baked LUT")
	var cube := Bake.load_cube(Bake.SOURCE)
	_check(not cube.is_empty(), "Cannot read the .cube")
	if not _failed:
		_check(Vector3i(lut.get_width(), lut.get_height(), lut.get_depth()) == Vector3i.ONE * Bake.SIZE, "The LUT import has the wrong slices")
		_check_bake(Image.load_from_file(ProjectSettings.globalize_path(Bake.OUTPUT)), cube)
	if not _failed:
		print("Color grade OK")
	quit(1 if _failed else 0)


func _check_bake(atlas: Image, cube: Dictionary) -> void:
	var size := Bake.SIZE
	var worst := 0.0
	for b in range(0, size, 9):
		for g in range(0, size, 9):
			for r in range(0, size, 9):
				var light := Vector3(
					Bake.scene_light((r + 0.5) / size),
					Bake.scene_light((g + 0.5) / size),
					Bake.scene_light((b + 0.5) / size)
				)
				var want := Bake.grade(cube, light)
				var got := atlas.get_pixelv(Bake.atlas_pixel(r, g, b))
				worst = maxf(worst, maxf(absf(want.r - got.r), maxf(absf(want.g - got.g), absf(want.b - got.b))))
	_check(worst < 0.002, "The baked LUT is stale (off by %.3f). Run bake_color_grade.gd" % worst)


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
