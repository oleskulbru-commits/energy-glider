uniform sampler2D brine_sky : repeat_disable, filter_nearest;
uniform mat3 sky_view;
uniform bool sky_ready = false;
uniform vec3 brine_wind; // Integrated XZ drift and strength.

vec2 site(vec2 id) {
	vec3 h = fract(id.xyx * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return 0.12 + 0.76 * fract((h.xx + h.yz) * h.zy);
}

// Blend random slopes in world space so the wind carries continuous
// patches of ripples across the lake, independent of the salt scan tile.
vec2 brine_swell(vec2 p) {
	vec2 id = floor(p);
	vec2 t = smoothstep(vec2(0.0), vec2(1.0), fract(p));
	vec2 a = mix(site(id), site(id + vec2(1.0, 0.0)), t.x);
	vec2 b = mix(site(id + vec2(0.0, 1.0)), site(id + vec2(1.0)), t.x);
	return mix(a, b, t.y) - 0.5;
}

// Only the thin film is smooth enough to resolve the sky. Sample every
// reflected ray from the very same world texel as the mineral underneath.
vec3 reflected_sky(vec2 p, float y, vec3 eye, float grain_value, float footprint, out float weight) {
	vec2 wave_p = p - brine_wind.xy;
	vec2 q = vec2(dot(wave_p, vec2(0.88, 0.47)), dot(wave_p, vec2(-0.47, 0.88)));
	// Bend the short ripples around the swell. Fade each scale as the
	// ground covered by a screen pixel grows towards the horizon.
	vec2 swell = brine_swell(q * vec2(0.46, 0.27));
	vec2 chop = brine_swell(q * vec2(2.25, 0.97) + 1.9 * swell);
	swell *= 1.0 - smoothstep(0.75, 2.4, footprint);
	chop *= 1.0 - smoothstep(0.16, 0.66, footprint);
	float grit = (grain_value - 0.5) * (1.0 - smoothstep(0.05, 0.20, footprint));
	vec2 wave = (1.9 * swell + vec2(3.7, 2.6) * chop) * (0.0042 * brine_wind.z) + 0.008 * grit;
	vec3 incident = normalize(vec3(p.x, y, p.y) - eye);
	vec3 ray = reflect(incident, normalize(vec3(wave.x, 1.0, wave.y)));
	vec3 clip = sky_view * ray;
	vec2 uv = 0.5 + clip.xy / max(clip.z, 0.001);
	// Use the flat water angle for the horizon fade. A passing crest
	// should bend the image without switching the reflection on and off.
	weight = smoothstep(0.012, 0.087, -incident.y) * (0.40 + 0.45 * pow(1.0 - ray.y, 2.0));
	// Limit bloom without clipping the low sun's blue halo to white.
	vec3 sky = textureLod(brine_sky, uv, 0.0).rgb;
	float peak = max(sky.r, max(sky.g, sky.b));
	return sky * (1.7 / max(1.7, peak)) * vec3(0.84, 0.94, 0.98);
}
