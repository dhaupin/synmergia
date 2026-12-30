### Changed

- **World look round 1: real atmosphere sky, AgX look and scanned CC0 ground (T139-SYN-QW7RM).**
  The sky dome now integrates single-scattering Rayleigh + Mie atmosphere lit by the clock's
  sun; the sun arc runs east at dawn, high south at noon, west at dusk and drives the key
  light's colour and energy; the live moon paints a silver sky glow; depth + height fog, AgX
  tonemap with clock exposure, a light colour grade, and SSAO + SSIL on the HIGH tier only
  (`GraphicsService` reports the SSIL law beside SSAO). The seven terrain slots now use
  scanned CC0 sets (ambientCG Grass007; Poly Haven brown_mud_dry, rock_face_03, sand_01,
  forest_leaves_02, rocks_ground_02, snow_02) resampled to 512 px, credited in `CREDITS.md`;
  the splat law and biome tints are unchanged. No grass yet.
