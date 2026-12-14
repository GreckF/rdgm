// Palette cycling. The texture is a "ramp" map: R = position along the
// cycled range (0 = first entry, 1 = last), so the same art works with any
// palette that defines the range. Each pixel shows palette entry
// cycle_start + (ramp position + offset) wrapped (or ping-ponged) inside the
// range - the classic way fire, lava and water were animated.
shader_type canvas_item;

#include "res://addons/retro_iso/shaders/palette_cycle.gdshaderinc"
