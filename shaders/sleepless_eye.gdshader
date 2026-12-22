shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform float charge;
uniform float pulse;
uniform float blink;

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


void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float aa = max(fwidth(p.x), fwidth(p.y)) * 0.65;
	p.x += (sin(p.y * 32.0 + TIME * 2.4) + sin(p.y * 54.0 - TIME * 1.9)) * mix(0.004,0.0006,clarity);
	float power = charge * (1.0 + 0.16 * pulse * (1.0 + sin(TIME * 9.0)));
	vec3 gold = vec3(1.13, 0.51, 0.06);
	vec3 sun = vec3(2.2, 1.48, 0.46);
	vec3 ink = vec3(0.006, 0.013, 0.034);
	vec3 blue = vec3(0.01, 0.49, 0.56);
	float x = abs(p.x);
	float r = length(p);
	float angle = atan(p.y, p.x + 0.00001);

	// An interrupted solar crown with alternating rays and a floating keystone.
	float top = 1.0 - smoothstep(-0.34,-0.28,p.y);
	float arc = max(line(r-0.57,0.009,aa),line(r-0.605,0.005,aa));
	float ray = abs(fract(angle * 40.0 / TAU) - 0.5);
	float tips = 0.737 + 0.054 * cos(angle*20.0);
	float rays = line(ray,0.053,aa*5.0) * smoothstep(0.62,0.65,r) * (1.0-smoothstep(tips-aa,tips+aa,r));
	float crown = max(arc,rays) * top;
	float jewel = x + abs(p.y+0.682)*0.64;
	float seal = 1.0-smoothstep(0.089-aa,0.089+aa,jewel);
	vec3 color = mix(gold,blue,seal);
	color = mix(color,sun,line(jewel-0.081,0.011,aa));
	float alpha = max(crown,seal);

	// Lids close over the iris, meeting along a shallow curved lash.
	float span = 1.0 - smoothstep(0.695-aa,0.695+aa,x);
	float arch = max(0.0,1.0-pow(x/0.695,1.85));
	float lash = 0.08*arch - 0.04*p.x;
	float upper = lash - 0.405*arch*(1.0-blink);
	float lower = lash + 0.205*arch*(1.0-blink);
	float aperture = max(upper-p.y,p.y-lower);
	float inside = (1.0-smoothstep(-aa,aa,aperture))*span;
	vec3 sclera = mix(vec3(0.31,0.125,0.036),vec3(1.0,0.74,0.32),smoothstep(0.0,0.16,-aperture));
	float fibers = 0.12*sin(53.0*angle + r*32.0) + 0.09*cos(79.0*angle-r*19.0);
	vec3 iris = mix(blue,vec3(0.08,1.12,1.08),(1.0-smoothstep(0.11,0.24,r))+fibers);
	iris = mix(iris,ink,smoothstep(0.207,0.243,r));
	iris = mix(iris,ink,1.0-smoothstep(0.11-aa,0.11+aa,r));
	iris += gold * (line(r-0.25,0.011,aa)+0.55*line(r-0.116,0.006,aa));
	iris += sun * (1.0-smoothstep(0.025,0.043,length(p-vec2(-0.054,-0.064))));
	color = mix(color,mix(sclera,iris,1.0-smoothstep(0.26-aa,0.26+aa,r)),inside);
	alpha = max(alpha,inside);

	// Swept gold brows, black kohl and the hanging falcon marks.
	float brow = -0.21-0.23*arch-0.055*p.x;
	float sweep = 1.0-smoothstep(0.68,0.93,x);
	float kohl = max(line(p.y-upper,0.053,aa),line(p.y-lower,0.034,aa))*span;
	float trim = max(line(p.y-upper+0.043,0.013,aa),line(p.y-lower-0.03,0.012,aa))*span;
	float wing = line(p.y+0.04*p.x+0.42*(x-0.69),0.04*sweep,aa)*smoothstep(0.67,0.7,x)*sweep;
	float brow_line = line(p.y-brow,0.026*sweep,aa)*sweep;
	float drop = line(p.x+0.205+0.18*(p.y-0.3),0.045,aa)*smoothstep(0.27,0.32,p.y)*(1.0-smoothstep(0.33,0.68,p.y));
	float hook = line(p.y-0.48+0.12*cos((p.x-0.19)*7.0),0.022,aa)*smoothstep(0.11,0.18,p.x)*(1.0-smoothstep(0.57,0.67,p.x));
	vec2 curl = p-vec2(0.087,0.46);
	float arc_end = line(length(curl)-0.091,0.018,aa)*(1.0-smoothstep(0.015,0.07,curl.x-curl.y));
	float marks = max(max(drop,hook),arc_end);
	color = mix(color,ink,kohl);
	float metal = max(max(trim,wing),max(brow_line,marks));
	color = mix(color,mix(gold,sun,0.5+0.5*cos(12.0*p.x)),metal);
	alpha = max(alpha,max(kohl,metal));
	float glow = exp(-abs(aperture)*8.0)*sweep + exp(-abs(r-0.6)*12.0)*top;
	color += gold*(0.14+power*0.85)*glow + sun*metal*power*0.5;
	ALBEDO = color;
	ALPHA = opacity*min(1.0,alpha+glow*(0.15+0.36*power));
}
