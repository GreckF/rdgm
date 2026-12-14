class_name DungeonRunner
extends Node
## Independent dungeons (副本). Each data/dungeons/<id>.json picks a mode;
## new modes are new _mode_<name>() functions here, nothing else changes.
##
## mode "road_race" (速度与激情): a sealed road with rival players, monsters
## worth points on the way (ram them), a finish gate where monsters keep
## spawning; cross the line before the countdown ends. Ranked by points.
##   {"id","name","stars","mode":"road_race","length":420 (visual m),
##    "time":300 (s), "racers":[{"name","points"}…], "monster":"green_hair",
##    "points_each":20, "drop":{"green_fur":3}, "every":[4,9] (visual m),
##    "intro":[cmds], "outro":[cmds], "rewards":[{"rank":1,"coins":30}…],
##    "clock_after":"12:00"}

var world: RoadWorld
var def := {}
var points := 0
var kills := 0
var time_left := 0.0
var finished := false
var _next_mon := 0.0
var _gate: RoadThing
var _rivals: Array = []
var _timer_lbl: Label
var _rng := RandomNumberGenerator.new()
var _saved := {}


func run(w: RoadWorld, id: String) -> void:
	world = w
	def = DB.dungeons.get(id, {})
	if def.is_empty():
		push_warning("dungeon %s missing" % id)
		return
	_rng.randomize()
	var ui := w.ui
	await ui.fade(true, 0.6)
	_saved = {"cam_s": w.cam_s, "things": w.things.duplicate(), "speed": w.speed}
	for t in w.things:
		t.visible = false
	w.things.clear()
	w.cam_s = 0.0
	w.speed = 0.0
	w._update_segments()
	GS.flags["in_dungeon"] = id
	await ui.fade(false, 0.6)
	await ui.card("副本：" + def.get("name", id), "★".repeat(int(def.get("stars", 1))), 1.6)
	await Story.run_and_wait(def.get("intro", []))
	var m: String = def.get("mode", "road_race")
	if has_method("_mode_" + m):
		await call("_mode_" + m)
	GS.flags["dg_points"] = points
	GS.flags["dg_kills"] = kills
	await _results()
	await Story.run_and_wait(def.get("outro", []))
	# back to the real road
	await ui.fade(true, 0.6)
	for t in w.things:
		t.queue_free()
	w.things.clear()
	for t in _saved["things"]:
		if is_instance_valid(t):
			t.visible = true
			w.things.append(t)
	w.cam_s = _saved["cam_s"]
	w.speed = 0.0
	w.cruise = false
	w.dungeon = null
	w._update_segments()
	if def.has("clock_after"):
		GS.minute = maxi(GS.minute, Story._parse_time(def["clock_after"]))
	if is_instance_valid(_timer_lbl):
		_timer_lbl.queue_free()
	GS.flags.erase("in_dungeon")
	await ui.fade(false, 0.6)
	Story.notify("dungeon_done", {"id": def.get("id", "")})


# ---------------------------------------------------------------------------
# road_race
# ---------------------------------------------------------------------------

func _mode_road_race() -> void:
	time_left = float(def.get("time", 300))
	var length := float(def.get("length", 420))
	_timer_lbl = UITheme.label("", UITheme.SYS, 16)
	_timer_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_lbl.size = Vector2(240, 20)
	_timer_lbl.position = Vector2(GameUI.W / 2 - 120, 8.0 if not GameUI.narrow else 100.0)
	_timer_lbl.add_theme_constant_override("outline_size", 5)
	_timer_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	world.ui.root.add_child(_timer_lbl)
	# rivals: a few cars visible around us
	var rides := ["ebike", "moto", "sedan", "bike", "suv"]
	for i in 5:
		var c := world.add_thing("car", rides[i], _rng.randf_range(-6, 16), RM.LANES[_rng.randi() % 2], {"color": ["#8a3030", "#30608a", "#c0c0b0", "#3a3a3a", "#6a8a40"][i], "name": _rival_name(i)})
		c.solid = false
		c.set_meta("v", _rng.randf_range(7.0, 11.0))
		_rivals.append(c)
	_gate = world.add_thing("gate", "finish", length, 0.0, {})
	# start arch behind us, flags along the first stretch, the bull-headed
	# official waiting at the finish
	world.add_thing("gate", "start", 2.5, 0.0, {})
	var f := 10.0
	while f < minf(length, 160.0):
		world.add_thing("deco", "ev_race_flag", f, 6.2, {})
		world.add_thing("deco", "ev_race_flag", f + 6.0, -6.2, {})
		f += 24.0
	world.add_thing("deco", "ev_bull_admin", length - 1.0, 5.8, {"name": "牛头管理员"})
	_next_mon = 8.0
	world.dungeon = self
	world.state = "drive"
	world.cruise = true
	world.ui.banner("比赛开始！撞击绿毛怪可得积分")
	while not finished and time_left > 0.0:
		await get_tree().physics_frame
		if world.busy():
			continue
		var dt := get_physics_process_delta_time()
		time_left -= dt
		_timer_lbl.text = "倒计时 %d:%02d   积分 %d" % [int(time_left) / 60, int(time_left) % 60, points]
		_tick_race(dt)
		if world.cam_s >= _gate.s - 1.0:
			await _arena()
	world.state = "dungeon"
	if not finished:
		await world.ui.say("sys", "", "【倒计时结束，未到达终点的玩家将被抹杀。】")
		GS.stat_add("health", -30)
		points = 0


func _rival_name(i: int) -> String:
	var r: Array = def.get("racers", [])
	return r[i % r.size()].get("name", "玩家") if r.size() > 0 else Chat.random_name()


func _tick_race(dt: float) -> void:
	for c in _rivals:
		if is_instance_valid(c):
			c.s += float(c.get_meta("v")) * dt
	# monsters crossing into the road ahead; the closer to the end the more
	var prog := clampf(world.cam_s / maxf(_gate.s, 1.0), 0.0, 1.0)
	if world.cam_s >= _next_mon:
		_next_mon = world.cam_s + lerpf(float(def.get("every", [4, 9])[1]), float(def.get("every", [4, 9])[0]), prog)
		var m := world.add_thing("monster", def.get("monster", "green_hair"), 18.0, RM.LANES[_rng.randi() % 4],
				{"color": DB.monsters.get(def.get("monster", ""), {}).get("color", "#3fbf3f"), "size": 0.55})
		m.set_meta("dg", true)
	# ramming: a monster in our lane right at the bumper
	for t in world.things.duplicate():
		if t.kind == "monster" and t.has_meta("dg") and not t.used:
			var ds: float = t.s - world.cam_s
			if ds > 0.0 and ds < 1.6 and absf(t.l - world.veh_l) < 1.2 and world.speed > 10.0:
				t.used = true
				kills += 1
				points += int(def.get("points_each", 20))
				GS.give_all(def.get("drop", {}), true)
				world.ui.toast("撞飞%s +%d积分" % [DB.monsters.get(t.sub, {}).get("name", "怪物"), int(def.get("points_each", 20))])
				if world.screen:
					world.screen.flash(Color(0.4, 1, 0.4), 0.3, 0.15)
				world._remove(t)


## At the finish: monsters keep spawning around the vehicle; fight on foot
## for points and cross the line (interact) before time runs out.
func _arena() -> void:
	world.speed = 0.0
	world.cruise = false
	world.state = "dungeon"
	await world.ui.say("sys", "", "【终点就在眼前。冲线前，绿毛怪仍会不断刷新。】")
	var b := Battle.new()
	world.add_child(b)
	var won: bool = await b.run(world, def.get("monster", "green_hair"), {"respawn": true, "n": 1,
			"time_box": self, "end_prompt": "冲线", "points_each": int(def.get("points_each", 20))})
	kills += b.kill_count
	points += b.kill_count * int(def.get("points_each", 20))
	b.queue_free()
	finished = true
	world.ui.toast("冲线！剩余时间 %d 秒" % int(time_left))


func _results() -> void:
	var rows: Array = []
	for r in def.get("racers", []):
		rows.append({"name": r.get("name", "?"), "points": int(r.get("points", 0))})
	rows.append({"name": GS.nick, "points": points, "me": true})
	rows.sort_custom(func(a, b): return a["points"] > b["points"])
	var rank := 1
	var my_rank := rows.size()
	var v := VBoxContainer.new()
	for r in rows:
		if r.get("me", false):
			my_rank = rank
		if rank <= 3 or r.get("me", false):
			v.add_child(UITheme.label("第%d名  %s  %d积分" % [rank, r["name"], r["points"]], UITheme.PINK if r.get("me", false) else (UITheme.GOLD if rank == 1 else UITheme.TEXT)))
		rank += 1
	GS.flags["dg_rank"] = my_rank
	var coins := 0.0
	for rw in def.get("rewards", []):
		if my_rank <= int(rw.get("rank", 0)):
			coins = float(rw.get("coins", 0))
			break
	if coins > 0:
		GS.coins += coins
		GS.changed.emit("coins")
		v.add_child(UITheme.label("奖励：%s求生币" % DB._num(coins), UITheme.SYS))
	v.add_child(UITheme.label("击杀%d  积分%d" % [kills, points], UITheme.DIM))
	await world.ui.popup(def.get("name", "") + " 结算", v)
