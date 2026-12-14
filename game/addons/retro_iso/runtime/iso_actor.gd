@tool
@icon("res://addons/retro_iso/icons/actor.svg")
class_name IsoActor
extends Node2D
## An animated, multi-direction, paperdoll sprite drawn from [IsoSpriteSet]s.
##
## The node's position is the actor's feet (the ground anchor), so put actors
## under a y-sorted parent and they overlap correctly. Layers are drawn in
## the order: shadow, [member sprite_set] layers, then each of
## [member equipment]'s layers. Hide or show parts with
## [method set_layer_visible] to swap gear (Legend-of-Mir-style paperdoll).

signal animation_finished(action: StringName)
signal frame_changed(frame: int)

enum ShadowMode { DITHER, TRANSLUCENT, NONE }


@export var sprite_set: IsoSpriteSet:
	set(v): sprite_set = v; _reset_anim(); queue_redraw()
## Extra sprite sets rendered on the same rig (weapons, helmets...).
@export var equipment: Array[IsoSpriteSet] = []:
	set(v): equipment = v; queue_redraw()
## Layers not to draw (e.g. the weapons not currently equipped).
@export var hidden_layers: PackedStringArray = PackedStringArray():
	set(v): hidden_layers = v; queue_redraw()
@export var action: StringName = &"idle":
	set(v):
		if v != action:
			action = v
			_reset_anim()
		queue_redraw()
@export var direction: int = 2:
	set(v):
		var n := sprite_set.directions if sprite_set else 8
		var d := posmod(v, maxi(n, 1))
		if d != direction:
			direction = d
			queue_redraw()
@export var playing := true
@export_range(0.0, 8.0) var speed_scale := 1.0
@export var shadow_mode: ShadowMode = ShadowMode.DITHER:
	set(v): shadow_mode = v; _update_shadow()
@export_range(0.0, 1.0) var shadow_opacity := 0.5:
	set(v): shadow_opacity = v; _update_shadow()
## Animate while editing the scene.
@export var preview_in_editor := false
## Screen-door fade (0 = solid, 1 = gone): ghosts, dying monsters,
## teleports. Gives the actor its own material the first time it is used.
@export_range(0.0, 1.0) var fade := 0.0:
	set(v):
		fade = v
		if Engine.is_editor_hint():
			return
		if v > 0.0 and material == RetroLighting.material(RetroLighting.Mode.FOOT):
			material = RetroLighting.new_material(RetroLighting.Mode.FOOT)
		if material is ShaderMaterial:
			material.set_shader_parameter("fade", v)

var frame: int = 0:
	set(v):
		if v != frame:
			frame = v
			queue_redraw()
			frame_changed.emit(frame)

var _time := 0.0
var _shadow: Node2D
var _tmp := {}


func _ready() -> void:
	# Runtime only, so the editor never saves the default material into scenes.
	if material == null and not Engine.is_editor_hint():
		material = RetroLighting.material(RetroLighting.Mode.FOOT)
	_shadow = Node2D.new()
	_shadow.name = "Shadow"
	_shadow.show_behind_parent = true
	_shadow.draw.connect(_draw_shadow)
	add_child(_shadow, false, Node.INTERNAL_MODE_FRONT)
	_update_shadow()


## Plays [param new_action]. Restarts it only if [param restart] or it is a
## different action (or a finished one-shot).
func play(new_action: StringName, restart := false) -> void:
	if new_action != action:
		action = new_action  # setter resets the animation
	elif restart or not playing:
		_reset_anim()
	playing = true


func is_playing_action(a: StringName) -> bool:
	return playing and action == a


## Turns towards a screen-space vector (e.g. velocity).
func face(screen_vec: Vector2) -> void:
	if screen_vec.length_squared() > 0.0001:
		direction = IsoMath.direction_index(screen_vec, sprite_set.directions if sprite_set else 8)


func face_towards(global_point: Vector2) -> void:
	face(global_point - global_position)


func set_layer_visible(layer: String, visible_: bool) -> void:
	var h := hidden_layers
	if visible_:
		var i := h.find(layer)
		if i >= 0:
			h.remove_at(i)
	elif not layer in h:
		h.append(layer)
	hidden_layers = h


func is_layer_visible(layer: String) -> bool:
	return not layer in hidden_layers


func _reset_anim() -> void:
	_time = 0.0
	frame = 0


func _process(delta: float) -> void:
	if not sprite_set or not playing:
		return
	if Engine.is_editor_hint() and not preview_in_editor:
		return
	var n := sprite_set.get_frame_count(action)
	if n <= 0:
		return
	_time += delta * speed_scale * sprite_set.get_fps(action)
	var f := int(_time)
	if f >= n:
		if sprite_set.is_looping(action):
			_time = fmod(_time, float(n))
			f = int(_time)
		else:
			f = n - 1
			playing = false
			frame = f
			animation_finished.emit(action)
			return
	frame = f


func _draw_layer(s: IsoSpriteSet, layer: String, mod := Color.WHITE, target: CanvasItem = self) -> void:
	if not s.get_frame(layer, action, direction, frame, _tmp):
		return
	var region: Rect2 = _tmp["region"]
	target.draw_texture_rect_region(_tmp["texture"], Rect2(_tmp["offset"], region.size), region, mod)


func _draw() -> void:
	if not sprite_set:
		return
	for layer in sprite_set.layers:
		if not layer in hidden_layers:
			_draw_layer(sprite_set, layer)
	for e in equipment:
		if e:
			for layer in e.layers:
				if not layer in hidden_layers:
					_draw_layer(e, layer)
	if _shadow:
		_shadow.queue_redraw()


func _draw_shadow() -> void:
	if sprite_set and shadow_mode != ShadowMode.NONE:
		_draw_layer(sprite_set, IsoSpriteSet.SHADOW_LAYER, Color.WHITE, _shadow)


func _update_shadow() -> void:
	if not _shadow:
		return
	if shadow_mode == ShadowMode.DITHER:
		var m := RetroLighting.new_material(RetroLighting.Mode.UNLIT)
		m.set_shader_parameter("fade", 1.0 - shadow_opacity)
		_shadow.material = m
		_shadow.modulate = Color.WHITE
	else:
		_shadow.material = null
		_shadow.modulate = Color(1, 1, 1, shadow_opacity)
	_shadow.queue_redraw()
