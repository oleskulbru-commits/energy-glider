extends CompositorEffect

## The renderer owns the velocity attachment and can discard it on a resize
## or AA change. Give the pre-HUD shader a stable field of UV displacements.
## Only the directions and distances are resampled. Colour stays full size.
const SIZE := Vector2i(1280, 720)
const COPY := """
#version 450
layout(local_size_x = 8, local_size_y = 8) in;
layout(set = 0, binding = 0, rg16f) uniform readonly image2D source;
layout(set = 0, binding = 1, rg16f) uniform writeonly image2D field;
void main() {
	ivec2 dest = ivec2(gl_GlobalInvocationID.xy);
	vec2 uv = (vec2(dest) + 0.5) / vec2(imageSize(field));
	imageStore(field, dest, imageLoad(source, ivec2(uv * vec2(imageSize(source)))));
}
"""

signal available(texture: Texture2DRD)

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _target: RID
var _source: RID
var _bindings: RID


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	needs_motion_vectors = true
	RenderingServer.call_on_render_thread(_setup)


func _setup() -> void:
	_rd = RenderingServer.get_rendering_device()
	var source := RDShaderSource.new()
	source.source_compute = COPY
	var spirv := _rd.shader_compile_spirv_from_source(source)
	if not spirv.compile_error_compute.is_empty():
		push_error(spirv.compile_error_compute)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	_pipeline = _rd.compute_pipeline_create(_shader)
	var format := RDTextureFormat.new()
	format.format = RenderingDevice.DATA_FORMAT_R16G16_SFLOAT
	format.width = SIZE.x
	format.height = SIZE.y
	format.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_target = _rd.texture_create(format, RDTextureView.new())


func _image(binding: int, texture: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	uniform.binding = binding
	uniform.add_id(texture)
	return uniform


func _render_callback(_type: int, data: RenderData) -> void:
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers or not _target.is_valid():
		return
	var velocity := buffers.get_velocity_layer(0)
	if not velocity.is_valid():
		return
	var first := not _source.is_valid()
	if velocity != _source or not _rd.uniform_set_is_valid(_bindings):
		_source = velocity
		_bindings = UniformSetCacheRD.get_cache(_shader, 0, [_image(0, velocity), _image(1, _target)])
	var list := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, _bindings, 0)
	_rd.compute_list_dispatch(list, SIZE.x / 8, SIZE.y / 8, 1)
	_rd.compute_list_end()
	if first:
		var texture := Texture2DRD.new()
		texture.texture_rd_rid = _target
		available.emit.call_deferred(texture)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd:
		if _shader.is_valid():
			_rd.free_rid(_shader)
		if _target.is_valid():
			_rd.free_rid(_target)
