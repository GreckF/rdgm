@tool
@icon("res://addons/retro_iso/icons/light.svg")
class_name RetroLight
extends Node2D
## A point light on the ground plane (its position is the spot on the floor
## it lights). Lights an ellipse squashed like the ground (2:1 for iso) with linear falloff - the radius is the
## horizontal half-width in pixels - which is then quantised into bands: the
## Diablo "light radius". Needs a [RetroScreen] in the scene.

const GROUP := &"retro_lights"

@export var enabled := true
@export_range(8.0, 1024.0) var radius := 160.0:
	set(v): radius = v; queue_redraw()
@export_range(0.0, 4.0) var energy := 1.0
@export var color := Color(1.0, 0.92, 0.8)
## 1 = linear falloff, >1 = tighter hot centre, <1 = flatter.
@export_range(0.25, 4.0) var falloff := 1.0
## Random flicker amount (0..1) for torches and fires.
@export_range(0.0, 1.0) var flicker := 0.0
@export_range(0.5, 30.0) var flicker_speed := 10.0

var _t := randf() * 100.0
var _noise := FastNoiseLite.new()


func _init() -> void:
	_noise.seed = randi()
	_noise.frequency = 1.0


func _enter_tree() -> void:
	add_to_group(GROUP)


func _process(delta: float) -> void:
	_t += delta * flicker_speed


func get_current_energy() -> float:
	if flicker <= 0.0:
		return energy
	return energy * (1.0 - flicker * 0.5 * (_noise.get_noise_1d(_t) + 1.0))


func _draw() -> void:
	if not Engine.is_editor_hint():
		return
	var pts := PackedVector2Array()
	for i in 49:
		var a := TAU * i / 48.0
		pts.append(Vector2(cos(a) * radius, sin(a) * radius * IsoMath.ground_squash))
	draw_polyline(pts, Color(color, 0.6), 1.0)
