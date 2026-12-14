@tool
@icon("res://addons/retro_iso/icons/sprite_set.svg")
class_name IsoSpriteSet
extends Resource
## Baked multi-direction, multi-action, multi-layer sprite data.
##
## Produced by the RetroIso baker from a Blender render manifest. Frames are
## trimmed to their opaque bounds and packed into atlas pages that are
## embedded in the resource (lossless), so a .res file is self-contained.
##
## Layers are the paperdoll parts rendered on the same rig (body, sword,
## axe, ...). The special layer "_shadow" holds the separate shadow pass.

const SHADOW_LAYER := "_shadow"
const INTS_PER_FRAME := 7  # page, rx, ry, rw, rh, ox, oy

@export var directions: int = 8
## Size of the original (untrimmed) render, in pixels.
@export var frame_size: Vector2i = Vector2i(128, 128)
## Pixel in the untrimmed frame where the ground origin (the actor's feet)
## projects. Drawing puts this pixel on the node's position.
@export var anchor: Vector2 = Vector2(64, 96)
@export var layers: PackedStringArray = PackedStringArray()
## action name -> { "fps": float, "loop": bool, "frames": int }
@export var actions: Dictionary = {}
## "layer|action" -> PackedInt32Array, direction-major, INTS_PER_FRAME each.
@export var frames: Dictionary = {}
@export var pages: Array[Texture2D] = []
## Optional free-form metadata copied from the manifest.
@export var meta: Dictionary = {}


func has_action(action: StringName) -> bool:
	return actions.has(String(action))


func has_layer(layer: String) -> bool:
	if layer in layers:
		return true
	for key in frames:
		if String(key).begins_with(layer + "|"):
			return true
	return false


func get_frame_count(action: StringName) -> int:
	var a: Dictionary = actions.get(String(action), {})
	return int(a.get("frames", 0))


func get_fps(action: StringName) -> float:
	var a: Dictionary = actions.get(String(action), {})
	return float(a.get("fps", 10.0))


func is_looping(action: StringName) -> bool:
	var a: Dictionary = actions.get(String(action), {})
	return bool(a.get("loop", true))


## Returns false if there is no such frame. Otherwise fills [param out] with
## "texture", "region" (Rect2) and "offset" (Vector2, top-left of the region
## relative to the anchor).
func get_frame(layer: String, action: StringName, dir: int, frame: int, out: Dictionary) -> bool:
	var key := layer + "|" + String(action)
	if not frames.has(key):
		return false
	var data: PackedInt32Array = frames[key]
	var n := get_frame_count(action)
	if n <= 0:
		return false
	dir = posmod(dir, maxi(directions, 1))
	frame = clampi(frame, 0, n - 1)
	var base := (dir * n + frame) * INTS_PER_FRAME
	if base + INTS_PER_FRAME > data.size():
		return false
	var page := data[base]
	if page < 0 or page >= pages.size() or data[base + 3] <= 0:
		return false
	out["texture"] = pages[page]
	out["region"] = Rect2(data[base + 1], data[base + 2], data[base + 3], data[base + 4])
	out["offset"] = Vector2(data[base + 5], data[base + 6]) - anchor
	return true
