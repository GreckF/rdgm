@tool
class_name RetroLighting
extends RefCounted
## Shared pieces of RetroIso's ground-projected lighting.
##
## Anything drawn with the retro_lit shader is lit by every [RetroLight]
## (data is passed through global shader uniforms that [RetroScreen]
## updates each frame). [IsoActor] and [IsoProp] use it automatically; give
## floors [code]RetroLighting.material(RetroLighting.Mode.GROUND)[/code]
## or the preset res://addons/retro_iso/materials/lit_ground.tres.

enum Mode { GROUND = 0, FOOT = 1, UNLIT = 2 }

## Loaded lazily (not preloaded) so the plugin can register the global
## uniforms before the shader is compiled for the first time.
const SHADER_PATH := "res://addons/retro_iso/shaders/retro_lit.gdshader"
const MAX_LIGHTS := 32

## name -> [project-settings type, RenderingServer type, default]
const GLOBALS := {
	"retro_light_data": ["sampler2D", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null],
	"retro_light_params": ["vec4", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(0, 8, 0.3, 1)],
	"retro_ambient": ["vec4", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(1, 1, 1, 0)],
	"retro_projection": ["vec4", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(2, 0, 0, 0)],
}

static var _shared := {}


static func shader() -> Shader:
	return load(SHADER_PATH)


## A material shared by every caller asking for the same mode.
static func material(mode: Mode) -> ShaderMaterial:
	if not _shared.has(mode):
		_shared[mode] = new_material(mode)
	return _shared[mode]


## A new material (use when you need a per-node fade or tint).
static func new_material(mode: Mode) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader()
	m.set_shader_parameter("light_mode", int(mode))
	return m


## Adds the global uniforms to Project Settings (editor; called by the plugin).
static func register_project_settings() -> bool:
	var changed := false
	for n: String in GLOBALS:
		var key := "shader_globals/" + n
		if not ProjectSettings.has_setting(key):
			var v = GLOBALS[n][2]
			ProjectSettings.set_setting(key, {"type": GLOBALS[n][0], "value": "" if v == null else v})
			changed = true
	return changed


## Makes sure the globals exist at runtime (for projects that never ran the
## plugin's registration). Must run before lit shaders are first drawn.
static func ensure_globals() -> void:
	if Engine.is_editor_hint():
		return
	for n: String in GLOBALS:
		# Declared globals already exist at runtime; only add missing ones.
		if not ProjectSettings.has_setting("shader_globals/" + n):
			var v = GLOBALS[n][2]
			if v == null:
				v = ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBAF))
			RenderingServer.global_shader_parameter_add(n, GLOBALS[n][1], v)
