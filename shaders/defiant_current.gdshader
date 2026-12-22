shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform float charge;
uniform float pulse;
uniform float spin = 1.0;
uniform float flow_time;
uniform float clarity;
uniform float opacity = 1.0;

varying vec2 path;

void vertex() {
	float h = VERTEX.y / 42.0 + 0.5;
	float waist = pow(abs(h*2.0-1.0), 2.0);
	float sway = sin(6.0*h + flow_time*1.3);
	VERTEX.xz *= 0.58 + 0.27*waist + 0.14*h + 0.045*sin(15.0*h-flow_time*2.1);
	VERTEX.xz += vec2(sway,cos(7.0*h+flow_time*1.3)) * 1.55 * (1.0-waist);
	path = vec2(UV.x*spin,h);
}

float line(float d, float width) {
	float aa = max(fwidth(d)*0.5,0.0001);
	return 1.0-smoothstep(width-aa,width+aa,abs(d));
}

float hash(vec2 id) {
	return fract(sin(dot(id,vec2(17.37,81.53)))*15429.7);
}

// Stagger grains in lanes so bright heads leave a tapered wake as they orbit.
float sand(vec2 uv, vec2 cells, float speed) {
	float row = floor(uv.y*cells.y);
	vec2 q = vec2((uv.x-flow_time*speed)*cells.x + hash(vec2(row,2.0)),uv.y*cells.y);
	float seed = hash(floor(q));
	vec2 f = fract(q);
	float tail = 1.0-f.x;
	float w = abs(f.y-0.5) + tail*0.4;
	return smoothstep(0.38,0.94,seed)*(1.0-smoothstep(0.09,0.42,w));
}

void fragment() {
	float u = path.x;
	float h = path.y;
	float t = flow_time;
	float intensity = charge*(1.0+pulse*0.2*(1.0+sin(TIME*9.0)));
	vec3 gold = vec3(1.48,0.60,0.045);
	vec3 sun = vec3(2.9,1.84,0.55);
	vec3 amber = vec3(0.69,0.19,0.024);
	// Two braided streams rise together. Only their handedness changes.
	float turn = u-1.28*h-0.14*t+0.035*sin(12.0*h-2.1*t);
	float d = fract(turn*2.0+0.5)-0.5;
	float body = exp(-d*d*41.0);
	float filament = line(d-0.11,0.012)+line(d+0.105,0.008);
	float grit = sand(vec2(u,h-t*0.13),vec2(92.0,96.0),0.31);
	float sparks = sand(vec2(u,h-t*0.18),vec2(42.0,49.0),0.37);
	float dust = (grit+sparks)*(0.33+body*0.77);
	float wave = fract((u-t*0.39)*5.0);
	float lead = smoothstep(0.42,1.0,wave)*body;
	float front = FRONT_FACING ? 1.0 : 0.16;
	float fade = smoothstep(0.035,0.115,min(h,1.0-h));
	vec3 color = mix(amber,gold,body)+sun*(dust+filament*0.47+lead);
	float alpha = (0.035+body*0.68+filament*0.62+dust+lead)*fade;
	// Two engraved gold and lapis cuffs frame the sand.
	float y = abs(h-0.5);
	float cuff = line(y-0.446,0.027);
	float trim = line(y-0.474,0.005)+line(y-0.418,0.005)+line(y-0.495,0.0028);
	float a = abs(fract((u-t*0.06)*20.0)-0.5);
	float gem = a + abs(y-0.446)*17.5;
	float inlay = line(gem-0.35,0.055);
	vec3 enamel = mix(vec3(0.014,0.055,0.1),vec3(0.06,0.82,0.95),line(gem,0.14));
	color = mix(color,mix(enamel,sun,inlay),cuff);
	color = mix(color,sun,trim);
	color += gold*intensity*(0.19+body+trim);
	alpha = max(alpha,max(cuff,trim));
	ALBEDO = color*0.81;
	ALPHA = opacity*front*min(1.0,alpha*(0.88+0.12*clarity)+0.11*intensity);
}
