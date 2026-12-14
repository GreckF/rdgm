// Shared body of palette_cycle.gdshader and palette_cycle_add.gdshader.
uniform sampler2D palette_tex : filter_nearest, repeat_disable;
uniform int cycle_start = 240;
uniform int cycle_length = 16;
uniform float offset = 0.0;
// Ping-pong through the range instead of wrapping (smoother for fire).
uniform bool mirror = false;

void fragment() {
	vec4 t = texture(TEXTURE, UV);  // raw texel (COLOR would include modulate)
	if (t.a < 0.5) {
		discard;
	}
	int n = max(cycle_length, 1);
	int k = int(t.r * float(n - 1) + 0.5) + int(floor(offset));
	if (mirror && n > 1) {
		int m = 2 * (n - 1);
		k = ((k % m) + m) % m;
		if (k >= n) { k = m - k; }
	} else {
		k = ((k % n) + n) % n;
	}
	COLOR = vec4(texelFetch(palette_tex, ivec2(cycle_start + k, 0), 0).rgb, 1.0);
}
