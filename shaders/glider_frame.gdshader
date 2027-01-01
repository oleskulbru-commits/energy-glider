shader_type spatial;
render_mode cull_disabled;

#include "portrait_pixels.gdshaderinc"

#define GOGGLE_FRAME
uniform bool portrait_finish = false;
varying vec2 frame_mm;
varying vec3 frame_position;

void vertex() {
	frame_position = VERTEX - vec3(0.0, 9.70, 0.0);
	if (portrait_finish) {
		// Unwrap the scaled rim onto the hinges and strap in the same units as the head.
		vec3 mm = 1000.0 * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz),
				length(MODEL_MATRIX[2].xyz));
		vec2 arc = vec2(frame_position.x, max(0.0, 0.92 - frame_position.z)) * mm.xz;
		frame_mm = vec2(length(arc), frame_position.y * mm.y);
	}
}

// Measure depth from the curved eye socket so the seal, rim and lip stay
// continuous across UV seams. The lenses are a separate optical surface.
void frame_finish(vec3 p, inout vec3 colour, inout vec2 rm) {
	float x = abs(p.x);
	float rise = p.z - 0.836 + 0.16 * x + 1.22 * x * x + 1.92 * (p.y - 0.07) * (p.y - 0.07);
	float surround = smoothstep(0.036, 0.069, rise);
	float lip = smoothstep(0.082, 0.109, rise);
	vec3 graphite = vec3(0.049, 0.058, 0.072);
	vec3 shell = mix(vec3(0.011, 0.013, 0.018), graphite, surround);
	shell = mix(shell, vec3(0.135, 0.139, 0.138), lip * 0.88);
	float metal = mix(0.045, 0.68, surround);
	float rough = mix(0.805, 0.41, surround);
	// A lighter upper rim catches the portrait light above the matte seals.
	if (p.y > 0.144 && x < 0.344) {
		shell = mix(shell, vec3(0.156, 0.155, 0.146), surround * 0.49);
		metal = mix(metal, 0.76, surround);
	}
	if (x < 0.092 && p.y > 0.142 && p.z > 0.865) {
		shell = graphite;
		metal = 0.62;
		rough = 0.40;
	}
	if (p.z < 0.47 || (x > 0.376 && p.z < 0.59)) {
		shell = vec3(0.036, 0.03, 0.028);
		rough = 0.79;
		metal = 0.04;
	} else if (x > 0.356 && p.z >= 0.59) {
		bool pin = p.z > 0.696 || (p.z > 0.680 && x > 0.376);
		shell = pin ? vec3(0.258, 0.176, 0.092) : vec3(0.038, 0.042, 0.05);
		rough = pin ? 0.35 : 0.47;
		metal = pin ? 0.79 : 0.51;
	}
	// Keep the painted texel contrast and wear under the graphite finish.
	colour = shell * clamp(0.18 + 7.55 * colour.g, 0.55, 1.65);
	rm = vec2(clamp(rough + 0.78 * (rm.x - 0.45), 0.31, 0.88), metal);
}

// The gold fittings use vertex colours. Carry the same grain across those
// and the graphite with a narrow glint on the less rough cells.
void portrait_frame(vec2 mm, inout vec3 colour, inout vec2 rm) {
	float detail = portrait_detail(mm);
	vec2 cell = round(mm / CELL_MM);
	float grain = portrait_grain(cell);
	float sheen = round(sin(0.18 * cell.x - 1.16 * cell.y) + 0.68 * sin(0.43 * cell.x + 0.66 * cell.y));
	float fleck = 0.070 * grain + 0.088 * sheen;
	colour *= 1.0 + detail * fleck;
	rm.x -= 0.21 * detail * fleck;
}

#include "glider_sand.gdshaderinc"
