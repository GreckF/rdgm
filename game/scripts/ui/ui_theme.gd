class_name UITheme
extends RefCounted
## A late-90s RPG look generated in code: riveted dark iron frames, worn
## leather panels, bronze bevelled buttons, gold text. No image assets.

const GOLD := Color(0.93, 0.78, 0.45)
const GOLD_DK := Color(0.55, 0.42, 0.2)
const TEXT := Color(0.9, 0.86, 0.76)
const DIM := Color(0.6, 0.56, 0.48)
const RED := Color(0.9, 0.25, 0.2)
const GREEN := Color(0.45, 0.85, 0.4)
const PINK := Color(1.0, 0.55, 0.72)
const SYS := Color(1.0, 0.84, 0.35)

static var _theme: Theme
static var _font: Font


static func font() -> Font:
	if _font == null:
		_font = load("res://assets/fonts/fusion_pixel_12.woff2")
		if _font is FontFile:
			(_font as FontFile).antialiasing = TextServer.FONT_ANTIALIASING_NONE
			(_font as FontFile).hinting = TextServer.HINTING_NONE
			(_font as FontFile).subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	return _font


## Multiplier for text drawn in the world (names over cars, damage
## numbers) so it stays readable when the world is shrunk onto a phone.
## Set by GameUI from the screen size; 1.0 on desktop.
static var world_text := 1.0


## A world-space font size scaled for the current screen.
static func wfs(px: int) -> int:
	return int(roundf(px * world_text))


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font()
	t.default_font_size = 12
	var frame := frame_box(_frame_image(48, Color(0.11, 0.095, 0.08), true), 14)
	var inset := frame_box(_inset_image(24), 6)
	var btn := frame_box(_button_image(24, Color(0.36, 0.27, 0.16)), 6)
	var btn_h := frame_box(_button_image(24, Color(0.48, 0.36, 0.19)), 6)
	var btn_p := frame_box(_button_image(24, Color(0.22, 0.16, 0.1), true), 6)
	var btn_d := frame_box(_button_image(24, Color(0.18, 0.17, 0.16)), 6)
	t.set_stylebox("panel", "Panel", frame)
	t.set_stylebox("panel", "PanelContainer", frame)
	t.set_stylebox("normal", "Button", btn)
	t.set_stylebox("hover", "Button", btn_h)
	t.set_stylebox("pressed", "Button", btn_p)
	t.set_stylebox("disabled", "Button", btn_d)
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_color("font_color", "Button", GOLD)
	t.set_color("font_hover_color", "Button", Color(1, 0.93, 0.7))
	t.set_color("font_pressed_color", "Button", Color(0.85, 0.7, 0.4))
	t.set_color("font_disabled_color", "Button", Color(0.45, 0.42, 0.38))
	t.set_constant("outline_size", "Button", 0)
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("normal", "RichTextLabel", StyleBoxEmpty.new())
	t.set_stylebox("normal", "LineEdit", inset)
	t.set_stylebox("focus", "LineEdit", inset)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_stylebox("panel", "ItemList", inset)
	t.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	t.set_stylebox("tab_selected", "TabBar", btn_h)
	t.set_stylebox("tab_unselected", "TabBar", btn)
	t.set_stylebox("tab_hovered", "TabBar", btn_h)
	t.set_color("font_selected_color", "TabBar", Color(1, 0.93, 0.7))
	t.set_color("font_unselected_color", "TabBar", GOLD_DK.lightened(0.3))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.07, 0.06)
	sb.border_color = GOLD_DK
	sb.set_border_width_all(1)
	t.set_stylebox("scroll", "VScrollBar", sb)
	var grab := StyleBoxFlat.new()
	grab.bg_color = GOLD_DK
	grab.set_content_margin_all(3)
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", grab)
	t.set_stylebox("grabber_pressed", "VScrollBar", grab)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.04, 0.035)
	bg.border_color = Color(0.3, 0.24, 0.15)
	bg.set_border_width_all(1)
	t.set_stylebox("background", "ProgressBar", bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.7, 0.15, 0.12)
	t.set_stylebox("fill", "ProgressBar", fill)
	t.set_constant("separation", "VBoxContainer", 3)
	t.set_constant("separation", "HBoxContainer", 4)
	t.set_stylebox("panel", "TooltipPanel", frame)
	_theme = t
	return t


static func frame_box(img: Image, margin: int) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = ImageTexture.create_from_image(img)
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin
	sb.content_margin_left = margin - 2
	sb.content_margin_right = margin - 2
	sb.content_margin_top = margin - 3
	sb.content_margin_bottom = margin - 3
	sb.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	sb.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	return sb


static func _noise(seed: int, freq: float) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed
	n.frequency = freq
	n.fractal_octaves = 3
	return n


## Dark iron frame with a bronze inner lip and four rivets, leather inside.
static func _frame_image(s: int, inside: Color, rivets: bool) -> Image:
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var n := _noise(7, 0.25)
	var n2 := _noise(11, 0.08)
	var b := 6   # iron rim
	for y in s:
		for x in s:
			var d := mini(mini(x, y), mini(s - 1 - x, s - 1 - y))
			var g := n.get_noise_2d(x, y) * 0.5 + 0.5
			var c: Color
			if d == 0:
				c = Color(0.02, 0.02, 0.02)
			elif d < b:
				# iron: lit top-left, dark bottom-right
				var lit := 0.32 if (x < s / 2 and y < s / 2 and (d == 1)) else 0.0
				var shade := 0.2 + g * 0.1 + lit
				if d == b - 1:
					shade *= 0.5
				c = Color(shade, shade * 0.97, shade * 0.93)
			elif d == b:
				c = Color(0.62, 0.48, 0.24) * (0.85 + g * 0.3)
			elif d == b + 1:
				c = Color(0.3, 0.22, 0.11)
			else:
				var l := n2.get_noise_2d(x, y) * 0.5 + 0.5
				c = inside * (0.8 + l * 0.35 + g * 0.08)
			c.a = 0.97 if d > b else 1.0
			img.set_pixel(x, y, c)
	if rivets:
		for p in [Vector2i(3, 3), Vector2i(s - 4, 3), Vector2i(3, s - 4), Vector2i(s - 4, s - 4)]:
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var v := 0.75 if (dx < 0 or dy < 0) else 0.35
					if dx == 0 and dy == 0:
						v = 0.55
					img.set_pixel(p.x + dx, p.y + dy, Color(v, v * 0.92, v * 0.8))
	return img


static func _inset_image(s: int) -> Image:
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var n := _noise(3, 0.3)
	for y in s:
		for x in s:
			var d := mini(mini(x, y), mini(s - 1 - x, s - 1 - y))
			var g := n.get_noise_2d(x, y) * 0.5 + 0.5
			var c := Color(0.045, 0.04, 0.035) * (0.9 + g * 0.3)
			if d == 0:
				c = Color(0.36, 0.28, 0.16) if (x == s - 1 or y == s - 1) else Color(0.0, 0.0, 0.0)
			elif d == 1:
				c = Color(0.02, 0.02, 0.02)
			c.a = 0.95
			img.set_pixel(x, y, c)
	return img


static func _button_image(s: int, base: Color, pressed := false) -> Image:
	var img := Image.create(s, s, false, Image.FORMAT_RGBA8)
	var n := _noise(5, 0.35)
	for y in s:
		for x in s:
			var d := mini(mini(x, y), mini(s - 1 - x, s - 1 - y))
			var g := n.get_noise_2d(x, y) * 0.5 + 0.5
			var c := base * (0.85 + g * 0.3)
			var top_left := x + y < s
			if d == 0:
				c = Color(0.03, 0.02, 0.01)
			elif d == 1 or d == 2:
				var hi := top_left != pressed
				c = base.lightened(0.35) if hi else base.darkened(0.55)
			c.a = 1.0
			img.set_pixel(x, y, c)
	return img


## A small label with the theme font and colour.
static func label(text: String, color: Color = TEXT, size := 12) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 0)
	return l


static func button(text: String, cb: Callable, min_w := 0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, 24)
	b.pressed.connect(func(): Sfx.play("ui_click", 0.6))
	b.pressed.connect(cb)
	return b
