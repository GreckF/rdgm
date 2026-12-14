class_name TitleBackdrop
extends Control
## Title screen: a lone road vanishing into black fog, drawn in code.

var _t := 0.0


func _process(d: float) -> void:
	_t += d
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	draw_rect(Rect2(0, 0, w, h), Color(0.02, 0.02, 0.025))
	var o := Vector2(w * 0.3, h * 0.95)
	var q := func(a: float, b: float, l0: float, l1: float, c: Color) -> void:
		draw_colored_polygon(PackedVector2Array([o + RM.to_screen(a, l0), o + RM.to_screen(b, l0), o + RM.to_screen(b, l1), o + RM.to_screen(a, l1)]), c)
	for i in 30:
		var s0 := i * 2.0
		var fade := 1.0 - i / 30.0
		q.call(s0, s0 + 2.0, -4.7, 4.7, Color(0.16, 0.15, 0.14) * fade)
		q.call(s0, s0 + 2.0, -3.5, 3.5, Color(0.14, 0.14, 0.14) * fade)
		var dash := fmod(s0 + _t * 3.0, 8.0)
		if dash < 3.0:
			q.call(s0, s0 + 2.0, -0.06, 0.06, Color(0.6, 0.55, 0.35) * fade)
	# drifting fog
	for i in 40:
		var x := fmod(i * 97.0 + _t * (8 + i % 5), w + 200) - 100
		var y := fmod(i * 53.0, h)
		draw_circle(Vector2(x, y), 40 + (i % 7) * 8, Color(0.0, 0.0, 0.0, 0.25))
