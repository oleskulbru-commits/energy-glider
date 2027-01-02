#include "res://shaders/texel_density.gdshaderinc"

// The same receding brine left a high crust and a finer, lower rim
// on steel and concrete. Break the edges with material-scale grain.
float brine_rims(float y, float level, float grain_value) {
	float h = y - level + (grain_value - 0.5) * 0.19;
	float upper = 1.0 - smoothstep(0.025, 0.22, abs(h));
	float lower = 1.0 - smoothstep(0.015, 0.115, abs(h + 0.86));
	return max(upper, 0.64 * lower);
}

// Position and UV differentials avoid a tangent stream on the generated
// meshes. Use the continuous metre coordinates, even at a mip transition.
// Normal maps use +Y up, while the image V coordinate increases downwards.
vec3 mapped_normal(vec3 n, vec3 p, vec2 metres, vec2 slope) {
	vec2 dx = dFdx(metres);
	vec2 dy = dFdy(metres);
	vec3 dp = dFdx(p);
	vec3 dq = dFdy(p);
	vec3 t = dp * dy.y - dq * dx.y;
	vec3 b = dp * dy.x - dq * dx.x;
	float det = dx.x * dy.y - dy.x * dx.y;
	float scale = sign(det) * inversesqrt(max(1e-20, max(dot(t,t), dot(b,b))));
	vec3 detail = (t * slope.x + b * slope.y) * scale;
	return normalize(n + detail - n * dot(n,detail));
}
