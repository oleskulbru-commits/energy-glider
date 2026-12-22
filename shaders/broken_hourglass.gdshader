shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform float charge;
uniform float pulse;
uniform float spin = 1.0;
uniform float flow_time;
uniform float clarity;
uniform float opacity = 1.0;

// Turn around the vertical axis so the outer mirages stay legible from the trail.
void vertex() {
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 front = normalize(vec3(CAMERA_POSITION_WORLD.x - NODE_POSITION_WORLD.x, 0.0,
		CAMERA_POSITION_WORLD.z - NODE_POSITION_WORLD.z) + vec3(0.0001,0.0,0.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(vec4(cross(up, front) * length(MODEL_MATRIX[0].xyz), 0.0),
		vec4(up * length(MODEL_MATRIX[1].xyz), 0.0), vec4(front, 0.0), MODEL_MATRIX[3]);
}

float line(float d, float width, float aa) {
	return 1.0 - smoothstep(width - aa, width + aa, abs(d));
}

float hash(vec2 id) {
	return fract(sin(dot(id, vec2(127.1, 311.7))) * 43758.5453);
}

// Use the same downstream coordinates for both orientations, including the tails.
float grains(vec2 p, float speed, float count) {
	float lane = floor(p.x * count);
	float seed = hash(vec2(lane, 7.1));
	float tail = fract((speed * flow_time - p.y) * 3.2 + seed);
	float dx = abs(fract(p.x * count) - 0.5);
	return (1.0 - smoothstep(0.06, 0.46, dx + tail)) * (1.0 - smoothstep(0.0, 0.46, tail));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float aa = max(fwidth(p.x), fwidth(p.y)) * 0.72;
	p.x += (sin(35.0*p.y + TIME*2.8) + sin(62.0*p.y - TIME*2.0)) * mix(0.004,0.0007,clarity);
	float x = abs(p.x);
	float y = abs(p.y);
	float power = charge * (1.0 + pulse * (0.15 + 0.15*sin(TIME*9.0)));
	vec3 gold = vec3(1.45,0.69,0.09);
	vec3 sun = vec3(2.6,1.68,0.52);
	vec3 bronze = vec3(0.43,0.115,0.024);
	vec3 lapis = vec3(0.012,0.064,0.115);

	// Pinched crystal, with asymmetric reflections on its curved surface.
	float radius = 0.095 + 0.312 * smoothstep(0.0,0.55,y);
	float wall = x - radius;
	float chamber = 1.0 - smoothstep(0.57,0.59,y);
	float inside = (1.0 - smoothstep(-aa,aa,wall)) * chamber;
	float edge = line(wall,0.009,aa) * chamber;
	float rim = pow(clamp(x/radius,0.0,1.0),4.0);
	float reflection = line(p.x/radius+0.73,0.055,0.055) + line(p.x/radius-0.84,0.018,0.035);
	vec3 color = mix(lapis,vec3(0.55,0.87,1.1),0.42*rim + 0.7*reflection);
	float alpha = inside*(0.25+0.32*rim+0.29*reflection);

	// Sand drains into a funnel in one chamber and forms a cone in the other.
	float flow_y = p.y * spin;
	float funnel = 0.34 + 0.12 * smoothstep(0.0,0.21,x);
	float mound = 0.30 + 0.23 * min(x / 0.40, 1.0);
	float sandline = flow_y < 0.0 ? funnel : mound;
	float sand = smoothstep(sandline-aa,sandline+aa,y) * inside;
	float sparkle = hash(floor(p*170.0));
	float glint = smoothstep(0.97,1.0,sparkle) * (0.5+0.5*sin(TIME*5.0 + 90.0*p.x));
	vec3 dune = mix(bronze,gold,0.42+0.4*(1.0-rim)+0.19*sparkle);
	dune += sun * (glint + 0.45*line(y-sandline,0.009,aa));
	color = mix(color,dune,sand);
	alpha += sand;

	// Broad gold fronts sweep through the waist. Their points lead the flow
	// and their amber tails taper away against the dark crystal.
	float width = 0.09 + 0.16 * smoothstep(0.0,0.39,y);
	float across = x / width;
	float channel = inside * (1.0 - sand);
	float stream = (1.0 - smoothstep(0.72,1.0,across)) * channel;
	float offset = flow_time * 0.56 - flow_y - x * 0.67;
	float tail = fract(offset / 0.38 + 0.13);
	float head = 1.0 - smoothstep(0.04,0.19,abs(tail - 0.18));
	float wake = (1.0 - smoothstep(0.16,0.81,tail)) * smoothstep(0.0,0.12,tail);
	float motion = grains(vec2(p.x,flow_y),0.59,25.0) + grains(vec2(p.x,flow_y),0.71,49.0);
	float flecks = motion * channel * (0.5 + 0.5*clarity);
	color = mix(color,lapis,0.8*stream);
	alpha += 0.51*stream;
	float spray = clamp(stream*(head + 0.64*wake) + flecks,0.0,1.0);
	color = mix(color, gold*(0.7+wake) + sun*(head+motion)*0.72, spray);
	alpha += spray;

	// Fluted uprights, gold collars and two engraved, elliptical caps.
	float pillar = line(x-0.49,0.02,aa) * (1.0-smoothstep(0.53,0.59,y));
	float bevel = line(x-0.483,0.005,aa)*pillar;
	float collar = line(x-0.49,0.034,aa)*max(line(y-0.485,0.024,aa),line(y,0.045,aa));
	float cap_y = y + 0.055 * pow(min(x/0.57,1.0),2.0);
	float cap = line(cap_y-0.645,0.07,aa)*(1.0-smoothstep(0.53,0.55,x));
	float trim = max(line(cap_y-0.576,0.014,aa),line(cap_y-0.716,0.013,aa))*(1.0-smoothstep(0.55,0.58,x));
	float etched = line(abs(fract(x*9.0)-0.5)*0.10 + abs(cap_y-0.645)-0.043,0.007,aa)*cap;
	float metal = max(max(cap,trim),max(collar,pillar));
	color = mix(color,mix(bronze,gold,0.48+0.37*cos(x*18.0)),metal);
	color = mix(color,lapis,cap*0.82);
	float highlights = max(max(edge,trim),max(etched,max(collar,bevel)));
	color = mix(color,mix(gold,sun,0.45+0.4*cos(x*25.0)),highlights);
	alpha += metal + highlights;

	// Winged solar seals with a turquoise centre.
	float disc = length(vec2(p.x,cap_y-0.646));
	float wings = line(cap_y-0.662+x*0.22,0.026,aa) * (1.0-smoothstep(0.17,0.27,x));
	float seal = 1.0-smoothstep(0.082-aa,0.082+aa,disc);
	color = mix(color,gold,wings);
	color = mix(color,mix(vec3(0.015,0.33,0.39),sun,smoothstep(0.048,0.061,disc)),seal);
	color += sun*line(disc,0.021,aa);
	alpha += seal + wings;
	float aura = exp(-abs(wall)*11.0)*chamber + exp(-abs(cap_y-0.644)*14.0)*(1.0-smoothstep(0.5,0.7,x));
	color += gold*(power*(0.14*aura+highlights*0.55)+0.06*aura);
	ALBEDO = color * 0.68;
	ALPHA = opacity * clamp(alpha + aura*(0.13+power*0.45),0.0,1.0);
}
