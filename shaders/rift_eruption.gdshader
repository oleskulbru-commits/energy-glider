shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float elapsed;
varying float opacity;
varying float grit;
varying float phase;

float noise2(vec2 p) {
	vec2 f = fract(p);
	f = f*f*(3.0-2.0*f);
	vec4 h = fract(sin(dot(floor(p), vec2(31.1, 17.7)) + vec4(0.0,31.1,17.7,48.8))*4375.0);
	return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}

void vertex() {
	float id = float(INSTANCE_ID + 1);
	vec3 seed = fract(sin(id * vec3(35.17, 11.71, 72.53)) * 4381.3);
	float t = elapsed - INSTANCE_CUSTOM.x - seed.z * 0.08;
	float layer = floor(INSTANCE_CUSTOM.w * 0.5);
	float power = INSTANCE_CUSTOM.w - layer * 2.0;
	grit = step(3.0, layer);
	float skirt = 1.0 - step(0.5, layer);
	float life = mix(1.6 + seed.y * 1.5, 1.1 + seed.y * 1.4, grit);
	phase = seed.x * 17.0 + t;
	opacity = 0.0;
	vec3 pos = MODEL_MATRIX[3].xyz;
	vec2 size = vec2(0.0);
	float cutoff = grit > 0.5 ? 160.0 : (skirt > 0.5 ? 750.0 : 340.0);
	float range_to_eye = distance(pos, CAMERA_POSITION_WORLD);
	if (t > 0.0 && t < life && range_to_eye < cutoff) {
		float age = t / life;
		vec2 n = INSTANCE_CUSTOM.yz;
		vec2 kick = n * (seed.x - 0.5) * 13.0 + vec2(-n.y,n.x) * (seed.y - 0.5) * 5.0;
		float drag = 1.0 - exp(-1.8 * t);
		pos.xz += kick * mix(drag, t, grit) * power;
		pos.y += mix((2.0 + 7.0 * seed.z) * drag + t, 5.5 * t * (life - t), grit) * power * (1.0 - 0.84 * skirt);
		size = mix(vec2(0.64, 1.0) * (2.0 + 5.0 * drag + 4.0 * age), vec2(0.06,0.18), grit) * power;
		size *= mix(vec2(1.0), vec2(1.85, 0.58), skirt);
		opacity = mix(0.53, 0.94, grit) * smoothstep(0.0, 0.045, age) * (1.0 - smoothstep(0.18,1.0,age));
		opacity *= smoothstep(0.6, 5.0, distance(pos, CAMERA_POSITION_WORLD));
		opacity *= 1.0 - smoothstep(cutoff * 0.72, cutoff, range_to_eye);
	}
	VERTEX = (VIEW_MATRIX * vec4(pos, 1.0)).xyz + vec3(VERTEX.xy * size, 0.0);
	MODELVIEW_MATRIX = mat4(1.0);
}

void fragment() {
	vec2 p = UV - 0.5;
	float cloud = noise2(p * 5.0 + phase) * 0.7 + noise2(p * 13.0 - phase) * 0.3;
	float shape = 1.0 - smoothstep(0.08, 0.5, length(p) + (cloud - 0.5) * 0.26);
	ALBEDO = mix(vec3(0.34,0.105,0.038), vec3(1.0,0.58,0.23), clamp(cloud + grit * 0.4 - p.y * 0.4,0.0,1.0));
	ALPHA = opacity * shape * (0.52 + cloud);
}
