@tool
@icon("res://addons/retro_iso/icons/prop.svg")
class_name IsoSlicedProp
extends Node2D
## A big static sprite - a house standing diagonally, a long wall - that is
## depth-sorted column by column instead of at one point.
##
## A single y value cannot sort a building whose walls run diagonally across
## the screen: a character beside its left wall is "in front" of the wall
## while one at the same y by its right corner is "behind" it. This node cuts
## the sprite into vertical strips one map cell wide (the classics did the
## same with wall pieces). Each strip is a y-sorted child placed at the
## front edge of the building's ground outline in that column, so it sorts
## against characters exactly where they stand.
##
## The outline comes from the sprite set ([code]meta["footprints"][/code],
## written by render_iso_sprites.py for layers with a "footprint"), or from
## [member footprint]. Put this node in a y-sorted parent; it y-sorts its own
## strips. Like [IsoProp] it fades when an occlusion target is behind it.

const TARGET_GROUP := IsoProp.TARGET_GROUP

@export var sprite_set: IsoSpriteSet:
	set(v): sprite_set = v; _dirty()
## Layer to draw; also selects the footprint. "" = the set's first layer.
@export var layer := "":
	set(v): layer = v; _dirty()
@export var action: StringName = &"static":
	set(v): action = v; _dirty()
@export var frame := 0:
	set(v): frame = v; _dirty()
## Ground outline in pixels around the node origin. Empty = from the sprite set.
@export var footprint := PackedVector2Array():
	set(v): footprint = v; _dirty()
## Strip width: one map cell.
@export var strip_width := 48.0:
	set(v): strip_width = maxf(4.0, v); _dirty()
## Where strip borders fall, relative to the origin (cell edges when the origin
## is a cell centre: half a cell).
@export var strip_phase := 24.0:
	set(v): strip_phase = v; _dirty()

## Opacity of the ground shadow (the set's "_shadow" layer), 0 = none.
@export_range(0.0, 1.0) var shadow_opacity := 0.42:
	set(v): shadow_opacity = v; _dirty()

@export_group("Occlusion")
@export var occlusion_fade := true
@export_range(0.0, 1.0) var fade_amount := 0.5
@export_range(0.01, 2.0) var fade_time := 0.15
## Extra margin (pixels) around each strip for the behind-test.
@export var occlusion_margin := Vector2(4, 4)

var _mat: ShaderMaterial
var _fade := 0.0
var _strips: Array[_Strip] = []
var _shadow: _Strip
var _tmp := {}


class _Strip extends Node2D:
	var tex: Texture2D
	var src := Rect2()   # region in the atlas
	var dst := Rect2()   # where it is drawn, relative to this node

	func _draw() -> void:
		if tex:
			draw_texture_rect_region(tex, dst, src)


func _ready() -> void:
	y_sort_enabled = true
	if material == null and not Engine.is_editor_hint():
		material = RetroLighting.new_material(RetroLighting.Mode.FOOT)
	_mat = material as ShaderMaterial
	_rebuild()


func _layer() -> String:
	if layer == "" and sprite_set and not sprite_set.layers.is_empty():
		return sprite_set.layers[0]
	return layer


func _dirty() -> void:
	if is_inside_tree():
		_rebuild()


## The ground outline in use, in pixels around the origin.
func get_footprint() -> PackedVector2Array:
	if not footprint.is_empty():
		return footprint
	if sprite_set and sprite_set.meta.has("footprints"):
		var fps: Dictionary = sprite_set.meta["footprints"]
		if fps.has(_layer()):
			return fps[_layer()]
	return PackedVector2Array()


## Front (largest) y of the outline over [x0, x1]; columns outside it use the
## nearest edge. Returns 0 (the origin) when there is no outline.
static func front_y(poly: PackedVector2Array, x0: float, x1: float) -> float:
	if poly.size() < 2:
		return 0.0
	var lo := INF
	var hi := -INF
	for p in poly:
		lo = minf(lo, p.x)
		hi = maxf(hi, p.x)
	x0 = clampf(x0, lo, hi)
	x1 = clampf(x1, lo, hi)
	var best := -INF
	for i in poly.size():
		var a := poly[i]
		var b := poly[(i + 1) % poly.size()]
		if a.x > b.x:
			var t := a; a = b; b = t
		var s0 := maxf(a.x, x0)
		var s1 := minf(b.x, x1)
		if s0 > s1:
			continue
		if b.x - a.x < 0.001:
			best = maxf(best, maxf(a.y, b.y))
			continue
		for x: float in [s0, s1]:
			best = maxf(best, lerpf(a.y, b.y, (x - a.x) / (b.x - a.x)))
	return best if best > -INF else 0.0


## Map cells (in a grid of [param cell] pixels, origin at a cell centre) whose
## centres lie inside the outline, relative to the cell of this node.
func get_footprint_cells(cell := Vector2(48, 32)) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var poly := get_footprint()
	if poly.size() < 3:
		return out
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	for cy in range(floori(r.position.y / cell.y) - 1, ceili(r.end.y / cell.y) + 2):
		for cx in range(floori(r.position.x / cell.x) - 1, ceili(r.end.x / cell.x) + 2):
			if Geometry2D.is_point_in_polygon(Vector2(cx * cell.x, cy * cell.y), poly):
				out.append(Vector2i(cx, cy))
	return out


func _rebuild() -> void:
	for s in _strips:
		s.queue_free()
	_strips.clear()
	if _shadow:
		_shadow.queue_free()
		_shadow = null
	if not sprite_set:
		return
	var poly := get_footprint()
	if shadow_opacity > 0.0 and sprite_set.get_frame(IsoSpriteSet.SHADOW_LAYER, action, 0, frame, _tmp):
		# Drawn first: placed at the sprite's top, so it sorts under anything
		# standing near the building.
		_shadow = _Strip.new()
		var off: Vector2 = _tmp["offset"]
		_shadow.position = Vector2(0, off.y)
		_shadow.tex = _tmp["texture"]
		_shadow.src = _tmp["region"]
		_shadow.dst = Rect2(off - _shadow.position, _shadow.src.size)
		_shadow.modulate = Color(1, 1, 1, shadow_opacity)
		add_child(_shadow, false, INTERNAL_MODE_FRONT)
	if not sprite_set.get_frame(_layer(), action, 0, frame, _tmp):
		return
	var tex: Texture2D = _tmp["texture"]
	var region: Rect2 = _tmp["region"]
	var offset: Vector2 = _tmp["offset"]
	var x := offset.x
	var end := offset.x + region.size.x
	while x < end - 0.01:
		var nx := minf(end, strip_phase + (floorf((x - strip_phase) / strip_width) + 1.0) * strip_width)
		var s := _Strip.new()
		s.position = Vector2((x + nx) * 0.5, front_y(poly, x, nx))
		s.tex = tex
		s.src = Rect2(region.position + Vector2(x - offset.x, 0), Vector2(nx - x, region.size.y))
		s.dst = Rect2(Vector2(x, offset.y) - s.position, s.src.size)
		# One shared material: lit alike (at the origin, see _process) and
		# faded together.
		s.material = material
		add_child(s, false, INTERNAL_MODE_FRONT)
		_strips.append(s)
		x = nx


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not _mat or _mat.shader == null or _mat.shader.resource_path != RetroLighting.SHADER_PATH:
		return
	# Light the whole building at its origin: sampling per strip or per pixel
	# column shows as vertical light bands on something this wide.
	_mat.set_shader_parameter("use_foot_point", true)
	_mat.set_shader_parameter("foot_point_world", global_position)
	if not occlusion_fade:
		return
	var want := 0.0
	for t in get_tree().get_nodes_in_group(TARGET_GROUP):
		var n := t as Node2D
		if n == null:
			continue
		var p := n.global_position
		for s in _strips:
			var r := Rect2(s.global_position + s.dst.position, s.dst.size).grow_individual(occlusion_margin.x, occlusion_margin.y, occlusion_margin.x, 0)
			if p.y < s.global_position.y and r.has_point(p + Vector2(0, -16)):
				want = fade_amount
				break
		if want > 0.0:
			break
	_fade = move_toward(_fade, want, delta * fade_amount / fade_time)
	_mat.set_shader_parameter("fade", _fade)
