shader_type spatial;
render_mode cull_disabled;

// Same surface pass as the rest of the glider, including dust and suit damage.
#include "glider_sand.gdshaderinc"
#include "rider_motion.gdshaderinc"

void vertex() {
	VERTEX += rider_offset(VERTEX_ID, mat3(MODEL_MATRIX), fabric);
}
