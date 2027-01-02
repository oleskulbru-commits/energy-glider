uniform sampler2D sand_texture : source_color, filter_nearest_mipmap;
uniform vec4 sand_tint : source_color;
uniform float exposure : hint_range(0.0, 1.0) = 0.0;

// The last mip gives the average grain color without projecting dune-scale
// ripples onto the riding gear or lens rims.
vec3 settled_sand() {
	return sand_tint.rgb * textureLod(sand_texture, vec2(0.5), 8.0).rgb;
}
