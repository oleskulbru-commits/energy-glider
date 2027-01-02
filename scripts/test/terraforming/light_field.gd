extends Resource

## Offline diffuse transport in the landmark's metre space. Keep the slices
## as Images so the packer can run with the headless rendering driver.
@export var origin: Vector3
@export var spacing: Vector3
@export var gates: PackedVector3Array
@export var slices: Array[Image]
var _field: ImageTexture3D


func bind(material: ShaderMaterial) -> void:
	if not _field:
		var first := slices[0]
		_field = ImageTexture3D.new()
		var error := _field.create(first.get_format(),first.get_width(),first.get_height(),
				slices.size(),false,slices)
		if error != OK:
			push_error("Cannot upload remnant lighting: " + error_string(error))
			_field = null
			return
	material.set_shader_parameter(&"light_field", _field)
	material.set_shader_parameter(&"probe_origin", origin)
	material.set_shader_parameter(&"probe_spacing", spacing)
