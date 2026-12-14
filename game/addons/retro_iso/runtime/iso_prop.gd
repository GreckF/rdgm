@tool
@icon("res://addons/retro_iso/icons/prop.svg")
class_name IsoProp
extends Node2D
## A static (or looping) sprite from an [IsoSpriteSet] - pillars, walls,
## barrels, trees. Optionally becomes see-through with a screen-door dither
## when an occlusion target (any node in group "retro_occlusion_targets",
## e.g. the player) walks behind it, like the walls in Diablo II.

const TARGET_GROUP := &"retro_occlusion_targets"

@export var sprite_set: IsoSpriteSet:
	set(v): sprite_set = v; queue_redraw(); _update_shadow()
## Layer to draw ("" = every layer of the set).
@export var layer := "":
	set(v): layer = v; queue_redraw(); _update_shadow()
@export var action: StringName = &"static":
	set(v): action = v; queue_redraw()
@export var direction := 0:
	set(v): direction = v; queue_redraw()
@export var frame := 0:
	set(v): frame = v; queue_redraw()

## Opacity of the ground shadow (the set's "_shadow" layer, rendered with
## "shadow": true), 0 = none. It is a child placed at the sprite's top edge,
## so in a y-sorted world it is drawn under anyone standing in it.
@export_range(0.0, 1.0) var shadow_opacity := 0.42:
	set(v): shadow_opacity = v; _update_shadow()

@export_group("Occlusion")
@export var occlusion_fade := true
## Fraction of pixels removed when something is behind (0.5 = checkerboard).
@export_range(0.0, 1.0) var fade_amount := 0.5
@export_range(0.01, 2.0) var fade_time := 0.15
## Extra margin (pixels) around the sprite bounds for the behind-test.
@export var occlusion_margin := Vector2(4, 4)

var _mat: ShaderMaterial
var _fade := 0.0
var _tmp := {}
var _shadow: Node2D


func _ready() -> void:
	# Runtime only, so the editor never saves the default material into scenes.
	if material == null and not Engine.is_editor_hint():
		material = RetroLighting.new_material(RetroLighting.Mode.FOOT)
	_mat = material as ShaderMaterial
	_update_shadow()


func _update_shadow() -> void:
	if not is_inside_tree():
		return
	var has := sprite_set != null and shadow_opacity > 0.0 \
			and sprite_set.get_frame(IsoSpriteSet.SHADOW_LAYER, action, direction, frame, _tmp)
	if not has:
		if _shadow:
			_shadow.queue_free()
			_shadow = null
		return
	if not _shadow:
		_shadow = Node2D.new()
		_shadow.draw.connect(_draw_shadow)
		add_child(_shadow, false, Node.INTERNAL_MODE_FRONT)
		y_sort_enabled = true
	_shadow.position = Vector2(0, minf(0.0, get_sprite_rect().position.y))
	_shadow.modulate = Color(1, 1, 1, shadow_opacity)
	_shadow.queue_redraw()


func _draw_shadow() -> void:
	if sprite_set and sprite_set.get_frame(IsoSpriteSet.SHADOW_LAYER, action, direction, frame, _tmp):
		var region: Rect2 = _tmp["region"]
		_shadow.draw_texture_rect_region(_tmp["texture"], Rect2(_tmp["offset"] - _shadow.position, region.size), region)


func get_sprite_rect() -> Rect2:
	var r := Rect2()
	var first := true
	if not sprite_set:
		return r
	for l in _layers():
		if sprite_set.get_frame(l, action, direction, frame, _tmp):
			var rr := Rect2(_tmp["offset"], _tmp["region"].size)
			r = rr if first else r.merge(rr)
			first = false
	return r


func _layers() -> PackedStringArray:
	return PackedStringArray([layer]) if layer != "" else sprite_set.layers


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not occlusion_fade or not _mat or _mat.shader == null or _mat.shader.resource_path != RetroLighting.SHADER_PATH:
		return
	var want := 0.0
	var rect := get_sprite_rect().grow_individual(occlusion_margin.x, occlusion_margin.y, occlusion_margin.x, 0)
	rect.position += global_position
	for t in get_tree().get_nodes_in_group(TARGET_GROUP):
		var n := t as Node2D
		if n and n.global_position.y < global_position.y and rect.has_point(n.global_position + Vector2(0, -16)):
			want = fade_amount
			break
	_fade = move_toward(_fade, want, delta * fade_amount / fade_time)
	_mat.set_shader_parameter("fade", _fade)


func _draw() -> void:
	if not sprite_set:
		return
	for l in _layers():
		if sprite_set.get_frame(l, action, direction, frame, _tmp):
			var region: Rect2 = _tmp["region"]
			draw_texture_rect_region(_tmp["texture"], Rect2(_tmp["offset"], region.size), region)
