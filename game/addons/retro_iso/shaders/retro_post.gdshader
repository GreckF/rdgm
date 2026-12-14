// RetroIso full-screen post-process: ordered dither -> palette lookup
// through a baked 3D LUT -> optional flash / vignette / scanlines.
// Applied by RetroScreen on a ColorRect below your UI layer.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D screen_tex : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler3D lut : filter_nearest, repeat_disable;
uniform sampler2D palette_tex : filter_nearest, repeat_disable;

uniform bool palette_enabled = true;
uniform vec2 screen_size = vec2(640.0, 360.0);
uniform float dither_strength : hint_range(0.0, 4.0) = 0.0;
uniform vec4 flash = vec4(0.0);       // rgb + amount, e.g. damage flash
uniform float vignette : hint_range(0.0, 1.0) = 0.0;
uniform float scanlines : hint_range(0.0, 1.0) = 0.0;

float bayer4(vec2 p) {
	ivec2 q = ivec2(mod(p, 4.0));
	const float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
	                              3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return (m[q.y * 4 + q.x] + 0.5) / 16.0;
}

void fragment() {
	vec2 px = floor(SCREEN_UV * screen_size);
	vec3 c = texture(screen_tex, SCREEN_UV).rgb;
	c = mix(c, flash.rgb, flash.a);
	if (vignette > 0.0) {
		vec2 v = (SCREEN_UV - 0.5) * vec2(1.0, screen_size.y / screen_size.x) * 1.4;
		c *= 1.0 - vignette * smoothstep(0.25, 0.75, length(v));
	}
	if (palette_enabled) {
		c = clamp(c + (bayer4(px) - 0.5) * dither_strength * (1.0 / 16.0), 0.0, 1.0);
		float idx = texture(lut, c).r * 255.0;
		c = texelFetch(palette_tex, ivec2(int(idx + 0.5), 0), 0).rgb;
	}
	if (scanlines > 0.0 && mod(px.y, 2.0) >= 1.0) {
		c *= 1.0 - scanlines * 0.5;
	}
	COLOR = vec4(c, 1.0);
}
