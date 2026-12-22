shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform float charge;
uniform float pulse;
uniform vec2 points[41];
uniform float progress;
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

// Trace one segment at a time. The old drawing dissolves behind the first
// strokes of the next cycle so there is no blank frame at the reset.
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float aa = max(fwidth(p.x),fwidth(p.y))*0.62;
	float cursor = progress*40.0;
	int current = min(39,int(cursor));
	vec2 pen = mix(points[current],points[current+1],fract(cursor));
	float ink = 4.0;
	float previous = 4.0;
	float jewels = 4.0;
	for (int i=0; i<40; i++) {
		if (i>current && progress>0.065) { break; }
		vec2 a = points[i];
		vec2 v = points[i+1]-a;
		float u = clamp(dot(p-a,v)/dot(v,v),0.0,1.0);
		vec2 delta = p-a-v*u;
		if (progress<0.065) { previous = min(previous,dot(delta,delta)); }
		if (i<=current) {
			if (i==current) { delta = p-a-v*min(u,fract(cursor)); }
			ink = min(ink,dot(delta,delta));
			if (i<32 && i%4==2) {
				vec2 q = abs(p-a);
				jewels = min(jewels,q.x+q.y);
			}
		}
	}
	float power = charge*(1.0+pulse*0.16*(1.0+sin(TIME*9.0)));
	float width = 0.014+0.004*clarity;
	float dist = sqrt(ink);
	float line = 1.0-smoothstep(width-aa,width+aa,dist);
	float echo = (1.0-smoothstep(width-aa,width+aa,sqrt(previous)))*(1.0-smoothstep(0.0,0.065,progress));
	float glow = exp(-dist*25.0);
	float gem = 1.0-smoothstep(0.049-aa,0.049+aa,jewels);
	vec2 q = abs(p-pen);
	float spark = exp(-length(q)*23.0) + exp(-min(q.x,q.y)*115.0-length(q)*13.0);
	vec3 amber = vec3(0.91,0.31,0.025);
	vec3 gold = vec3(2.0,1.04,0.23);
	vec3 color = mix(amber,gold,max(line,echo));
	color = mix(color,gold,gem);
	color = mix(color,vec3(0.05,0.76,0.82),1.0-smoothstep(0.021-aa,0.021+aa,jewels));
	ALBEDO = color + vec3(3.0,2.3,0.94)*spark + gold*power*glow;
	ALPHA = opacity*min(1.0,max(max(line,echo),gem)+glow*(0.36+0.46*power)+spark);
}
