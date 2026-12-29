shader_type spatial;

uniform sampler2D grain : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 rock;
varying vec3 weight;

float strata_noise(vec2 v) {
	vec2 p = floor(v);
	vec2 f = smoothstep(vec2(0.0), vec2(1.0), fract(v));
	vec4 h = fract(sin(dot(p,vec2(127.1,311.7)) + vec4(0.0,127.1,311.7,438.8))*43758.54);
	return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y);
}

void vertex() {
	rock = VERTEX;
	weight = pow(abs(NORMAL),vec3(4.0));
}

void fragment() {
	vec3 w = weight / max(dot(weight,vec3(1.0)),0.001);
	vec3 p = rock * 0.085;
	float noise = dot(w,vec3(texture(grain,p.yz).r,texture(grain,p.xz).r,texture(grain,p.xy).r));
	vec2 face = vec2(rock.x + rock.z, rock.y);
	float pattern = strata_noise(face*0.21) + 0.5*strata_noise(face*0.65) + 0.23*strata_noise(face*2.2);
	float vein = rock.y*0.51 + 0.13*rock.x + pattern*0.55 + noise*0.3;
	float fracture = smoothstep(0.0,0.085,abs(fract(vein)-0.5));
	vec3 stone = mix(vec3(0.055,0.039,0.034),vec3(0.43,0.32,0.25),clamp(noise*0.8+pattern*0.39,0.0,1.0));
	ALBEDO = stone * (0.72+0.28*fracture) * COLOR.rgb;
	ROUGHNESS = 0.94;
}
