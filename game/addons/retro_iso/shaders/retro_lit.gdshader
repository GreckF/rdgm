// RetroIso sprite/floor shader: ground-projected banded lighting + 1-bit
// alpha + screen-door fade. Light data comes from global uniforms that
// RetroScreen updates every frame (registered in Project Settings >
// Shader Globals by the plugin).
//
// light_mode 0 = GROUND: each pixel is lit where it lies (floors, decals).
// light_mode 1 = FOOT:   each pixel is lit at the node's ground line, like
//                        the classic engines lit a sprite by its tile, so a
//                        tall pillar is lit top to bottom by a light at its
//                        base. (Actors, props, walls.)
// light_mode 2 = UNLIT:  fullbright (shadows, UI-like world elements).
shader_type canvas_item;

global uniform sampler2D retro_light_data : filter_nearest, repeat_disable; // MAX x 2, RGBA float
global uniform vec4 retro_light_params; // x: count, y: bands (0 = smooth), z: band dither, w: max light
global uniform vec4 retro_ambient;      // rgb ambient, a: 1 = lighting enabled
global uniform vec4 retro_projection;   // x: 1 / ground squash (2 for 2:1 iso)

uniform int light_mode = 1;
uniform float fade : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
// FOOT mode samples the light at the pixel's x and the node's origin y.
// A wide object (an IsoSlicedProp building) instead sets one world point
// here: the whole object is lit alike, with no vertical light bands.
uniform bool use_foot_point = false;
uniform vec2 foot_point_world = vec2(0.0);

varying vec2 world_pos;
varying float foot_y;

float bayer4(vec2 p) {
	ivec2 q = ivec2(mod(p, 4.0));
	const float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
	                              3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[q.y * 4 + q.x] + 0.5) / 16.0;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	foot_y = MODEL_MATRIX[3].y;
}

void fragment() {
	// COLOR already holds texture * modulate in Godot 4 canvas shaders.
	vec4 c = COLOR * tint;
	float b = bayer4(floor(FRAGCOORD.xy));
	if (c.a < 0.5 || b < fade) {
		discard;
	}
	if (light_mode != 2 && retro_ambient.a > 0.5) {
		vec2 p = light_mode == 0 ? world_pos : (use_foot_point ? foot_point_world : vec2(world_pos.x, foot_y));
		vec3 l = retro_ambient.rgb;
		int count = int(retro_light_params.x);
		for (int i = 0; i < 32; i++) {
			if (i >= count) break;
			vec4 L = texelFetch(retro_light_data, ivec2(i, 0), 0);
			vec4 C = texelFetch(retro_light_data, ivec2(i, 1), 0);
			vec2 d = p - L.xy;
			d.y *= retro_projection.x;
			float t = clamp(1.0 - length(d) / max(L.z, 1.0), 0.0, 1.0);
			l += C.rgb * L.w * pow(t, C.a);
		}
		l = min(l, vec3(retro_light_params.w));
		float bands = retro_light_params.y;
		if (bands > 0.0) {
			l = floor(l * bands + (b - 0.5) * retro_light_params.z + 0.5) / bands;
		}
		c.rgb *= max(l, vec3(0.0));
	}
	COLOR = vec4(c.rgb, 1.0);
}
