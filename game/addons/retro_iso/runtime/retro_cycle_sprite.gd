@tool
@icon("res://addons/retro_iso/icons/cycle.svg")
class_name RetroCycleSprite
extends Sprite2D
## Draws a ramp texture through a range of palette entries and rotates the
## range over time: palette-cycling fire, lava, water, glowing runes.
## The texture's R channel is the position along the range (0..1), so one
## texture works with every palette that defines [member range_name].
## Make ramp textures with [method RetroIsoBaker.make_ramp_image] (from any
## greyscale/rendered image) or procedurally with [method make_flame_texture].

const SHADER := preload("res://addons/retro_iso/shaders/palette_cycle.gdshader")
const SHADER_ADD := preload("res://addons/retro_iso/shaders/palette_cycle_add.gdshader")

@export var palette: RetroPalette:
	set(v): palette = v; _apply()
## Named range of the palette to use (see [member RetroPalette.ranges]).
## When the palette defines it, it overrides cycle_start / cycle_length.
@export var range_name := "fire":
	set(v): range_name = v; _apply()
@export_range(0, 255) var cycle_start := 240:
	set(v): cycle_start = v; _apply()
@export_range(0, 256) var cycle_length := 16:
	set(v): cycle_length = v; _apply()
## Palette steps per second (negative runs the other way).
@export var cycle_speed := 12.0
## Additive blending (glows, fireballs, sparks) instead of opaque.
@export var additive := false:
	set(v):
		additive = v
		if _mat:
			_mat.shader = SHADER_ADD if v else SHADER
## Ping-pong through the range instead of wrapping around.
@export var mirror := false:
	set(v): mirror = v; _apply()

var _mat: ShaderMaterial
var _offset := 0.0


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER_ADD if additive else SHADER
	material = _mat
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_apply()


func _apply() -> void:
	if not _mat:
		return
	var r := Vector2i(cycle_start, cycle_length)
	if palette:
		_mat.set_shader_parameter("palette_tex", palette.get_palette_texture())
		r = palette.get_range(range_name, r)
	_mat.set_shader_parameter("cycle_start", r.x)
	_mat.set_shader_parameter("cycle_length", r.y)
	_mat.set_shader_parameter("mirror", mirror)


func _process(delta: float) -> void:
	if not _mat:
		return
	_offset += delta * cycle_speed
	var n := palette.get_range(range_name, Vector2i(cycle_start, cycle_length)).y if palette else cycle_length
	var period := float(maxi(1, 2 * (n - 1) if mirror else n))
	_offset = fposmod(_offset, period)
	_mat.set_shader_parameter("offset", _offset)


## Procedural flame ramp texture: hot core near the base, noisy tongues
## above. Cycling the palette range then makes it flicker and rise.
## Procedural round glow / fireball ramp: hot centre, noisy rim.
static func make_orb_texture(size := 16, seed := 1) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.3
	var c := (size - 1) * 0.5
	for y in size:
		for x in size:
			var d := Vector2(x - c, y - c).length() / (size * 0.5)
			var heat := 1.0 - d + noise.get_noise_2d(x, y) * 0.25
			if heat <= 0.05:
				continue
			heat = clampf(heat * 1.4, 0.0, 1.0)
			img.set_pixel(x, y, Color(heat, heat, heat, 1.0))
	return ImageTexture.create_from_image(img)


static func make_flame_texture(w := 24, h := 40, seed := 1) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = seed
	noise.frequency = 0.09
	var detail := FastNoiseLite.new()
	detail.seed = seed + 17
	detail.frequency = 0.25
	for y in h:
		var v := 1.0 - (y + 0.5) / h                  # 0 bottom .. 1 top
		var half := pow(1.0 - v, 0.65) * 0.95          # body narrows upward
		var sway := noise.get_noise_1d(y * 1.3) * 0.45 * v
		for x in w:
			var u := (x + 0.5) / w * 2.0 - 1.0          # -1..1
			var shape := half - absf(u - sway) + detail.get_noise_2d(x * 1.0, y * 0.6) * 0.45 * v
			if shape <= 0.0:
				continue
			var heat := clampf(shape / maxf(half, 0.15) * 0.75 + (1.0 - v) * 0.35, 0.0, 1.0)
			img.set_pixel(x, y, Color(heat, heat, heat, 1.0))
	return ImageTexture.create_from_image(img)
