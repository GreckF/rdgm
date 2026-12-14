@tool
@icon("res://addons/retro_iso/icons/screen.svg")
class_name RetroScreen
extends CanvasLayer
## The RetroIso "screen": owns the look of the whole frame.
##
## 1. Lighting: every frame it gathers the [RetroLight]s and publishes them
##    (plus ambient and banding settings) as global shader uniforms, which
##    the retro_lit shader on actors, props and floors reads. See
##    [RetroLighting].
## 2. Post-process: a full-screen pass on [member CanvasLayer.layer]
##    (default 50) that adds an optional ordered dither and snaps every pixel
##    onto [member palette] through its baked 3D LUT. Put your UI on a higher
##    layer to keep it out of the effect.
##
## Best with the project in "viewport" stretch mode at a low base resolution
## (Project > Tools > RetroIso: Configure Project), so it runs per game pixel.

const MAX_LIGHTS := 32
## Every RetroScreen joins this group, so game code can find it with
## get_tree().get_first_node_in_group(RetroScreen.GROUP).
const GROUP := &"retro_screen"
const SHADER := preload("res://addons/retro_iso/shaders/retro_post.gdshader")

@export var palette: RetroPalette:
	set(v):
		if palette and palette.changed.is_connected(_apply_palette):
			palette.changed.disconnect(_apply_palette)
		palette = v
		if palette:
			palette.changed.connect(_apply_palette)
		_apply_palette()

@export var palette_enabled := true:
	set(v): palette_enabled = v; _set_param("palette_enabled", v)
## Ordered (Bayer) dither before palette lookup. ~1 gives soft gradients.
@export_range(0.0, 4.0, 0.05) var dither_strength := 0.0:
	set(v): dither_strength = v; _set_param("dither_strength", v)

@export_group("Lighting")
@export var lighting_enabled := true
## Light level everywhere, before lights. Diablo-like dungeons: 0.05-0.2.
@export var ambient := Color(0.12, 0.12, 0.12)
## Number of discrete light levels (0 = smooth). Classic engines used ~16.
@export_range(0, 32) var light_bands := 8
## Dithers pixels across band edges (0 = hard bands).
@export_range(0.0, 1.0) var band_dither := 0.3
## Brightest allowed light level. 1.0 never over-brightens the art.
@export_range(0.5, 2.0) var max_light := 1.0

## sin(camera elevation) of your renders: 0.5 for 2:1 isometric, 0.667
## for a 48x32 oblique grid. Shapes light ellipses and direction picking.
@export_range(0.2, 1.0, 0.001) var ground_squash := 0.5:
	set(v):
		ground_squash = v
		IsoMath.ground_squash = v

@export_group("Screen")
@export_range(0.0, 1.0) var vignette := 0.0:
	set(v): vignette = v; _set_param("vignette", v)
@export_range(0.0, 1.0) var scanlines := 0.0:
	set(v): scanlines = v; _set_param("scanlines", v)
## Show the effect in the 2D editor (lights are not tracked there).
@export var preview_in_editor := false:
	set(v):
		preview_in_editor = v
		if _rect:
			_rect.visible = enabled_in_context()

var _rect: ColorRect
var _mat: ShaderMaterial
var _flash := Color(0, 0, 0, 0)
var _flash_tween: Tween
var _light_img := Image.create(RetroLighting.MAX_LIGHTS, 2, false, Image.FORMAT_RGBAF)
var _light_tex: ImageTexture


func _init() -> void:
	layer = 50


func _enter_tree() -> void:
	add_to_group(GROUP)
	RetroLighting.ensure_globals()
	IsoMath.ground_squash = ground_squash


func _exit_tree() -> void:
	if not Engine.is_editor_hint():
		RenderingServer.global_shader_parameter_set("retro_ambient", Vector4(1, 1, 1, 0))


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_rect = ColorRect.new()
	_rect.name = "RetroScreenRect"
	_rect.material = _mat
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_rect, false, Node.INTERNAL_MODE_FRONT)
	_rect.visible = enabled_in_context()
	for p in ["palette_enabled", "dither_strength", "vignette", "scanlines"]:
		_set_param(p, get(p))
	_apply_palette()


func enabled_in_context() -> bool:
	return preview_in_editor or not Engine.is_editor_hint()


func _set_param(p: String, v) -> void:
	if _mat:
		_mat.set_shader_parameter(p, v)


func _apply_palette() -> void:
	if not _mat:
		return
	if palette and palette.size() > 0:
		_mat.set_shader_parameter("lut", palette.get_lut_texture())
		_mat.set_shader_parameter("palette_tex", palette.get_palette_texture())
		_mat.set_shader_parameter("palette_enabled", palette_enabled)
	else:
		_mat.set_shader_parameter("palette_enabled", false)


## Full-screen colour flash (hit, level-up...). Fades out over [param time].
func flash(color: Color, amount := 0.6, time := 0.25) -> void:
	if _flash_tween:
		_flash_tween.kill()
	_flash = Color(color.r, color.g, color.b, amount)
	_flash_tween = create_tween()
	_flash_tween.tween_property(self, "_flash:a", 0.0, time)


func _process(_delta: float) -> void:
	if _mat and _rect.visible:
		_set_param("screen_size", get_viewport().get_visible_rect().size)
		_set_param("flash", Vector4(_flash.r, _flash.g, _flash.b, _flash.a))
	if not Engine.is_editor_hint():
		_update_lights()


func _update_lights() -> void:
	var on := 1.0 if lighting_enabled else 0.0
	RenderingServer.global_shader_parameter_set("retro_ambient", Vector4(ambient.r, ambient.g, ambient.b, on))
	RenderingServer.global_shader_parameter_set("retro_projection", Vector4(1.0 / ground_squash, 0, 0, 0))
	if not lighting_enabled:
		return
	var vp := get_viewport()
	var view := vp.get_visible_rect()
	var to_screen := vp.get_canvas_transform()
	var centre := view.size * 0.5
	var found := []
	for n in get_tree().get_nodes_in_group(RetroLight.GROUP):
		var l := n as RetroLight
		if l == null or not l.enabled or not l.is_visible_in_tree() or l.get_viewport() != vp:
			continue
		var gp := l.global_position
		var r := l.radius * l.global_scale.x
		var sp := to_screen * gp
		var sr := r * to_screen.get_scale().x
		# Cull lights whose ground ellipse (plus some height for tall sprites)
		# is entirely off screen.
		if sp.x + sr < 0 or sp.x - sr > view.size.x or sp.y + sr < 0 or sp.y - sr * ground_squash > view.size.y:
			continue
		found.append([sp.distance_squared_to(centre), gp, r, l])
	found.sort_custom(func(a, b): return a[0] < b[0])
	var count := mini(found.size(), RetroLighting.MAX_LIGHTS)
	for i in count:
		var l: RetroLight = found[i][3]
		var p: Vector2 = found[i][1]
		_light_img.set_pixel(i, 0, Color(p.x, p.y, found[i][2], l.get_current_energy()))
		_light_img.set_pixel(i, 1, Color(l.color.r, l.color.g, l.color.b, l.falloff))
	if _light_tex == null:
		_light_tex = ImageTexture.create_from_image(_light_img)
	else:
		_light_tex.update(_light_img)
	RenderingServer.global_shader_parameter_set("retro_light_data", _light_tex)
	RenderingServer.global_shader_parameter_set("retro_light_params", Vector4(count, light_bands, band_dither, max_light))
