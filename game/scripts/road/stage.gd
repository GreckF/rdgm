class_name RoadStage
extends Node2D
## Puts the novel's events on the road so the player sees them happen:
## the traffic-light crossing, stations you pull into like a roadside service
## area, the parallel road with other players on it, a car merging in front,
## a rider pulling up alongside. Story scenes call these through
## {"stage": name, ...} (see data/story/staging.json); RoadWorld also uses
## pull_in / pull_out for every station.
##
## This node draws the procedural ground pieces (crossroads, station lots,
## the parallel road's shoulders when its art is missing) just above the road.

const PAR_L := 12.5               # centre of the parallel road (left side)
const PAN := Vector2(170, 100)    # camera shift that brings the parallel road on screen

var w: RoadWorld
var crossings: Array = []         # s of each crossroad
var lots: Array = []              # [s0, s1, side] paved station lots
var parallel_s0 := INF            # parallel road visible between these s
var parallel_s1 := -INF
var tags := {}                    # tag -> [RoadThing]
var pulled_in := false


func _init(world: RoadWorld) -> void:
	w = world
	z_index = -10


func _ready() -> void:
	pass


# ---------------------------------------------------------------------------
# entry point
# ---------------------------------------------------------------------------

func run(name: String, c: Dictionary) -> void:
	match name:
		"traffic_light": await traffic_light(c)
		"light_green": light_green()
		"station": await station(c)
		"pull_out": await pull_out()
		"parallel_road": parallel_road(float(c.get("ahead", 6.0)), float(c.get("length", 600.0)))
		"merge_car": await merge_car(c)
		"alongside": await alongside(c)
		"leave": leave(str(c.get("tag", "")), c)
		"props": props(c)
		"clear": clear(str(c.get("tag", "")))
		"stop": await stop_here(float(c.get("time", 1.2)))
		"lineup": lineup()
		"lineup_done": lineup_done()
		_:
			push_warning("stage: unknown " + name)


func _tag(t: RoadThing, tag: String) -> RoadThing:
	if tag != "":
		if not tags.has(tag):
			tags[tag] = []
		tags[tag].append(t)
	return t


func clear(tag: String) -> void:
	for t in tags.get(tag, []):
		if is_instance_valid(t) and w.things.has(t):
			w._remove(t)
	tags.erase(tag)


## Decorative things that a scene talks about (boxes on the shoulder, a pile
## of nails …): {"stage":"props","tag":"x","items":[{"kind":"box","sub":"wood","ahead":6,"l":-4}]}
func props(c: Dictionary) -> void:
	for it in c.get("items", []):
		var d: Dictionary = it
		var t := w.add_thing(str(d.get("kind", "deco")), str(d.get("sub", "")), float(d.get("ahead", 8.0)), w._lane_of(d), d)
		t.interact = str(d.get("prompt", ""))
		_tag(t, str(c.get("tag", "props")))


## Roll to a stop where we are (the scene then plays over a still road).
func stop_here(t: float) -> void:
	w.cruise = false
	var left := t
	while left > 0.0 and w.speed > 0.5:
		await get_tree().physics_frame
		left -= get_physics_process_delta_time()


## Drive up to a thing and stop beside it (without using it).
func arrive(t: RoadThing, max_time := 12.0) -> void:
	if not is_instance_valid(t):
		return
	w.cruise = true
	w.autodrive = true
	w.arrive_target = t
	w.stop_target = t
	w.state = "stop_for"
	var left := max_time
	while left > 0.0 and w.arrive_target == t and w.state == "stop_for":
		await get_tree().physics_frame
		left -= get_physics_process_delta_time()
	if GameUI.autoplay:
		print("  [stage] arrive %s done in %.1fs state %s" % [t.kind, max_time - left, w.state])
	w.arrive_target = null
	w.speed = 0.0
	w.cruise = false
	if w.state == "stop_for":
		w.state = "drive"


## Day 1: the three starter vehicles parked side by side to choose from.
func lineup() -> void:
	w.veh.visible = false
	var picks := [["tri", 4.6, "左：电动三轮车", 3.0], ["bigtruck", 0.0, "中：超大卡车", 6.0], ["suv", -4.6, "右：二手越野车", 3.0]]
	for p in picks:
		var t := w.add_thing("npc", p[0], p[3], p[1], {"name": p[2], "stage": true, "color": "#4a5a3a" if p[0] == "suv" else "#a0302a"})
		t.scripted = true
		t.npc_speed = 0.0
		_tag(t, "lineup")


func lineup_done() -> void:
	clear("lineup")
	w.veh.visible = true
	w.veh.upgrade_fx()


# ---------------------------------------------------------------------------
# traffic light crossing (day 2, day 7)
# ---------------------------------------------------------------------------

func traffic_light(c: Dictionary) -> void:
	var ahead := float(c.get("ahead", 9.0))
	var s := w.cam_s + ahead
	crossings.append(s + 4.1)    # stop line just past where the red light halts us
	queue_redraw()
	# signal gantry across the road, pedestrian lights on both kerbs
	var light := w.add_thing("light", "", ahead, 0.0, {"red": float(c.get("red", 9999.0)), "state": "red"})
	_tag(light, "light")
	if RM.sprite_set("ev_crosswalk_post"):
		for side in [1.0, -1.0]:
			_tag(w.add_thing("deco", "ev_crosswalk_post", ahead + 3.0, side * 5.6, {"stage": true}), "light_deco")
	# monsters crossing in a queue along the zebra
	var mons: Array = c.get("monsters", ["green_hair", "rat", "white_head", "green_hair", "rat"])
	for i in mons.size():
		var m := w.add_thing("monster", str(mons[i]), ahead + 3.0 + randf_range(-0.6, 0.6), -8.5 + i * 2.6, {})
		m.set_meta("cross", 1.0)
		m.set_meta("cross_speed", randf_range(0.7, 1.1))
		_tag(m, "crossers")
	w.cruise = true
	# roll up to the stop line; the red light stops the vehicle by itself
	var left := 6.0
	while left > 0.0 and is_instance_valid(light) and not (w.speed < 0.6 and light.s - w.cam_s < 6.5):
		await get_tree().physics_frame
		left -= get_physics_process_delta_time()


func light_green() -> void:
	for t in tags.get("light", []):
		if is_instance_valid(t):
			t.light_state = "green"
			t.light_t = 9999.0
			t.queue_redraw()
			t.set_variant("green")
	# the crossing monsters walk off into the fog
	for m in tags.get("crossers", []):
		if is_instance_valid(m):
			m.set_meta("cross_speed", 2.2)
			m.set_meta("exit", true)
	w.cruise = true


# ---------------------------------------------------------------------------
# stations: a paved lot beside the road; the vehicle pulls in and parks
# ---------------------------------------------------------------------------

func station(c: Dictionary) -> void:
	var id := str(c.get("id", c.get("sub", "")))
	var st: Dictionary = DB.stations.get(id, {})
	var name := str(c.get("name", st.get("name", "服务区")))
	var ahead := float(c.get("ahead", 18.0))
	_tag(w.add_thing("sign", "前方500米 " + name, ahead - 9.0, SIDE * 5.4, {}), "station")
	var t := w.add_thing("station", id, ahead, SIDE * 6.0, {"name": name})
	t.interact = ""
	_tag(t, "station")
	add_lot(t.s)
	if id == "junkyard" and RM.sprite_set("st_keeper_elephant"):
		_tag(w.add_thing("deco", "st_keeper_elephant", ahead - 1.2, SIDE * 5.6, {"stage": true, "name": "大象先生"}), "station")
	await arrive(t)
	await pull_in()


## Stations stand on the LEFT of the road (the baked st_* art grows towards +l
## from its front corner at the kerb).
const SIDE := 1.0


func add_lot(s: float) -> void:
	lots.append([s - 4.0, s + 14.0, SIDE])
	queue_redraw()


func pull_in() -> void:
	if pulled_in:
		return
	pulled_in = true
	w.lane_override = SIDE * 7.6
	w.cruise = false
	var left := 1.6
	while left > 0.0 and absf(w.veh_l - w.lane_override) > 0.1:
		await get_tree().physics_frame
		left -= get_physics_process_delta_time()
	w.veh_l = w.lane_override


func pull_out() -> void:
	if not pulled_in:
		return
	pulled_in = false
	w.lane = RM.LANES.size() - 1
	w.lane_override = NAN
	w.cruise = true


# ---------------------------------------------------------------------------
# the parallel road (day 4 on): another road beyond the fog with players on it
# ---------------------------------------------------------------------------

func parallel_road(ahead: float, length: float) -> void:
	parallel_s0 = minf(parallel_s0, w.cam_s + ahead - 30.0)
	parallel_s1 = maxf(parallel_s1, w.cam_s + ahead + length)
	for k in w.segs:
		decorate_segment(k, w.segs[k])
	w.traffic.parallel_on = true
	# clear roadside dressing already standing where the parallel road will run
	var staged: Array = []
	for k in tags:
		staged.append_array(tags[k])
	for t in w.things.duplicate():
		if t.kind == "deco" and t.sub != "ev_parallel_fence" and t.l > 5.0 and parallel_at(t.s) and not staged.has(t):
			w._remove(t)
	GS.flags["parallel_day"] = GS.day
	queue_redraw()


func parallel_at(s: float) -> bool:
	return s >= parallel_s0 and s <= parallel_s1


## Called for each new road segment: add the parallel road copy if it runs here.
func decorate_segment(k: int, p: IsoProp) -> void:
	if p.has_meta("par") or not parallel_at(k * RM.SEG):
		return
	p.set_meta("par", true)
	var q := IsoProp.new()
	q.sprite_set = p.sprite_set
	q.layer = "road_plain" if p.sprite_set.has_layer("road_plain") else p.layer
	q.occlusion_fade = false
	q.shadow_opacity = 0.0
	q.material = p.material
	q.position = RM.to_screen(0.0, PAR_L)
	p.add_child(q)
	# the divider fence stands among the cars: a depth-sorted thing, not ground
	if RM.sprite_set("ev_parallel_fence"):
		w.add_thing("deco", "ev_parallel_fence", k * RM.SEG - w.cam_s, 6.25, {"stage": true})


## Camera shift while the parallel road is on screen.
func pan() -> Vector2:
	# a station lot beside us: swing the camera over to show the whole yard
	for lot in lots:
		if w.cam_s > lot[0] - 14.0 and w.cam_s < lot[1] + 2.0:
			return RM.ACROSS * (4.2 * float(lot[2])) * -1.0 + Vector2(0, 40.0 * float(lot[2]))
	var near := parallel_at(w.cam_s + 10.0)
	return PAN if near else Vector2.ZERO


## A car comes over from the parallel road and cuts in front of us.
func merge_car(c: Dictionary) -> void:
	var sub := str(c.get("sub", "van_silver"))
	var ahead := float(c.get("ahead", 12.0))
	var t := w.add_thing("npc", sub, ahead + 6.0, PAR_L, c)
	t.npc_speed = maxf(w.speed, 20.0)
	t.solid = true
	_tag(t, str(c.get("tag", "merge")))
	# slide across over ~2 s while slowing to a stop in our lane
	var to_l: float = RM.LANES[w.lane]
	var tw := t.create_tween()
	tw.tween_property(t, "l", to_l, 2.0).set_trans(Tween.TRANS_SINE)
	tw.parallel().tween_property(t, "npc_speed", 0.0, 2.2)
	await tw.finished
	await stop_here(2.5)


## A rider pulls up alongside and matches our speed, then we both stop.
func alongside(c: Dictionary) -> void:
	var sub := str(c.get("sub", "ebike"))
	var side_l: float = RM.LANES[maxi(0, w.lane - 1)] if w.lane > 0 else RM.LANES[1]
	var t := w.add_thing("npc", sub, -6.0, side_l, c)
	t.npc_speed = w.speed + 15.0
	_tag(t, str(c.get("tag", "alongside")))
	var left := 5.0
	while left > 0.0 and t.s < w.cam_s + 0.6:
		await get_tree().physics_frame
		left -= get_physics_process_delta_time()
	t.follow = true
	await stop_here(2.5)


## A tagged NPC drives off (or is dragged away and fades).
func leave(tag: String, c: Dictionary) -> void:
	for t in tags.get(tag, []):
		if is_instance_valid(t):
			t.follow = false
			if c.get("fade", false):
				w._remove(t)
			else:
				t.solid = false
				t.npc_speed = float(c.get("speed", 70.0))
	tags.erase(tag)


# ---------------------------------------------------------------------------
# procedural ground: crossroads, station lots, the parallel road's ramp
# ---------------------------------------------------------------------------

func _process(_d: float) -> void:
	if not crossings.is_empty() or not lots.is_empty() or parallel_s1 > parallel_s0:
		queue_redraw()


func _quad(s0: float, s1: float, l0: float, l1: float, c: Color) -> void:
	var o := w.cam_s
	draw_colored_polygon(PackedVector2Array([RM.to_screen(s0 - o, l0), RM.to_screen(s1 - o, l0), RM.to_screen(s1 - o, l1), RM.to_screen(s0 - o, l1)]), c)


func _line(s0: float, l0: float, s1: float, l1: float, c: Color, width := 2.0) -> void:
	var o := w.cam_s
	draw_line(RM.to_screen(s0 - o, l0), RM.to_screen(s1 - o, l1), c, width)


func _draw() -> void:
	var lit := w.screen.ambient if w.screen else Color.WHITE
	var asphalt := Color(0.13, 0.13, 0.14) * lit
	asphalt.a = 1.0
	var paint := Color(0.75, 0.73, 0.65) * lit
	paint.a = 1.0
	for s in crossings:
		var cs: float = s
		if absf(cs - w.cam_s) > 60.0:
			continue
		for side in [1.0, -1.0]:
			# the cross road runs off into the fog on both sides
			_quad(cs - 3.5, cs + 3.5, side * 5.6, side * 22.0, asphalt)
			_line(cs - 3.4, side * 5.8, cs - 3.4, side * 22.0, paint)
			_line(cs + 3.4, side * 5.8, cs + 3.4, side * 22.0, paint)
			var l := 7.0
			while l < 22.0:
				_line(cs, side * l, cs, side * (l + 1.6), paint, 2.0)
				l += 4.0
		# zebra and stop line on our road
		for i in 11:
			var ll := -3.2 + i * 0.64
			_quad(cs - 1.8, cs - 0.4, ll, ll + 0.38, paint)
		_line(cs - 3.9, -3.4, cs - 3.9, 3.4, paint, 3.0)
	for lot in lots:
		var s0: float = lot[0]
		var s1: float = lot[1]
		var sd: float = lot[2]
		if s1 < w.cam_s - 30.0 or s0 > w.cam_s + 60.0:
			continue
		var conc := Color(0.36, 0.35, 0.33) * lit
		conc.a = 1.0
		_quad(s0, s1, sd * 5.5, sd * 17.0, conc)
		# parking bays and kerb
		var k := s0 + 2.0
		while k < s1 - 1.0:
			_line(k, sd * 6.6, k, sd * 9.4, paint, 1.5)
			k += 3.0
		_line(s0, sd * 5.6, s1, sd * 5.6, Color(0.55, 0.5, 0.4) * lit, 3.0)
