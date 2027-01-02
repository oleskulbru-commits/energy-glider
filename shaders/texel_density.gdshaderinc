// Surface detail, in texels per metre. Keep in sync with materials/texel_density.gd.
// Uniform defaults in Godot shaders need a literal after preprocessing.
#define WORLD_TEXELS_PER_M 25.6
const float PROP_TEXELS_PER_M = WORLD_TEXELS_PER_M * 2.0;
