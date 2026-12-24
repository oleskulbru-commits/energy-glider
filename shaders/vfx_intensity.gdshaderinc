// Gains relative to each effect's authored peak. Apply once to the layer
// that competes for attention. Use coverage for smoke or light for a glow,
// leaving the scene behind a refractive effect at its original exposure.
// Keep in sync with the CPU materials in scripts/vfx/vfx_intensity.gd.
const float VFX_RESIDUAL = 0.60;  // Lingering smoke, embers and wide halos
const float VFX_TRAIL = 0.72;     // Motion and sustained exhaust
const float VFX_DISCHARGE = 0.78; // Repeating muzzle and launch flashes
const float VFX_IMPACT = 0.88;    // A single hit or damage pulse
const float VFX_PEAK = 1.00;      // Ignition, critical hits and threat cores
