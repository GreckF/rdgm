class_name RoadVehicle
extends Node2D
## The player's vehicle on the road: an IsoActor paperdoll (body look layer +
## part layers from GS.vehicle) with headlight, dust and an upgrade flash.

var actor: IsoActor
var headlight: RetroLight
var tail_light: RetroLight
var dust: CPUParticles2D
var body := ""
var steer := 0.0           # -1 right … +1 left (for the lean animation)
var moving := false
var rider_on := true        # false while the heroine is off the vehicle


## Which layers of a vehicle set to hide for a look, installed parts and
## whether she is in the seat. Used by the road and the 光屏 preview.
static func hidden_for(ss: IsoSpriteSet, bd: Dictionary, look: String, parts: Array, rider: bool) -> PackedStringArray:
	var hide := PackedStringArray()
	for layer in ss.layers:
		if layer.begins_with("_"):
			continue
		var is_look: bool = layer in bd.get("looks", ["blue", "pink"])
		if layer == "rider":
			if not rider:
				hide.append(layer)
		elif is_look and layer != look:
			hide.append(layer)
		elif not is_look and not parts.has(layer):
			hide.append(layer)
	return hide


func _ready() -> void:
	headlight = RetroLight.new()
	headlight.radius = 230.0
	headlight.energy = 0.0
	headlight.color = Color(1.0, 0.93, 0.75)
	headlight.position = RM.to_screen(5.5, 0.0)
	add_child(headlight)
	tail_light = RetroLight.new()
	tail_light.radius = 50.0
	tail_light.energy = 0.0
	tail_light.color = Color(1.0, 0.25, 0.2)
	tail_light.position = RM.to_screen(-1.8, 0.0)
	add_child(tail_light)
	dust = CPUParticles2D.new()
	dust.amount = 18
	dust.lifetime = 0.8
	dust.position = RM.to_screen(-1.6, -0.6)
	dust.direction = -RM.ALONG.normalized() + Vector2(0, -0.3)
	dust.spread = 25
	dust.initial_velocity_min = 20
	dust.initial_velocity_max = 50
	dust.gravity = Vector2(0, -10)
	dust.scale_amount_min = 1.5
	dust.scale_amount_max = 3.0
	dust.color = Color(0.45, 0.42, 0.38, 0.35)
	dust.emitting = false
	add_child(dust)
	refresh(false)


func refresh(fx := true) -> void:
	var b: String = GS.vehicle.get("body", "tri1")
	if b == "":
		b = "tri1"
	var bd: Dictionary = DB.vehicles.get("bodies", {}).get(b, {})
	var set_name: String = bd.get("sprite", "veh_" + b)
	if b != body or actor == null:
		body = b
		if actor:
			actor.queue_free()
			actor = null
		var ss := RM.sprite_set(set_name)
		if ss:
			actor = IsoActor.new()
			actor.sprite_set = ss
			actor.direction = 0
			actor.shadow_opacity = 0.45
			add_child(actor)
			move_child(actor, 0)
	if actor:
		var look: String = GS.vehicle.get("look", "blue")
		var hide := hidden_for(actor.sprite_set, bd, look, GS.vehicle["parts"], rider_on)
		# a body with a single look layer (truck) keeps it
		actor.hidden_layers = hide
	queue_redraw()
	if fx:
		upgrade_fx()


func upgrade_fx() -> void:
	Sfx.play("upgrade", 1.0, 0.0)
	var p := CPUParticles2D.new()
	p.amount = 60
	p.one_shot = true
	p.explosiveness = 0.9
	p.lifetime = 1.2
	p.position = Vector2(0, -50)
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 50
	p.direction = Vector2(0, -1)
	p.spread = 180
	p.initial_velocity_min = 30
	p.initial_velocity_max = 90
	p.gravity = Vector2(0, 40)
	p.color = Color(1.0, 0.75, 0.9) if GS.vehicle.get("look", "") == "pink" else Color(1, 0.9, 0.5)
	p.scale_amount_min = 1.5
	p.scale_amount_max = 3
	add_child(p)
	p.emitting = true
	var l := RetroLight.new()
	l.radius = 200
	l.energy = 2.0
	l.color = p.color
	add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "energy", 0.0, 1.2)
	tw.tween_callback(l.queue_free)
	tw.tween_interval(0.5)
	tw.tween_callback(p.queue_free)
	var screen := get_tree().get_first_node_in_group(RetroScreen.GROUP) as RetroScreen
	if screen:
		screen.flash(Color(1, 1, 1), 0.5, 0.4)


func set_motion(speed_kmh: float, steer_dir: float, night: float) -> void:
	moving = speed_kmh > 1.0
	steer = steer_dir
	if actor:
		var a := &"idle"
		if moving:
			a = &"left" if steer_dir > 0.3 else (&"right" if steer_dir < -0.3 else &"drive")
		if actor.action != a:
			actor.play(a)
		actor.speed_scale = clampf(speed_kmh / 40.0, 0.4, 2.0)
	dust.emitting = moving and speed_kmh > 20.0
	headlight.energy = night * 1.6
	tail_light.energy = night * 0.8
	if actor == null:
		queue_redraw()


func _draw() -> void:
	if actor:
		return
	# fallback: a little blue/pink box tricycle
	var c := Color(1.0, 0.6, 0.75) if GS.vehicle.get("look", "") == "pink" else Color(0.25, 0.45, 0.8)
	var pts := func(a: Array) -> PackedVector2Array:
		var r := PackedVector2Array()
		for v in a:
			r.append(RM.to_screen(v[0], v[1], v[2]))
		return r
	draw_colored_polygon(pts.call([[-1.6, -0.8, 0], [1.2, -0.8, 0], [1.2, 0.8, 0], [-1.6, 0.8, 0]]), Color(0, 0, 0, 0.35))
	# bed
	draw_colored_polygon(pts.call([[-1.4, -0.65, 0.4], [-0.1, -0.65, 0.4], [-0.1, -0.65, 0.8], [-1.4, -0.65, 0.8]]), c * 0.7)
	draw_colored_polygon(pts.call([[-1.4, -0.65, 0.4], [-1.4, 0.65, 0.4], [-1.4, 0.65, 0.8], [-1.4, -0.65, 0.8]]), c * 0.5)
	# cab
	draw_colored_polygon(pts.call([[-0.1, -0.45, 0.4], [0.8, -0.45, 0.4], [0.8, -0.45, 1.5], [-0.1, -0.45, 1.5]]), c * 0.75)
	draw_colored_polygon(pts.call([[-0.1, -0.45, 1.5], [0.8, -0.45, 1.5], [0.8, 0.45, 1.5], [-0.1, 0.45, 1.5]]), c)
	draw_circle(RM.to_screen(-1.0, -0.7, 0.25), 6, Color(0.05, 0.05, 0.05))
	draw_circle(RM.to_screen(0.9, 0.0, 0.25), 6, Color(0.05, 0.05, 0.05))
