shader_type spatial;

#include "res://shaders/test/terrain_normals.gdshaderinc"

#include "res://shaders/test/fractured_haze.gdshaderinc"
#include "res://shaders/test/fractured_light.gdshaderinc"
#include "res://shaders/test/fractured_beds.gdshaderinc"

// Basalt tiles are the same scans and world texel density as the cliff walls.
uniform sampler2D cliff_color : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D cliff_surface : repeat_enable, filter_nearest_mipmap;
uniform sampler2D sand : source_color, repeat_enable, filter_nearest_mipmap;
uniform sampler2D weathering : repeat_enable, filter_nearest;
uniform vec4 sand_tint : source_color;
uniform float density;
varying vec3 position;
varying vec3 face;
varying flat float rim_y;
varying vec4 indirect;

void vertex() {
	position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	rim_y = INSTANCE_CUSTOM.g > 0.5 ? INSTANCE_CUSTOM.r : MODEL_MATRIX[3].y;
	// Instance scales are deliberately anisotropic, especially on the flakes.
	mat3 m = mat3(MODEL_MATRIX);
	vec3 scale2 = vec3(dot(m[0],m[0]), dot(m[1],m[1]), dot(m[2],m[2]));
	face = m * (NORMAL / scale2);
	indirect = fault_light(CUSTOM0 * CUSTOM0, normalize(face));
}

void fragment() {
	vec3 n = normalize(face);
	vec3 p = (floor(position * density) + 0.5) / density;
	vec3 w = n;
	w *= w;
	w *= w;
	w /= max(dot(w, vec3(1.0)), 0.001);
	vec3 t = position * density / float(textureSize(cliff_color, 0).x);
	vec4 rock = texture(cliff_color, t.zy) * w.x + texture(cliff_color, t.xz) * w.y
			+ texture(cliff_color, t.xy) * w.z;
	vec4 surface = texture(cliff_surface, t.zy) * w.x + texture(cliff_surface, t.xz) * w.y
			+ texture(cliff_surface, t.xy) * w.z;
	float noise = texture(weathering, p.xz * 0.051 + p.y * vec2(0.01, -0.19)).r;
	// Exposed outcrops carry the same rust coloured beds as the upper cliff.
	vec3 stone = (0.022 + rock.rgb * 1.13) * fault_beds(p, noise, length(VERTEX));
	float vein = smoothstep(0.51, 0.74, noise + rock.a * 0.29) * UV.y;
	stone = mix(stone, vec3(0.44, 0.29, 0.16), vein * 0.88);
	vec3 sand_color = texture(sand, vec2(p.x, -p.z) * density / float(textureSize(sand, 0).x)).rgb;
	float drifts = smoothstep(0.38, 0.93, n.y) * smoothstep(0.33, 0.88, noise + 0.28 * rock.a);
	// The mesh already shades each notch. Keep the scan's occlusion from
	// burying the same detail a second time, especially at the foot of a fin.
	float shade = mix(1.0, UV.x, 0.65) * mix(0.46, 1.0, surface.a);
	float drop = max(0.0, rim_y - position.y);
	float buried = smoothstep(3.0, 30.0, drop);
	stone *= mix(vec3(1.0), vec3(0.44, 0.57, 0.76), buried);
	drifts *= 1.0 - buried;
	ALBEDO = mix(stone, sand_color * sand_tint.rgb, drifts * 0.56) * shade;
	ALBEDO *= exp(-drop * 0.018);
	AO = indirect.a;
	ALBEDO *= vec3(0.78, 0.88, 1.0) * mix(0.54, 1.0, AO);
	EMISSION = ALBEDO * fault_fill(indirect, drop);
	ALBEDO *= fault_sunlight(-VERTEX.z, 1.0 - indirect.a);
	vec2 bump = 2.0 * surface.xy - 1.0;
	vec3 relief = vec3(bump.x * (w.y + w.z), bump.y * (w.x + w.z), bump.x * w.x + bump.y * w.y);
	NORMAL = mat3(VIEW_MATRIX) * surface_relief(n, relief * 0.61);
	ROUGHNESS = mix(surface.b, 0.96, drifts);
	SPECULAR = 0.12 + 0.22 * vein;
	FOG = fault_dust(CAMERA_POSITION_WORLD, position, drop, weathering);
}
