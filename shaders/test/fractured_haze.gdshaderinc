// Plates and scattered rock share one atmosphere, including in the survey view.
uniform vec4 atmosphere; // RGB haze and its density

vec4 fractured_haze(float world_y, float distance_m) {
	// At great depth, sky fog should not reveal the distant floor.
	float buried = smoothstep(5.0, 65.0, -world_y);
	float haze = (1.0 - exp(-atmosphere.a * distance_m)) * (1.0 - buried);
	// Weight the two fog colours by opacity so the sky cannot make a bright band.
	vec3 tint = atmosphere.rgb * haze + vec3(0.005, 0.002, 0.003) * buried;
	return vec4(tint / max(0.0001, haze + buried), haze + buried);
}

// Sample two drifting layers along the line of sight. Their projected
// coordinates stay in the chasm as the camera moves over the edge.
uniform vec3 fault_sun = vec3(0.55, 0.7, 0.46);

vec4 fault_dust(vec3 eye, vec3 p, float depth, sampler2D grit) {
	vec3 ray = p - eye;
	float range_m = length(ray);
	float sky = 1.0 - exp(-atmosphere.a * range_m);
	if (depth <= 0.01) {
		return vec4(atmosphere.rgb, sky);
	}
	// A shelf casts a shadow relative to its own lip, even high on a tilted slab.
	float day = smoothstep(0.055, 0.42, atmosphere.r);
	float light = 0.075 + 0.925 * day;
	// Sunlit dust at the mouth gives way to a narrow, cold penumbra.
	// Exclude the bright horizon fog from the shaft itself.
	float cut = smoothstep(0.0, 17.0, depth);
	float shaft = smoothstep(5.0, 30.0, depth);
	float deep = smoothstep(24.0, 62.0, depth);
	float veil = 0.11 * cut + 0.50 * shaft + 0.39 * deep;
	vec3 dust = mix(vec3(0.098, 0.033, 0.012), vec3(0.004, 0.006, 0.012), shaft);
	if (depth > 3.0 && depth < 62.0 && range_m < 315.0) {
		float fall = max(1.0, -ray.y);
		vec3 a = eye + ray * clamp((eye.y + 10.0) / fall, 0.0, 1.0);
		vec3 b = eye + ray * clamp((eye.y + 39.0) / fall, 0.0, 1.0);
		float gust = sin(dot(b.xz, vec2(0.094, -0.047)) + TIME * 0.19);
		float wisp = textureLod(grit, a.xz * 0.065 + vec2(0.018, -0.004) * TIME, 0.0).r;
		float billow = textureLod(grit, b.xz * 0.043 + vec2(gust * 0.033, TIME * 0.009), 0.0).r;
		float curl = sin(dot(a.xz, vec2(0.26, 0.19)) + 2.4 * gust - 0.32 * TIME);
		float mist = smoothstep(0.18, 0.84, 0.35 + 0.13 * wisp + 0.17 * billow + 0.18 * gust + 0.12 * curl);
		float near = 1.0 - smoothstep(165.0, 315.0, range_m);
		float body = near * smoothstep(3.0, 15.0, depth);
		dust *= 1.0 + (mist - 0.5) * body * 0.88;
		dust += vec3(0.003, 0.005, 0.009) * mist * mist * body * shaft;
		// Thin breaks in the lip admit a few oblique sunbeams.
		vec2 sun = fault_sun.xz / max(fault_sun.y, 0.35);
		vec2 slit = a.xz - sun * a.y;
		float opening = sin(dot(slit, vec2(0.13, -0.09)) + 0.8 * sin(slit.y * 0.052));
		float stripe = 0.5 + 0.5 * sin(dot(slit, vec2(0.57, 0.24)) + 0.3 * wisp);
		float sunlit = smoothstep(0.51, 0.99, opening) * (0.27 + 0.73 * pow(stripe, 5.0));
		dust += vec3(0.26, 0.135, 0.064) * sunlit * body * day * (0.25 + mist) * (1.0 - shaft);
	}
	dust = mix(dust, vec3(0.00024, 0.00037, 0.00080), deep);
	// Keep the atmosphere between the camera and a distant opening. A
	// look straight down has no such path, regardless of the floor depth.
	float downward = -ray.y / max(0.001, range_m);
	float air = smoothstep(45.0, 175.0, length(ray.xz)) * (1.0 - smoothstep(0.22, 0.59, downward));
	sky *= mix(1.0, air, shaft);
	veil *= 1.0 - sky;
	float opacity = sky + veil;
	return vec4((atmosphere.rgb * sky + dust * light * veil) / max(0.0001, opacity), opacity);
}
