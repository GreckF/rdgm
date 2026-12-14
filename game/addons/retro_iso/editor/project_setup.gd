@tool
extends RefCounted
## Project settings for crisp, pixel-perfect low-resolution 2D.


static func apply(base: Vector2i = Vector2i(640, 360), window_scale: int = 2) -> void:
	var s := {
		"display/window/size/viewport_width": base.x,
		"display/window/size/viewport_height": base.y,
		"display/window/size/window_width_override": base.x * window_scale,
		"display/window/size/window_height_override": base.y * window_scale,
		"display/window/stretch/mode": "viewport",
		"display/window/stretch/aspect": "keep",
		"display/window/stretch/scale_mode": "integer",
		"rendering/textures/canvas_textures/default_texture_filter": 0,  # Nearest
		"rendering/2d/snap/snap_2d_transforms_to_pixel": true,
		"rendering/2d/snap/snap_2d_vertices_to_pixel": true,
	}
	for k in s:
		ProjectSettings.set_setting(k, s[k])
	RetroLighting.register_project_settings()
	var err := ProjectSettings.save()
	if err == OK:
		print("RetroIso: project configured for %dx%d pixel-perfect rendering (restart the editor to see the new window size)." % [base.x, base.y])
	else:
		push_error("RetroIso: could not save project settings (%s)" % error_string(err))
