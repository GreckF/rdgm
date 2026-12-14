class_name RoadWorld
extends Node2D
## The endless 45° road. Everything is placed in road space (s, l) relative
## to the camera's s each frame (floating origin), so 70 km stays precise.
## Implements the Story world interface: refresh_vehicle, spawn, battle,
## enter_station, enter_dungeon, boost, set_autodrive, end_day.

signal arrived_at(thing: RoadThing)

const AHEAD := 26.0                    # spawn distance (visual metres)
const BEHIND := -12.0
const ROAD_FACTOR := 0.3
const TERRAIN_L := 11.45              # centre of a wasteland tile (terrain.py)
const TERRAIN_VARIANTS := ["steppe", "steppe", "scrub", "stony", "steppe", "cracked", "scrub", "sand"]
const SEG_VARIANTS := ["road_plain", "road_plain", "road_cracked", "road_stains", "road_plain", "road_cracked"]

var ui: GameUI
var screen: RetroScreen
var ground: Node2D
var ents: Node2D
var fx_layer: Node2D
var veh: RoadVehicle
var segs := {}                 # segment index -> node
var road_set: IsoSpriteSet
var things: Array[RoadThing] = []

var cam_s := 0.0               # vehicle position along the road (visual metres)
var lane := 2                  # index into RM.LANES
var veh_l: float = RM.LANES[2]
var speed := 0.0               # km/h
var cruise := true
var autodrive := true
var boost_kmh := 0.0
var boost_until := -1
var state := "drive"           # drive | stop_for | battle | night | station | dungeon | busy | over
var stop_target: RoadThing
var hint: Label
var hint_btn: Button
var rest_btn: Button
var _trig_t := 0.0
var _event_s := 30.0           # next random event at this visual s
var _deco_s := 0.0
var _rng := RandomNumberGenerator.new()
var _night := 0.0
var _dome: Node2D
var _prowlers: Array = []
var _was_busy := false
var dungeon: DungeonRunner
var terrain_set: IsoSpriteSet
var stager: RoadStage
var traffic: RoadTraffic
var arrive_target: RoadThing     # stop_for that only parks (stage.arrive)
var lane_override := NAN         # drive to this l instead of a lane (station lot)
var _pan := Vector2.ZERO
var off_btn: Button
var mist: Node2D
var _mist_t := 0.0


func _ready() -> void:
	_rng.randomize()
	Sfx.music("day")
	Sfx.loop("wind_loop", true, 0.25)
	position = origin()
	ground = Node2D.new()
	ground.z_index = -10
	add_child(ground)
	ground.draw.connect(_draw_ground_fallback)
	ents = Node2D.new()
	ents.y_sort_enabled = true
	add_child(ents)
	fx_layer = Node2D.new()
	fx_layer.z_index = 5
	add_child(fx_layer)
	road_set = RM.sprite_set("road")
	terrain_set = RM.sprite_set("terrain")
	mist = Node2D.new()
	mist.z_index = -9
	add_child(mist)
	mist.draw.connect(_draw_mist)
	stager = RoadStage.new(self)
	add_child(stager)
	traffic = RoadTraffic.new(self)
	add_child(traffic)
	veh = RoadVehicle.new()
	ents.add_child(veh)
	veh.add_to_group(IsoProp.TARGET_GROUP)   # props in front of the trike fade
	Story.world = self
	_build_prompts()
	_update_segments()
	GS.phase = "drive"
	veh_l = RM.LANES[lane]


## Where the vehicle sits on screen for the current view: left of centre
## and low in landscape (the road runs up-right), further left in portrait
## so more of the road ahead fits the narrow view.
func origin() -> Vector2:
	var vis := get_viewport_rect().size
	if vis.x >= vis.y:
		return vis * Vector2(440.0 / 1280.0, 560.0 / 720.0)
	return vis * Vector2(0.45, 0.6)   # lane changes swing the trike sideways: keep room both ways


func _build_prompts() -> void:
	hint_btn = Button.new()
	hint_btn.visible = false
	hint_btn.custom_minimum_size = Vector2(120, 34)
	hint_btn.pressed.connect(_interact)
	ui.root.add_child(hint_btn)
	rest_btn = UITheme.button("扎营休息（结束今天）", _on_rest, 200)
	rest_btn.custom_minimum_size.y = 34
	rest_btn.visible = false
	ui.root.add_child(rest_btn)
	off_btn = UITheme.button("下车", get_off, 70)
	off_btn.custom_minimum_size.y = 32
	off_btn.visible = false
	ui.root.add_child(off_btn)
	_place_prompts()
	ui.layout_changed.connect(_place_prompts)


func _place_prompts() -> void:
	var y := GameUI.H - (190.0 if not GameUI.narrow else 200.0)
	hint_btn.position = Vector2(GameUI.W / 2 - 60, y)
	rest_btn.position = Vector2(GameUI.W / 2 - 100, y)
	off_btn.position = Vector2(GameUI.W - 80, y)


func _exit_tree() -> void:
	Sfx.loop("wind_loop", false)
	Sfx.loop("engine_" + str(GS.vehicle.get("body", "tri1")), false)
	if Story.world == self:
		Story.world = null
	if is_instance_valid(hint_btn):
		hint_btn.queue_free()
	if is_instance_valid(rest_btn):
		rest_btn.queue_free()
	if is_instance_valid(off_btn):
		off_btn.queue_free()


# ---------------------------------------------------------------------------
# frame
# ---------------------------------------------------------------------------

func busy() -> bool:
	return ui._busy_dialog > 0 or get_tree().paused


var _lift := 0.0


func _process(dt: float) -> void:
	# lift the road while the dialog box covers the bottom of the screen
	var want := 1.0 if (ui.dialog.visible or ui.choice_panel.visible) else 0.0
	_lift = move_toward(_lift, want, dt * 3.0)
	_pan = _pan.move_toward(stager.pan(), dt * 120.0)
	position = origin() + Vector2(50, -150) * smoothstep(0.0, 1.0, _lift) + _pan


func _physics_process(dt: float) -> void:
	var b := busy()
	if veh.actor:
		veh.actor.playing = not b
	if b or state != "drive":
		off_btn.visible = false
	if b or state in ["battle", "station", "dungeon", "over"]:
		_place_all()
		return
	match state:
		"drive", "stop_for":
			_drive(dt)
		"night":
			_night_tick(dt)
	_place_all()
	_update_light()
	_trig_t -= dt
	if _trig_t <= 0.0:
		_trig_t = 0.5
		Story.check_triggers()
		Story._quest_items()


func _drive(dt: float) -> void:
	# --- input
	if Input.is_action_just_pressed("steer_left"):
		lane = maxi(lane - 1, 0)
	if Input.is_action_just_pressed("steer_right"):
		lane = mini(lane + 1, RM.LANES.size() - 1)
	if Input.is_action_pressed("brake"):
		cruise = false
	if Input.is_action_just_pressed("throttle"):
		cruise = true
		if state == "stop_for":
			state = "drive"
			stop_target = null
	if Input.is_action_just_pressed("interact"):
		_interact()
	# --- speed
	var vmax := GS.vehicle_speed()
	if boost_kmh > 0.0:
		vmax = boost_kmh
	if GS.vehicle.get("charge", 100.0) <= 0.0:
		vmax = 0.0
	if not GS.can_drive():
		vmax = 0.0
	var target := vmax if cruise and autodrive else 0.0
	# stop next to an object the player asked to visit
	if state == "stop_for" and is_instance_valid(stop_target):
		var ds := stop_target.s - cam_s
		target = clampf(ds * 12.0, 0.0, vmax)
		if ds < -4.0:
			state = "drive"            # overshot badly: give up
			stop_target = null
		elif ds < 0.35 and speed < 3.0:
			speed = 0.0
			state = "drive"
			cruise = false
			var t := stop_target
			stop_target = null
			if t == arrive_target:
				arrive_target = null
				return
			_use(t)
			return
	# red lights and obstacles in our lane
	for t in things:
		var ds2 := t.s - cam_s
		if t.kind == "light" and t.light_state == "red" and ds2 > 0.0 and ds2 < 6.0 and not Input.is_action_pressed("throttle"):
			target = minf(target, maxf(0.0, (ds2 - 1.2) * 10.0))
		if t.solid and t != stop_target and absf(t.l - RM.LANES[lane]) < 0.9 + t.half_w and ds2 > 0.0 and ds2 < 7.0:
			target = minf(target, maxf(0.0, (ds2 - 3.2) * 10.0))
			if speed < 3.0 and cruise:
				_blocked(t)
	var acc := 30.0 if target > speed else 70.0
	speed = move_toward(speed, target, acc * dt)
	# --- move
	var old_s := cam_s
	cam_s += speed * RM.VIS * dt
	var want_l: float = RM.LANES[lane] if is_nan(lane_override) else lane_override
	veh_l = move_toward(veh_l, want_l, 3.5 * dt)
	var steer := signf(want_l - veh_l) if absf(want_l - veh_l) > 0.05 else 0.0
	traffic.tick(dt)
	veh.set_motion(speed, steer, _night)
	ui.set_speed(speed)
	Sfx.loop("engine_" + str(GS.vehicle.get("body", "tri1")), speed > 0.5, clampf(speed / 40.0, 0.3, 1.0) * 0.5, 0.8 + clampf(speed / maxf(vmax, 1.0), 0.0, 1.0) * 0.5)
	# driving over a pothole or an oil slick
	for t in things:
		if t.kind == "obs" and not t.used and t.sub in ["pothole", "oil"] and t.s > old_s and t.s <= cam_s + 0.2 and absf(t.l - veh_l) < 1.1:
			t.used = true
			if t.sub == "pothole":
				speed *= 0.4
				GS.stat_add("health", -1)
				ui.toast("咣！车轮砸进坑里，颠得骨头都快散了")
				Sfx.play("bump")
				if screen: screen.flash(Color(1, 1, 1, 0.25), 0.15)
			else:
				lane = clampi(lane + (1 if _rng.randf() < 0.5 else -1), 0, RM.LANES.size() - 1)
				ui.toast("压到油污，车子一滑！")
	# red light violation
	for t in things:
		if t.kind == "light" and t.light_state == "red" and t.s - 0.3 > old_s and t.s - 0.3 <= cam_s and not t.used:
			t.used = true
			GS.stat_add("health", -3)
			ui.toast("【违反规则：红灯禁止通行】健康-3")
			Story.notify("red_light_run")
	if dungeon:
		dungeon_tick_world()
		return
	# --- clock, km, battery
	var game_min := dt * 3.0          # 1 game hour = 20 s
	var hour_before := GS.hour()
	GS.advance_minutes(game_min)
	if GS.hour() != hour_before:
		autosave()
		var f := GS.km_forecast()
		if not f["ok"] and GS.flags.get("_late_warned", 0) != GS.day:
			GS.flags["_late_warned"] = GS.day
			ui.toast("【警告】还差 %d 公里，按现在的车速 21:00 前赶不完！别再耽搁了" % int(ceilf(f["need"])))
			Sfx.play("sys_chime")
	# road factor: the novel's tricycle covers ~160 km in a 12-hour day at
	# "50 km/h" (stops, boxes, chat); boost packs drive at the full speed
	var km := speed * game_min / 60.0 * (1.0 if boost_kmh > 0.0 else ROAD_FACTOR)
	if speed > 1.0:
		GS.stat_add("fatigue", game_min / 60.0 * 5.0, true)
		GS.stat_add("health", -game_min / 60.0 * 0.2, true)
	GS.km_today += km
	GS.km_total += km
	var range_km: float = float(GS.body_data().get("range_km", 60.0)) * float(GS.vehicle.get("battery_slots", 1))
	GS.vehicle["charge"] = maxf(0.0, GS.vehicle.get("charge", 100.0) - km / range_km * 100.0)
	if GS.has_part("solar") and GS.hour() > 7 and GS.hour() < 17:
		GS.vehicle["charge"] = minf(100.0, GS.vehicle["charge"] + game_min * 0.08)
	if GS.vehicle["charge"] <= 0.0 and speed < 0.5 and not GS.flags.get("_batt_warned", false):
		GS.flags["_batt_warned"] = true
		_battery_empty()
	if boost_until >= 0 and GS.minute >= boost_until:
		boost_kmh = 0.0
		boost_until = -1
		ui.toast("加速包效果结束")
	# --- world
	_update_segments()
	_random_events()
	_scenery()
	_cull()
	_update_hint()
	if GameUI.autoplay and hint_btn.visible and state == "drive":
		_interact()
	if GS.minute >= GS.NIGHT_START:
		_begin_night()


## Save when nothing is half-way through (no scene, battle, dialog or panel).
func autosave() -> void:
	if Story.running or busy() or state not in ["drive", "stop_for", "night"] or GameUI.autoplay:
		return
	GS.save_game()
	ui.saved_hint()


func dungeon_tick_world() -> void:
	_update_segments()
	_cull()


var _block_hint_t := 0


func _blocked(t: RoadThing) -> void:
	if GameUI.autoplay:
		lane = 1 if lane >= 2 else 2
		return
	var now := Time.get_ticks_msec()
	if now - _block_hint_t > 6000:
		_block_hint_t = now
		ui.toast("前方有障碍物挡路，按 A / D（◀ ▶）换道")


func _battery_empty() -> void:
	if GS.has("battery"):
		var yes: bool = await ui.ask("电量耗尽。是否更换一块电池？（背包剩余%d块）" % GS.count("battery"), "更换", "不换")
		if yes:
			GS.take("battery", 1)
			GS.vehicle["charge"] = 100.0
			GS.flags["_batt_warned"] = false
			ui.toast("电池已更换，电量100%")
			cruise = true
	else:
		ui.toast("电量耗尽！需要电池（可在公屏交易）")
		GS.flags["_batt_warned"] = false


func _update_hint() -> void:
	var best: RoadThing = null
	var bd := 99.0
	for t in things:
		if t.interact == "" or t.used:
			continue
		var ds := t.s - cam_s
		if ds > -2.5 and ds < 9.0 and absf(ds) < bd:
			bd = absf(ds)
			best = t
	off_btn.visible = state == "drive" and dungeon == null and not Story.running
	if best and state == "drive":
		hint_btn.text = "[E] %s%s" % [best.interact, best.label]
		hint_btn.visible = true
		hint_btn.set_meta("thing", best)
	else:
		hint_btn.visible = false


func _interact() -> void:
	if not hint_btn.visible or busy():
		return
	if hint_btn.has_meta("battle_end"):
		hint_btn.visible = false
		return
	var t: RoadThing = hint_btn.get_meta("thing")
	if not is_instance_valid(t):
		return
	if absf(t.s - cam_s) < 0.6 and speed < 3.0:
		speed = 0.0
		_use(t)
	else:
		stop_target = t
		state = "stop_for"
		cruise = true
	hint_btn.visible = false


# ---------------------------------------------------------------------------
# placement
# ---------------------------------------------------------------------------

func _place_all() -> void:
	veh.position = RM.to_screen(0.0, veh_l)
	for t in things:
		t.position = RM.to_screen(t.s - cam_s, t.l)
	for k in segs:
		segs[k].position = RM.to_screen(k * RM.SEG - cam_s, 0.0)
	if not road_set:
		ground.queue_redraw()
	mist.queue_redraw()
	if _dome:
		_dome.position = veh.position


func _update_segments() -> void:
	var k0 := floori((cam_s + BEHIND - 4.0) / RM.SEG)
	var k1 := floori((cam_s + AHEAD + 8.0) / RM.SEG)
	for k in segs.keys():
		if k < k0 or k > k1:
			segs[k].queue_free()
			segs.erase(k)
	if road_set == null:
		return
	for k in range(k0, k1 + 1):
		if segs.has(k):
			continue
		var p := IsoProp.new()
		p.sprite_set = road_set
		var h := absi(hash(k)) % SEG_VARIANTS.size()
		var layer: String = SEG_VARIANTS[h]
		if not road_set.has_layer(layer):
			layer = road_set.layers[0]
		p.layer = layer
		p.occlusion_fade = false
		p.shadow_opacity = 0.0
		p.material = load("res://addons/retro_iso/materials/lit_ground.tres")
		ground.add_child(p)
		segs[k] = p
		stager.decorate_segment(k, p)
		if terrain_set:
			for side in [1.0, -1.0]:
				var tp := IsoProp.new()
				tp.sprite_set = terrain_set
				var th := absi(hash(Vector2i(k, int(side)))) % TERRAIN_VARIANTS.size()
				var tl: String = TERRAIN_VARIANTS[th]
				tp.layer = tl if terrain_set.has_layer(tl) else String(terrain_set.layers[0])
				tp.occlusion_fade = false
				tp.shadow_opacity = 0.0
				tp.material = p.material
				tp.show_behind_parent = true
				tp.position = RM.to_screen(0.0, side * TERRAIN_L)
				p.add_child(tp)


## The fog the novel puts around the road: a drifting band where the
## shoulder ends (stepping in there kills), thinning out over the wasteland,
## and a haze over the far ground.
func _draw_mist() -> void:
	_mist_t += get_process_delta_time()
	var s0 := cam_s + BEHIND - 6.0
	var s1 := cam_s + AHEAD + 8.0
	var step := 2.0
	var fog_col := Color(0.78, 0.8, 0.82).lerp(Color(0.16, 0.18, 0.26), clampf(_night, 0.0, 1.0))
	for side in [1.0, -1.0]:
		# (l, alpha) profile across: clear road edge, thick fog line, thin haze
		var prof := [[5.5, 0.0], [6.2, 0.42], [7.4, 0.3], [9.5, 0.12], [13.0, 0.2], [18.0, 0.42]]
		var s := floorf(s0 / step) * step
		while s < s1:
			if _mist_hole(s, side):
				s += step
				continue
			for i in range(prof.size() - 1):
				var la: float = prof[i][0]
				var lb: float = prof[i + 1][0]
				var pts := PackedVector2Array()
				var cols := PackedColorArray()
				for e in [[s, la, i], [s + step, la, i], [s + step, lb, i + 1], [s, lb, i + 1]]:
					var ss: float = e[0]
					var ll: float = e[1]
					var idx: int = e[2]
					# slow drifting thickness so the fog breathes
					var w := 0.75 + 0.25 * sin(ss * 0.37 + _mist_t * 0.6 + side * 2.0) * cos(ll * 0.5 - _mist_t * 0.35)
					pts.append(RM.to_screen(ss - cam_s, side * ll))
					var c := fog_col
					c.a = float(prof[idx][1]) * w
					cols.append(c)
				draw_polygon_on(mist, pts, cols)
			s += step


## Get off and walk the road on foot (Battle in explore mode); back in the
## seat the vehicle drives on.
func get_off() -> void:
	if busy() or state != "drive" or Story.running:
		return
	cruise = false
	while speed > 0.5:
		await get_tree().physics_frame
	speed = 0.0
	off_btn.visible = false
	veh.rider_on = false
	veh.refresh(false)
	await battle("", {"explore": true})
	veh.rider_on = true
	veh.refresh(false)
	cruise = true


## Tap a car with a player in it: greet / trade (RoadTraffic.interact).
func _unhandled_input(e: InputEvent) -> void:
	if not (e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT):
		return
	if state != "drive" or Story.running or busy():
		return
	var p := get_global_transform_with_canvas().affine_inverse() * (e as InputEventMouseButton).position
	var best: RoadThing = null
	var bd := 60.0
	for t in things:
		if t.kind != "npc" or t.scripted:
			continue
		var d := (t.position + Vector2(0, -30)).distance_to(p)
		if d < bd:
			bd = d
			best = t
	if best:
		get_viewport().set_input_as_handled()
		traffic.interact(best)


## Crossroads and station lots cut through the fog band.
func _mist_hole(s: float, side: float) -> bool:
	for cs in stager.crossings:
		if absf(s + 1.0 - float(cs)) < 4.5:
			return true
	for lot in stager.lots:
		if float(lot[2]) == side and s + 2.0 > float(lot[0]) and s < float(lot[1]):
			return true
	return false


## A story scene stages part of the world: see RoadStage.run.
func stage(name: String, c: Dictionary) -> void:
	await stager.run(name, c)


func draw_polygon_on(n: Node2D, pts: PackedVector2Array, cols: PackedColorArray) -> void:
	n.draw_polygon(pts, cols)


## Procedural asphalt when the baked road is missing.
func _draw_ground_fallback() -> void:
	if road_set:
		return
	var s0 := floorf((cam_s + BEHIND - 6.0) / 2.0) * 2.0
	var s1 := cam_s + AHEAD + 8.0
	var q := func(a: float, b: float, l0: float, l1: float, c: Color) -> void:
		ground.draw_colored_polygon(PackedVector2Array([
			RM.to_screen(a - cam_s, l0), RM.to_screen(b - cam_s, l0),
			RM.to_screen(b - cam_s, l1), RM.to_screen(a - cam_s, l1)]), c)
	q.call(s0, s1, -RM.HALF, RM.HALF, Color(0.12, 0.11, 0.1))
	q.call(s0, s1, -4.7, 4.7, Color(0.2, 0.19, 0.18))
	q.call(s0, s1, -3.5, 3.5, Color(0.17, 0.17, 0.17))
	q.call(s0, s1, 3.38, 3.46, Color(0.7, 0.7, 0.65))
	q.call(s0, s1, -3.46, -3.38, Color(0.7, 0.7, 0.65))
	var d := s0
	while d < s1:
		q.call(d + 2.5, d + 5.5, -0.06, 0.06, Color(0.75, 0.7, 0.5))
		d += 8.0


func _cull() -> void:
	for t in things.duplicate():
		if t.s - cam_s < BEHIND - 3.0 or (t.kind == "npc" and not t.scripted and t.s - cam_s > AHEAD + 16.0):
			things.erase(t)
			t.queue_free()


func add_thing(kind: String, sub: String, ahead: float, l: float, d: Dictionary = {}) -> RoadThing:
	var t := RoadThing.new().setup(kind, sub, cam_s + ahead, l, d)
	ents.add_child(t)
	things.append(t)
	t.position = RM.to_screen(t.s - cam_s, t.l)
	return t


func _lane_of(c: Dictionary, default := 3) -> float:
	if c.has("l"):
		return float(c["l"])
	match c.get("side", ""):
		"left": return RM.LANES[0]
		"right": return RM.LANES[3]
		"far_left": return RM.HALF - 0.6
		"far_right": return -RM.HALF + 0.6
	return RM.LANES[int(c.get("lane", default))]


# ---------------------------------------------------------------------------
# events
# ---------------------------------------------------------------------------

func _random_events() -> void:
	if cam_s < _event_s:
		return
	_event_s = cam_s + _rng.randf_range(14.0, 30.0)
	var table: Array = DB.road_events.get("random", [])
	var pool: Array = []
	var total := 0.0
	for e in table:
		if int(e.get("min_day", 1)) > GS.day or int(e.get("max_day", 99)) < GS.day:
			continue
		if e.has("if") and not Story._cond(e["if"]):
			continue
		pool.append(e)
		total += float(e.get("w", 1))
	if pool.is_empty():
		return
	var r := _rng.randf() * total
	for e in pool:
		r -= float(e.get("w", 1))
		if r <= 0.0:
			if e.has("spawn"):
				spawn(e["spawn"])
			if e.has("do"):
				Story.run(e["do"])
			return


## Roadside dressing (only when the baked art exists): dead trees at the
## fog's edge, guard rails on the shoulders, a milestone every kilometre.
const SCENERY := [
	["sc_rock_big", 9.0, 14.0], ["sc_cactus_dry", 7.0, 12.0], ["sc_bones", 7.5, 11.0],
	["sc_billboard", 8.5, 12.0], ["sc_burnt_car", 8.0, 11.5], ["sc_tent", 8.5, 11.5],
	["sc_shack", 10.0, 13.5], ["sc_windmill", 12.0, 15.0], ["sc_watchtower", 11.0, 15.0],
	["sc_cactus_dry", 7.0, 12.0], ["sc_rock_big", 9.0, 14.0],
]


func _scenery() -> void:
	if cam_s + AHEAD < _deco_s:
		return
	var at := _deco_s - cam_s
	_deco_s += _rng.randf_range(5.0, 12.0)
	var r := _rng.randf()
	if stager.parallel_at(cam_s + at) and r < 0.62:
		# the parallel road runs on the left: only dress the right-hand side
		if RM.sprite_set("guardrail"):
			add_thing("deco", "guardrail", at, -5.0)
		return
	if r < 0.35 and RM.sprite_set("sc_rock_big"):
		# wasteland landmarks out by the fog line
		var pick: Array = SCENERY[_rng.randi() % SCENERY.size()]
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		if RM.sprite_set(pick[0]):
			add_thing("deco", pick[0], at, side * _rng.randf_range(pick[1], pick[2]))
	elif r < 0.55 and RM.sprite_set("dead_tree"):
		add_thing("deco", "dead_tree", at, (1 if _rng.randf() < 0.5 else -1) * _rng.randf_range(5.9, 6.4))
	elif r < 0.62 and RM.sprite_set("sc_pole"):
		add_thing("deco", "sc_pole", at, 7.4)
	elif r < 0.82 and RM.sprite_set("guardrail"):
		add_thing("deco", "guardrail", at, -5.0 if _rng.randf() < 0.6 else 5.0)
	elif RM.sprite_set("milestone"):
		add_thing("deco", "milestone", at, -5.2)


## Story/event spawn: {"spawn": "box", "sub": "wood", "ahead": 18, "side": "right", ...}
func spawn(c: Dictionary) -> void:
	var kind: String = c.get("spawn", "box")
	var ahead := float(c.get("ahead", c.get("ahead_m", AHEAD)))
	if c.has("tier") and not c.has("sub"):
		c = c.duplicate()
		c["sub"] = c["tier"]
	match kind:
		"light":
			add_thing("light", "", ahead, 0.0, c)
		"station":
			add_thing("sign", "前方500米 " + c.get("name", "服务区"), ahead - 4.0, RoadStage.SIDE * 5.4, {})
			var st := add_thing("station", c.get("sub", ""), ahead + 6.0, RoadStage.SIDE * 6.0, c)
			stager.add_lot(st.s)
		"parallel":
			traffic.parallel_event(c)
		"sign":
			add_thing("sign", c.get("text", ""), ahead, -5.0, c)
		"monsters_cross":
			# a line of monsters crossing the road
			for i in int(c.get("n", 5)):
				var m := add_thing("monster", c.get("sub", "rat"), ahead + _rng.randf_range(-0.5, 0.5), -5.5 + i * 2.2, c)
				m.set_meta("cross", true)
		_:
			add_thing(kind, c.get("sub", "wood"), ahead, _lane_of(c), c)


## The player reached an object and wants to use it.
func _use(t: RoadThing) -> void:
	if t.used:
		return
	match t.kind:
		"box":
			t.used = true
			await _open_box(t)
		"station":
			await stager.pull_in()
			await enter_station(t.sub)
			await stager.pull_out()
		_:
			t.used = true
			if t.data.has("scene"):
				Story.play(t.data["scene"])
			if t.data.has("loot"):
				GS.give_all(t.data["loot"])
	# the vehicle drives on by itself once the scene is over
	await Story.wait_idle()
	cruise = true


func _open_box(t: RoadThing) -> void:
	var tier := t.sub
	# with a weapon in hand she pries the lid from a step away, so whatever
	# jumps out does not get the first bite
	var careful := GS.weapon != ""
	_box_fx(t)
	Sfx.play("box_open_" + t.sub if t.sub in ["silver", "gold"] else "box_open")
	await get_tree().create_timer(0.35).timeout
	if t.data.has("scene"):
		t.queue_redraw()
		Story.play(t.data["scene"])
		_remove(t)
		Story.notify("box_opened", {"tier": tier})
		return
	var chance: float = DB.road_events.get("box_monster", {}).get(tier, 0.15)
	var mon: String = t.data.get("monster", "")
	if mon == "" and _rng.randf() < chance:
		var ms: Array = DB.road_events.get("box_monsters", {}).get(tier, ["rat"])
		mon = ms[_rng.randi() % ms.size()]
	if mon != "":
		ui.toast("箱子里窜出了%s！" % DB.road_events.get("monsters", {}).get(mon, {}).get("name", "怪物"))
		var won: bool = await battle(mon, {"first_strike": careful})
		if not won:
			_remove(t)
			return
	var loot: Dictionary = t.data.get("loot", _roll_loot(tier))
	_remove(t)
	var names := DB.items_text(loot)
	GS.give_all(loot, true)
	await ui.say("sys", "", "【恭喜玩家获得%s】" % names)
	Story.notify("box_opened", {"tier": tier})


## Lid flies, a burst of light in the box's colour and sparks.
func _box_fx(t: RoadThing) -> void:
	var col: Color = {"wood": Color(1.0, 0.85, 0.5), "bronze": Color(1.0, 0.6, 0.3), "silver": Color(0.8, 0.9, 1.0), "gold": Color(1.0, 0.9, 0.3)}.get(t.sub, Color(1, 0.9, 0.6))
	var lt := RetroLight.new()
	lt.color = col
	lt.radius = 120.0
	lt.energy = 2.0
	lt.position = t.position + Vector2(0, -30)
	fx_layer.add_child(lt)
	var tw := lt.create_tween()
	tw.tween_property(lt, "energy", 0.0, 0.9)
	tw.tween_callback(lt.queue_free)
	var fx := RM.sprite_set("fx_box_open")
	if fx:
		var a := IsoActor.new()
		a.sprite_set = fx
		a.shadow_opacity = 0.0
		a.position = t.position
		a.z_index = 5
		a.material = CanvasItemMaterial.new()
		(a.material as CanvasItemMaterial).blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		fx_layer.add_child(a)
		a.play(&"open", true)
		get_tree().create_timer(0.6).timeout.connect(a.queue_free)
	var p := CPUParticles2D.new()
	p.position = t.position + Vector2(0, -24)
	p.amount = 36
	p.one_shot = true
	p.explosiveness = 0.95
	p.lifetime = 0.9
	p.direction = Vector2(0, -1)
	p.spread = 70
	p.initial_velocity_min = 60
	p.initial_velocity_max = 150
	p.gravity = Vector2(0, 220)
	p.scale_amount_min = 1.5
	p.scale_amount_max = 3.0
	p.color = col
	p.emitting = true
	fx_layer.add_child(p)
	get_tree().create_timer(1.2).timeout.connect(p.queue_free)
	var tw2 := t.create_tween()
	tw2.tween_property(t, "scale", Vector2(1.15, 0.85), 0.08)
	tw2.tween_property(t, "scale", Vector2(0.95, 1.1), 0.1)
	tw2.tween_property(t, "scale", Vector2.ONE, 0.12)


func _roll_loot(tier: String) -> Dictionary:
	var table: Array = DB.road_events.get("box_loot", {}).get(tier, [])
	var out := {}
	var rolls := 2 + _rng.randi() % 3 if tier == "wood" else 4 + _rng.randi() % 4
	for i in rolls:
		var total := 0.0
		for e in table:
			total += float(e.get("w", 1))
		var r := _rng.randf() * total
		for e in table:
			r -= float(e.get("w", 1))
			if r <= 0.0:
				var n := _rng.randi_range(int(e.get("min", 1)), int(e.get("max", 1)))
				out[e["id"]] = int(out.get(e["id"], 0)) + n
				break
	if out.is_empty():
		out = {"compressed_biscuit": 1}
	return out


func _remove(t: RoadThing) -> void:
	things.erase(t)
	var tw := t.create_tween()
	tw.tween_property(t, "modulate:a", 0.0, 0.4)
	tw.tween_callback(t.queue_free)


# ---------------------------------------------------------------------------
# lighting / time of day
# ---------------------------------------------------------------------------

func _update_light() -> void:
	if screen == null:
		return
	var h := GS.hour()
	var day_c := Color(1.0, 0.98, 0.95)
	var dusk_c := Color(0.85, 0.62, 0.5)
	var night_c := Color(0.16, 0.18, 0.3)
	var c := day_c
	_night = 0.0
	if h < 6.5:
		c = night_c.lerp(dusk_c, clampf(h - 5.5, 0.0, 1.0))
		_night = 1.0 - clampf(h - 5.5, 0.0, 1.0)
	elif h < 17.0:
		c = dusk_c.lerp(day_c, clampf((h - 6.5) * 2.0, 0.0, 1.0))
	elif h < 19.0:
		c = day_c.lerp(dusk_c, (h - 17.0) / 2.0)
		_night = (h - 17.0) / 4.0
	else:
		c = dusk_c.lerp(night_c, clampf((h - 19.0) / 1.5, 0.0, 1.0))
		_night = clampf(0.5 + (h - 19.0) / 3.0, 0.0, 1.0)
	screen.ambient = c


# ---------------------------------------------------------------------------
# night
# ---------------------------------------------------------------------------

func _begin_night() -> void:
	state = "night"
	GS.phase = "night"
	speed = 0.0
	veh.set_motion(0, 0, 1.0)
	ui.set_speed(0)
	hint_btn.visible = false
	_dome = Node2D.new()
	_dome.z_index = -5
	_dome.draw.connect(func():
		var pts := PackedVector2Array()
		for i in 48:
			var a := TAU * i / 48.0
			pts.append(RM.to_screen(cos(a) * 8.0, sin(a) * 8.0))
		pts.append(pts[0])
		_dome.draw_polyline(pts, Color(0.55, 0.75, 1.0, 0.35), 2.0)
		_dome.draw_colored_polygon(pts, Color(0.4, 0.6, 1.0, 0.05)))
	add_child(_dome)
	var lamp := RetroLight.new()
	lamp.radius = 120
	lamp.color = Color(1, 0.8, 0.55)
	lamp.energy = 1.2
	lamp.flicker = 0.15
	_dome.add_child(lamp)
	ui.toast("21:00 夜幕降临，车辆停驶。保护罩已开启")
	if GS.km_today < GS.km_required() and not GS.flags.get("dev_god", false):
		await ui.say("sys", "", "【今日里程未达标：%d/%d公里。】" % [int(GS.km_today), int(GS.km_required())])
		await game_over("里程未达标")
		return
	Story.notify("night")
	Sfx.loop("engine_" + str(GS.vehicle.get("body", "tri1")), false)
	Sfx.music("night")
	rest_btn.visible = true


func _night_tick(dt: float) -> void:
	_update_light()
	# prowling shapes beyond the dome
	if _prowlers.size() < 4 and _rng.randf() < dt * 0.5:
		var m := add_thing("monster", "shadow", _rng.randf_range(-8, 14), _rng.randf_range(-5.5, 5.5), {"color": "#1d2230", "size": 0.8})
		m.set_meta("prowl", Vector2(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1)).normalized())
		_prowlers.append(m)
	for m in _prowlers.duplicate():
		if not is_instance_valid(m):
			_prowlers.erase(m)
			continue
		var dir: Vector2 = m.get_meta("prowl")
		m.s += dir.x * dt * 1.2
		m.l = clampf(m.l + dir.y * dt * 1.2, -6.0, 6.0)
		var rel := Vector2(m.s - cam_s, m.l - veh_l)
		if rel.length() < 8.6:   # bounce off the dome
			m.set_meta("prowl", rel.normalized())
		elif _rng.randf() < dt * 0.4:
			m.set_meta("prowl", dir.rotated(_rng.randf_range(-1.5, 1.5)))
	rest_btn.visible = not busy()
	if GameUI.autoplay and rest_btn.visible and not Story.running:
		_on_rest()


func _on_rest() -> void:
	if busy() or state != "night":
		return
	rest_btn.visible = false
	await end_day()


func end_day() -> void:
	state = "busy"
	rest_btn.visible = false
	await ui.fade(true, 0.8)
	for m in _prowlers:
		if is_instance_valid(m):
			things.erase(m)
			m.queue_free()
	for t in things.duplicate():
		if t.kind == "monster":
			things.erase(t)
			t.queue_free()
	_prowlers.clear()
	if _dome:
		_dome.queue_free()
		_dome = null
	# overnight
	GS.stat_add("fatigue", -60, true)
	GS.stat_add("health", 2, true)
	if GS.day >= 7:
		await ui.fade(false, 0.1)
		Story.play("ending")
		if DB.scene("ending").is_empty():
			await ui.ending("phase1")
		return
	GS.day += 1
	GS.km_today = 0.0
	GS.minute = GS.DAY_START
	GS.phase = "drive"
	GS.flags["_batt_warned"] = false
	GS.changed.emit("day")
	GS.save_game()
	await ui.card("第%d天" % GS.day, DB.day_info(GS.day).get("title", "新手保护期 第%d天" % GS.day))
	await ui.fade(false, 0.5)
	state = "drive"
	cruise = true
	Story.notify("morning", {"day": GS.day})
	Sfx.music("day")


## Developer jump: start day n in the morning with roughly what the novel's
## heroine has by then (vehicle, weapons, parts, earlier quests done).
func dev_goto_day(n: int) -> void:
	for t in things.duplicate():
		things.erase(t)
		t.queue_free()
	_prowlers.clear()
	if _dome:
		_dome.queue_free()
		_dome = null
	ui.show_hud(true)
	GS.give("machete", 1, true)
	if n >= 3:
		GS.add_part("workbench")
		GS.add_part("solar")
	if n >= 4:
		GS.give("poison_dagger", 1, true)
	if n >= 5 and GS.vehicle["body"] == "tri1":
		GS.set_body("tri2")
	if n >= 7:
		GS.give("monkey_staff", 1, true)
	for q in DB.quests:
		var qd: Dictionary = q
		var qday := int(str(qd.get("id", "")).trim_prefix("d").get_slice("_", 0))
		if qday > 0 and qday < n:
			GS.quests[qd["id"]] = {"state": "done", "done": (qd.get("objectives", []) as Array).map(func(o): return o["id"])}
	GS.flags["d1_started"] = true
	GS.day = n
	GS.km_today = 0.0
	GS.minute = GS.DAY_START
	GS.health = maxf(GS.health, 70.0)
	GS.fatigue = 10.0
	GS.vehicle["charge"] = 100.0
	GS.phase = "drive"
	GS.changed.emit("day")
	refresh_vehicle(false)
	await ui.card("第%d天" % GS.day, DB.day_info(GS.day).get("title", ""))
	state = "drive"
	cruise = true
	Story.notify("morning", {"day": GS.day})
	Sfx.music("day")


func game_over(reason: String) -> void:
	state = "over"
	if GameUI.autoplay:
		print("GAME OVER day %d: %s" % [GS.day, reason])
		get_tree().quit(1)
		return
	await ui.say("sys", "", "【玩家%s已死亡。】" % GS.nick)
	await ui.card("你没能走下去", reason + " —— 读取今天早上的存档", 2.0)
	GameMain.autostart = GS.load_game()
	Story.clear()
	get_tree().change_scene_to_file("res://scenes/main.tscn")


# ---------------------------------------------------------------------------
# Story world interface
# ---------------------------------------------------------------------------

func refresh_vehicle(fx := true) -> void:
	veh.refresh(fx)


func battle(id: String, c: Dictionary = {}) -> bool:
	var prev := state
	state = "battle"
	speed = 0.0
	veh.set_motion(0, 0, _night)
	hint_btn.visible = false
	var b := Battle.new()
	add_child(b)
	var won: bool = await b.run(self, id, c)
	b.queue_free()
	state = prev if prev != "stop_for" else "drive"
	if won and id != "":
		Story.notify("battle_won", {"enemy": id})
	elif GS.health <= 0.0:
		await game_over("战斗中死亡")
	return won


func enter_station(id: String) -> void:
	var prev := state
	state = "station"
	speed = 0.0
	veh.set_motion(0, 0, _night)
	hint_btn.visible = false
	var w := StationWindow.new()
	ui.root.add_child(w)
	await w.run(id)
	w.queue_free()
	state = "drive" if prev in ["drive", "stop_for"] else prev
	cruise = true
	autosave()


func enter_dungeon(id: String) -> void:
	var prev := state
	state = "dungeon"
	var d := DungeonRunner.new()
	add_child(d)
	Sfx.music("dungeon")
	await d.run(self, id)
	d.queue_free()
	Sfx.music("night" if _night > 0.5 else "day")
	dungeon = null
	state = "drive" if prev in ["drive", "stop_for", "busy"] else prev


func boost(kmh: float, hours: float) -> void:
	boost_kmh = kmh
	boost_until = GS.minute + int(hours * 60.0)
	cruise = true


func set_autodrive(on: Variant) -> void:
	autodrive = bool(on)
	cruise = bool(on)


## Remove road things of a sub type (e.g. a monster that walks off).
func despawn(sub: String) -> void:
	for t in things.duplicate():
		if t.sub == sub:
			_remove(t)


func set_lane(i: int) -> void:
	lane = clampi(i, 0, RM.LANES.size() - 1)
