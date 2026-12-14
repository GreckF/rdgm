class_name Orb
extends Control
## Diablo-style liquid orb drawn procedurally: bronze ring, glass sheen,
## sloshing fill level.

var color := Color(0.75, 0.08, 0.06)
var value := 1.0:
	set(v):
		value = clampf(v, 0.0, 1.0)
		queue_redraw()
var caption := ""
var label := ""
var invert := false   # fatigue: more is worse, still drawn as fill
var _t := 0.0

const R := 32.0


func _ready() -> void:
	custom_minimum_size = Vector2(R * 2 + 4, R * 2 + 14)
	size = custom_minimum_size
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(d: float) -> void:
	_t += d
	queue_redraw()


func _draw() -> void:
	var c := Vector2(R + 2, R + 2)
	draw_circle(c, R + 2, Color(0.05, 0.04, 0.03))
	draw_circle(c, R, Color(0.06, 0.04, 0.04))
	# liquid: horizontal scanlines clipped to the circle, wavy top
	var top := c.y + R - value * 2.0 * R
	for y in range(int(c.y - R), int(c.y + R) + 1):
		var fy := float(y)
		var dy := fy - c.y
		var half := sqrt(maxf(0.0, R * R - dy * dy))
		var x0 := c.x - half
		var x1 := c.x + half
		var wave := sin(_t * 2.0 + fy * 0.0) * 1.2
		if fy + 0.5 < top + wave:
			continue
		var depth := (fy - top) / (2.0 * R)
		var col := color.lightened(0.25 * (1.0 - clampf(depth * 3.0, 0.0, 1.0))) if fy < top + 3 + wave else color.darkened(0.15 + depth * 0.4)
		draw_line(Vector2(x0, fy), Vector2(x1, fy), col)
	# glass sheen
	draw_circle(c + Vector2(-R * 0.35, -R * 0.4), R * 0.22, Color(1, 1, 1, 0.12))
	draw_circle(c + Vector2(-R * 0.42, -R * 0.48), R * 0.09, Color(1, 1, 1, 0.25))
	# bronze ring
	draw_arc(c, R + 0.5, 0, TAU, 48, Color(0.55, 0.42, 0.2), 2.0)
	draw_arc(c, R + 2.5, PI, TAU, 24, Color(0.8, 0.65, 0.35), 1.0)
	draw_arc(c, R + 2.5, 0, PI, 24, Color(0.3, 0.22, 0.1), 1.0)
	var f := UITheme.font()
	if label != "":
		var w := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string_outline(f, c + Vector2(-w / 2, 5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color.BLACK)
		draw_string(f, c + Vector2(-w / 2, 5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.95, 0.85))
	if caption != "":
		var w2 := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string_outline(f, Vector2(c.x - w2 / 2, R * 2 + 14), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color.BLACK)
		draw_string(f, Vector2(c.x - w2 / 2, R * 2 + 14), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, UITheme.GOLD)
