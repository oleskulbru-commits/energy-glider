shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_always;

uniform int motif = 0;
uniform int border = 0;
uniform float charge;
uniform float pulse;
uniform float clarity;
uniform float opacity = 1.0;
varying vec3 local;
varying vec3 face;

void vertex() {
	local = VERTEX;
	face = NORMAL;
}

float stroke(float d, float w) {
	float aa = max(0.001, fwidth(d)*0.55);
	return 1.0-smoothstep(w-aa,w+aa,abs(d));
}

// Symmetric silhouettes stay readable on either face of a turning pyramid.
float seal_art(vec2 p) {
	float x = abs(p.x);
	float y = p.y;
	float d = abs(x + abs(y)*0.60 - 1.9);
	if (motif == 1) { // Ankh
		float loop_dist = length(vec2(x,(y-1.65)*0.78))-1.12;
		float crossbar = max(x-1.92,abs(y-0.05));
		float stem = max(x,abs(y+1.45)-1.66);
		d = min(abs(loop_dist),min(crossbar,stem));
	} else if (motif == 2) { // Eye with a descending falcon mark
		float lid = abs(length(vec2(x,abs(y-0.25)+1.17))-2.60);
		float brow = max(abs(y-2.25+x*0.32),x-1.7);
		float mark = max(abs(p.x+0.60+0.27*(y+1.0)),abs(y+2.0)-0.9);
		d = min(min(lid,length(vec2(x,y-0.25))-0.36),min(brow,mark));
	} else if (motif == 3) { // Solar disc
		float r = length(p);
		float ray = min(min(x,abs(y)),abs(x-abs(y))*0.707);
		d = min(abs(r-1.06),max(ray,abs(r-2.18)-0.29));
	} else if (motif == 4) { // Winged scarab
		float shell = abs(length(vec2(x,y*0.59))-1.18);
		float split = max(x,abs(y+0.53)-1.28);
		float wing = max(abs(x-1.92+0.23*y),abs(y+0.42)-1.25);
		d = min(min(shell,split),min(wing,length(vec2(x,y-2.47))-0.27));
	} else if (motif == 5) { // Lotus
		float bud = abs(length(vec2(x+1.38,(y-0.84)*0.77))-2.13);
		float petal = max(abs(length(vec2(x+0.25,y-1.12))-2.51),abs(y+0.41)-0.96);
		float stalk = max(x,abs(y+2.15)-0.96);
		d = min(bud,min(petal,stalk));
	} else if (motif == 6) { // Djed pillar
		float bars = max(abs(mod(y+0.60,1.17)-0.585),max(x-1.6,abs(y-1.16)-1.43));
		float shaft = max(x,abs(y+0.15)-2.55);
		d = min(bars,min(shaft,max(x-1.58,abs(y+2.7))));
	} else if (motif == 7) { // Crescent and star
		float moon = max(length(vec2(x,y+0.28))-1.97,2.03-length(vec2(x,y-0.83)));
		d = min(moon,x+0.68*abs(y-1.55)-0.38);
	}
	return stroke(max(d,0.0),motif == 0 ? 0.26 : 0.32);
}

void fragment() {
	vec3 gold = vec3(1.45,0.62,0.075);
	vec3 light = vec3(2.4,1.5,0.42);
	vec3 lapis = vec3(0.012,0.09,0.14);
	float power = charge * (1.0 + 0.18*pulse*(1.0+sin(TIME*9.0)));
	float y = local.y;
	float x = abs(face.x)>0.5 ? local.z : local.x;
	float size = (15.0-y)*0.54;
	float shade = clamp(0.56 + dot(NORMAL,normalize(vec3(-0.85,0.6,0.18))) * 0.53,0.12,1.0);
	float edge = stroke(size-abs(x),0.23);
	float trim = 0.0;
	vec3 color;
	if (abs(face.y)>0.99) {
		// A solar disc and radiating inlaid rays on the underside.
		vec2 p = local.xz/max(size,0.01);
		float r = length(p);
		float a = atan(p.y,p.x+0.0001);
		float sun = 1.0-smoothstep(0.21,0.24,r);
		float rays = stroke(sin(a*12.0),0.23)*smoothstep(0.37,0.43,r)*(1.0-smoothstep(0.68,0.76,r));
		trim = max(max(stroke(r-0.32,0.021),stroke(r-0.83,0.017)),max(sun,rays));
		edge = stroke(max(abs(p.x),abs(p.y))-0.97,0.035);
		color = mix(lapis,gold*0.5,r*0.62);
	} else if (y < -10.5) {
		// All three plinths share one frieze, independent of the answer.
		vec2 q = vec2(fract(x/4.0)*4.0-2.0,y+13.0);
		float pattern = abs(q.x)+abs(q.y)-1.5;
		if (border == 1) {
			pattern = length(q)-1.15;
		} else if (border == 2) {
			pattern = abs(q.y+abs(q.x)-1.0)-0.53;
		} else if (border == 3) {
			pattern = max(abs(q.x),abs(q.y))-1.13;
		}
		trim = max(stroke(pattern,0.16),stroke(abs(y+13.0)-1.72,0.2));
		color = mix(lapis,vec3(0.02,0.83,0.85),stroke(length(q),0.32));
	} else if (y > 8.0) {
		color = gold*(0.6+shade);
		trim = max(stroke(y-8.45,0.25),stroke(y-9.2,0.09));
	} else {
		vec2 tile = vec2(x/3.8,(y+10.25)/1.92);
		tile.x += 0.5*mod(floor(tile.y),2.0);
		float noise = fract(sin(dot(floor(tile),vec2(37.7,16.9)))*1701.7);
		vec2 seam = abs(fract(tile)-0.5);
		float blocks = smoothstep(0.45,0.5,max(seam.x,seam.y));
		color = gold*(0.19+shade*0.66)*(0.78+0.22*noise)*(1.0-0.54*blocks);
		// Stepped lapis doorway with a matching seal on all four faces.
		float door = abs(x) + 0.75*floor((y+10.25)/2.2);
		float panel = (1.0-smoothstep(4.0,4.25,door))*(1.0-smoothstep(-0.3,0.0,y));
		color = mix(color,lapis,panel);
		trim = max(stroke(door-4.1,0.15)*step(y,0.0),seal_art(vec2(x,y+5.6)));
		trim = max(trim,max(stroke(y-6.75,0.22),stroke(y+10.0,0.21)));
	}
	float glint = pow(max(0.0,cos(0.48*y-TIME*2.4)),12.0);
	color = mix(color,light,max(trim,edge));
	color += gold*(0.11*glint+power*(0.28+0.75*max(trim,edge)));
	ALBEDO = color;
	ALPHA = opacity*(0.81+0.13*clarity+0.06*glint);
}
