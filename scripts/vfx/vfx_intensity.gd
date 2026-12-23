extends RefCounted

## Relative gains for materials built on the CPU. The shader equivalents
## are compile-time constants in shaders/vfx_intensity.gdshaderinc.
const RESIDUAL := 0.60
const TRAIL := 0.72
const DISCHARGE := 0.78
const IMPACT := 0.88
const PEAK := 1.00

# The wide, two-sided boost flame overlaps in the nozzle light. Compensate
# for that overlap so the white core still has a textured edge at full thrust.
const BOOST_EXHAUST := 0.48


static func exhaust_material(source: StandardMaterial3D, gain: float) -> StandardMaterial3D:
	# Set the baseline once. The flipbook's existing fade controls both
	# colour and emission, so scaling both here would dim the flame twice.
	var material := source.duplicate() as StandardMaterial3D
	material.albedo_color.a *= gain
	return material
