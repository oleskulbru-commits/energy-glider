shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform float charge;
uniform float pulse;
uniform float direction = 1.0;
uniform float flow_time;
uniform float speed = 1.0;
uniform float lanes = 24.0;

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



// A bright leading grain and a tapered wake travel on each radial path.
float embers(float turn, float r, float count, float rate, float width, float aa) {
	float lane = floor(turn*count);
	float seed = fract(sin(lane*73.79+count)*3217.83);
	float cross_dist = abs(fract(turn*count)-0.5)*TAU*r/count;
	float age = fract(flow_time*speed*rate*(0.8+0.4*seed)+seed);
	float head = 0.665 + direction*(age-0.5)*0.65;
	float tail = (head-r)*direction;
	float taper = 1.0-smoothstep(0.0,0.17,tail);
	float streak = line(cross_dist,width*0.49*taper,aa)*smoothstep(-aa,aa,tail)*taper;
	float grain = line(length(vec2(cross_dist,tail)),width,aa);
	return max(grain,streak)*smoothstep(0.0,0.12,age)*(1.0-smoothstep(0.87,1.0,age));
}

void fragment() {
	vec2 p = UV*2.0-1.0;
	float aa = max(fwidth(p.x),fwidth(p.y))*0.65;
	float r = length(p);
	float a = atan(p.y,p.x+0.00001);
	float turn = a/TAU+0.5;
	float t = flow_time;
	float power = charge*(1.0+0.17*pulse*(1.0+sin(9.0*t)));
	vec3 amber = vec3(0.83,0.28,0.018);
	vec3 gold = vec3(1.75,0.82,0.085);
	vec3 white_gold = vec3(3.0,2.0,0.66);

	// A dark glass heart encircled by a turbulent, molten corona.
	float flame = 0.5+0.24*sin(13.0*a+1.6*t)+0.16*sin(31.0*a-3.0*t)+0.10*sin(67.0*a+t);
	float edge = 0.342+0.022*flame;
	float disc = 1.0-smoothstep(edge-aa,edge+aa,r);
	float rim = line(r-edge,0.014,aa);
	float corona = exp(-abs(r-edge)*(11.0+14.0*flame));
	float flare = smoothstep(0.27,0.36,r)*exp(-abs(r-edge)*8.0)*pow(flame,3.0);
	vec3 core = mix(vec3(0.025,0.008,0.035),amber,smoothstep(0.21,0.38,r));
	float sun = line(r,0.036,aa) + line(r-0.081,0.006,aa);
	float rays = line(sin(6.0*a),0.12,aa*13.0)*line(r-0.125,0.021,aa);
	vec3 color = mix(amber,core,disc)+gold*(sun+rays+corona*0.54)+white_gold*(rim+flare);
	float alpha = max(disc*0.94,corona+flare+rim);

	// Thin orbital tracery and four tumbling golden fragments.
	float orbit = fract(4.0*turn-0.31*t)-0.5;
	vec2 q = vec2(orbit*0.81,r-0.49);
	float gem = abs(q.x)+abs(q.y)*0.69;
	float facets = line(gem,0.042,aa);
	float arc = line(r-0.49,0.004,aa)*smoothstep(0.05,0.16,abs(orbit));
	color = mix(color,white_gold,facets+arc*0.42);
	alpha = max(alpha,max(facets,arc*0.76));

	float sparks = embers(turn,r,lanes,0.75,0.019,aa);
	float dust = embers(fract(turn+0.137),r,lanes*2.0,0.58,0.008,aa);
	float flow = max(sparks,dust*(0.32+0.45*clarity));
	color = mix(color,white_gold,flow)+gold*power*(0.18+corona);
	alpha = max(alpha,flow*(0.84+0.16*clarity));
	ALBEDO = color;
	ALPHA = opacity*min(1.0,alpha+power*0.37*exp(-abs(r-0.38)*5.0))*(1.0-smoothstep(0.94,1.0,r));
}
