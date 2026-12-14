extends Node
## Runs story scenes (arrays of commands, design/GDD.md §6.1) and fires the
## day's triggers. `ui` and `world` are set by the scenes that present them.

signal scene_started(id: String)
signal scene_finished(id: String)

var ui: Node = null       # presenter: say / choose / banner / ask / panel
var world: Node = null    # current world: spawn / battle / station / dungeon / end_day

var running := false
var _queue: Array = []    # [id, cmds]
var _expr_cache := {}


# ---------------------------------------------------------------------------
# queue
# ---------------------------------------------------------------------------

func play(id: String) -> void:
	var cmds := DB.scene(id)
	if cmds.is_empty():
		push_warning("story: no scene " + id)
		return
	_enqueue(id, cmds)


func run(cmds: Array) -> void:
	_enqueue("(inline)", cmds)


func _enqueue(id: String, cmds: Array) -> void:
	_queue.append([id, cmds])
	if not running:
		_pump()


func _pump() -> void:
	running = true
	while not _queue.is_empty():
		var job: Array = _queue.pop_front()
		scene_started.emit(job[0])
		var stg: Dictionary = DB.staging.get(str(job[0]), {})
		if stg.has("pre"):
			await _exec(stg["pre"])
		await _exec(job[1])
		if stg.has("post"):
			await _exec(stg["post"])
		scene_finished.emit(job[0])
	running = false
	idle.emit()


func clear() -> void:
	_queue.clear()


signal idle

## Run and wait until the whole queue (including this) has finished.
## When called from inside a running scene (e.g. a station opened by a
## story command) the commands run nested instead of queueing behind it.
func run_and_wait(cmds: Array) -> void:
	if running:
		await _exec(cmds)
		return
	run(cmds)
	await wait_idle()


func play_and_wait(id: String) -> void:
	await run_and_wait(DB.scene(id))


func wait_idle() -> void:
	while running:
		await idle


# ---------------------------------------------------------------------------
# triggers
# ---------------------------------------------------------------------------

func check_triggers() -> void:
	var d := DB.day_info(GS.day)
	for t in d.get("triggers", []):
		var when: Dictionary = t.get("when", {})
		if when.has("on"):
			continue
		if _fired(t):
			continue
		var ok := false
		if when.has("km"):
			ok = GS.km_today >= float(when["km"])
		elif when.has("time"):
			ok = GS.minute >= _parse_time(when["time"])
		if ok and _cond(t.get("if", "")):
			_fire(t)


## Event triggers: night, morning, box_opened (tier), station_enter/exit
## (station), battle_won (enemy), item (id), dungeon_done (id) ...
func notify(event: String, data: Dictionary = {}) -> void:
	var d := DB.day_info(GS.day)
	for t in d.get("triggers", []):
		var when: Dictionary = t.get("when", {})
		if when.get("on", "") != event or _fired(t):
			continue
		var match_all := true
		for k in when:
			if k == "on":
				continue
			if str(data.get(k, "")) != str(when[k]):
				match_all = false
		if match_all and _cond(t.get("if", "")):
			_fire(t)


func _fired(t: Dictionary) -> bool:
	return t.get("once", true) and GS.fired.has(t["id"])


func _fire(t: Dictionary) -> void:
	GS.fired[t["id"]] = true
	if t.has("scene"):
		play(t["scene"])
	elif t.has("do"):
		run(t["do"])


func _parse_time(s: String) -> int:
	var p := s.split(":")
	return int(p[0]) * 60 + (int(p[1]) if p.size() > 1 else 0)


# ---------------------------------------------------------------------------
# conditions (Godot Expression with the helpers below)
# ---------------------------------------------------------------------------

func _cond(expr: String) -> bool:
	if expr.strip_edges() == "":
		return true
	var e: Expression = _expr_cache.get(expr)
	if e == null:
		e = Expression.new()
		if e.parse(expr, ["day", "hour", "km", "km_total", "coins"]) != OK:
			push_error("story condition: %s (%s)" % [expr, e.get_error_text()])
			return false
		_expr_cache[expr] = e
	var r: Variant = e.execute([GS.day, GS.hour(), GS.km_today, GS.km_total, GS.coins], self)
	if e.has_execute_failed():
		push_error("story condition failed: " + expr)
		return false
	return bool(r)


func has(id: String, n: int = 1) -> bool: return GS.has(id, n)
func count(id: String) -> int: return GS.count(id)
func flag(name: String) -> bool: return bool(GS.flags.get(name, false))
func val(name: String) -> Variant: return GS.flags.get(name, 0)
func mem(npc: String, key: String) -> Variant: return GS.mem(npc, key)
func favor(npc: String) -> int: return int(GS.npc_state(npc)["favor"])
func stat(name: String) -> float: return GS.stat(name)
func title(id: String) -> bool: return GS.titles.has(id)
func quest_done(id: String) -> bool: return GS.quest_done(id)
func blocked(npc: String) -> bool: return GS.is_blocked(npc)
func part(p: String) -> bool: return GS.has_part(p)
func body(b: String) -> bool: return GS.vehicle["body"] == b
func look(l: String) -> bool: return GS.vehicle["look"] == l
func job(j: String) -> bool: return GS.job == j
func friend(npc: String) -> bool: return GS.friends.has(npc)
func rand() -> float: return randf()
func day() -> int: return GS.day
func km() -> float: return GS.km_today


# ---------------------------------------------------------------------------
# executor
# ---------------------------------------------------------------------------

func _exec(cmds: Array) -> void:
	var i := 0
	while i < cmds.size():
		var c: Variant = cmds[i]
		i += 1
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var r: Variant = await _do(c)
		if typeof(r) == TYPE_STRING and r == "__stop":
			return


func _do(c: Dictionary) -> Variant:
	if c.has("if") and not c.has("then") and not c.has("else"):
		# guard on any command: {"say": .., "if": "cond"}
		if not _cond(c["if"]):
			return null
	if c.has("sys"):
		await _say("sys", "", c["sys"])
	elif c.has("narr"):
		await _say("narr", "", c["narr"])
	elif c.has("think"):
		await _say("think", GS.real_name, c["think"])
	elif c.has("me"):
		await _say("me", GS.real_name, c["me"])
	elif c.has("say"):
		var who: String = c["say"]
		GS.npc_state(who)["met"] = true
		await _say("npc", DB.npc_name(who), c.get("t", ""), who)
	elif c.has("banner"):
		if ui: ui.banner(_fmt(c["banner"]))
		Chat.post("hall", "系统", _fmt(c["banner"]), true)
	elif c.has("choice"):
		var opts: Array = []
		for o in c["choice"]:
			if _cond(o.get("if", "")):
				opts.append(o)
		if opts.is_empty():
			return null
		var labels: Array = opts.map(func(o): return _fmt(o.get("t", "…")))
		var idx := 0
		if ui:
			idx = await ui.choose(labels, _fmt(c.get("prompt", "")))
		var picked: Dictionary = opts[idx]
		if picked.has("do"):
			var r: Variant = await _exec_sub(picked["do"])
			if typeof(r) == TYPE_STRING and r == "__stop":
				return r
	elif c.has("if"):
		var branch: Array = c.get("then", []) if _cond(c["if"]) else c.get("else", [])
		var r2: Variant = await _exec_sub(branch)
		if typeof(r2) == TYPE_STRING and r2 == "__stop":
			return r2
	elif c.has("give"):
		var g: Dictionary = c["give"]
		GS.give_all(g, c.get("quiet", false))
		_quest_items()
	elif c.has("take"):
		var t: Dictionary = c["take"]
		for k in t:
			GS.take(k, int(t[k]), c.get("quiet", false))
	elif c.has("stat"):
		var s: Dictionary = c["stat"]
		for k in s:
			GS.stat_add(k, float(s[k]), c.get("quiet", false))
	elif c.has("bag"):
		GS.bag_slots += int(c["bag"])
		if ui: ui.toast("背包扩容+%d格，当前%d格" % [int(c["bag"]), GS.bag_slots])
		GS.changed.emit("bag")
	elif c.has("set"):
		GS.flags[c["set"]] = c.get("v", true)
		GS.changed.emit("flags")
	elif c.has("add"):
		GS.flags[c["add"]] = float(GS.flags.get(c["add"], 0)) + float(c.get("v", 1))
	elif c.has("mem"):
		GS.set_mem(c["mem"], c.get("k", "note"), c.get("v", true))
	elif c.has("log"):
		GS.npc_log(c["log"], _fmt(c.get("t", "")))
	elif c.has("favor"):
		var who2: String = c["favor"]
		GS.favor_add(who2, int(c.get("d", 0)))
		if DB.npc(who2).get("kind", "player") == "monster" and GS.flags.get("favor_unlocked", false):
			var st := GS.npc_state(who2)
			if ui: ui.toast("%s对您的好感度%s%d点，目前好感度为%d" % [DB.npc_name(who2), "上升" if c.get("d", 0) >= 0 else "下降", absi(int(c.get("d", 0))), int(st["favor"])])
	elif c.has("friend"):
		GS.add_friend(c["friend"])
		if ui: ui.toast("已添加好友：" + DB.npc_name(c["friend"]))
	elif c.has("block"):
		GS.set_mem(c["block"], "blocked", true)
		if ui: ui.toast("已拉黑：" + DB.npc_name(c["block"]))
	elif c.has("title"):
		GS.add_title(c["title"])
		if c.get("equip", false):
			GS.equip_title(c["title"])
	elif c.has("equip_title"):
		GS.equip_title(c["equip_title"])
	elif c.has("job"):
		GS.job = c["job"]
		GS.changed.emit("stats")
	elif c.has("nick"):
		var nn: String = c["nick"]
		if nn == "?" and ui:
			nn = await ui.input_text(_fmt(c.get("prompt", "请输入新的昵称")), c.get("default", GS.nick))
		GS.nick = nn if nn != "" and nn != "?" else c.get("default", GS.nick)
		GS.changed.emit("stats")
	elif c.has("quest"):
		var qid: String = c["quest"]
		if c.has("done"):
			GS.quest_objective(qid, c["done"])
		else:
			GS.quest_start(qid)
			if ui and c.get("start", true):
				ui.toast("新任务：" + DB.quest_by_id.get(qid, {}).get("title", qid))
	elif c.has("chat"):
		Chat.post(c["chat"], c.get("from", "random"), _fmt(c.get("t", "")), c.get("sys_msg", false))
		if c.has("wait"):
			await get_tree().create_timer(float(c["wait"])).timeout
	elif c.has("pm"):
		Chat.pm(c["pm"], _fmt(c.get("t", "")), c.get("from_me", false))
		if c.has("wait"):
			await get_tree().create_timer(float(c["wait"])).timeout
	elif c.has("offer"):
		Chat.add_offer(c["offer"])
	elif c.has("listing"):
		Chat.add_listing(c["listing"])
	elif c.has("gift"):
		var gd: Dictionary = c["gift"]
		var accept := true
		if ui:
			accept = await ui.ask("【玩家%s向您投送了一份礼物，请问是否接收？】" % DB.npc_name(gd.get("from", "")), "接收", "拒绝")
		if accept:
			GS.give_all(gd.get("items", {}))
			if gd.has("then"):
				await _exec_sub(gd["then"])
		elif gd.has("else"):
			await _exec_sub(gd["else"])
	elif c.has("ask"):
		var yes := true
		if ui:
			yes = await ui.ask(_fmt(c["ask"]), c.get("yes", "是"), c.get("no", "否"))
		var r3: Variant = await _exec_sub(c.get("then", []) if yes else c.get("else", []))
		if typeof(r3) == TYPE_STRING and r3 == "__stop":
			return r3
	elif c.has("toast"):
		if ui: ui.toast(_fmt(c["toast"]))
	elif c.has("panel"):
		if ui: await ui.open_panel(c["panel"], c.get("wait_close", false))
	elif c.has("wait"):
		await get_tree().create_timer(float(c["wait"])).timeout
	elif c.has("goto"):
		# jump: run the target scene, then end the current one
		await _exec_sub(DB.scene(c["goto"]))
		return "__stop"
	elif c.has("stop"):
		return "__stop"
	elif c.has("vehicle"):
		GS.set_body(c["vehicle"])
		if c.has("look"):
			GS.vehicle["look"] = c["look"]
		if world and world.has_method("refresh_vehicle"):
			world.refresh_vehicle(c.get("fx", true))
	elif c.has("look"):
		GS.vehicle["look"] = c["look"]
		GS.changed.emit("vehicle")
		if world and world.has_method("refresh_vehicle"):
			world.refresh_vehicle(c.get("fx", true))
	elif c.has("part"):
		GS.add_part(c["part"])
		if world and world.has_method("refresh_vehicle"):
			world.refresh_vehicle(true)
	elif c.has("weapon"):
		GS.give(c["weapon"], 1, true)
		if c.get("equip", true):
			GS.weapon = c["weapon"]
		GS.changed.emit("weapons")
	elif c.has("outfit"):
		GS.outfit = c["outfit"]
		GS.changed.emit("outfit")
	elif c.has("spawn"):
		if world and world.has_method("spawn"):
			world.spawn(c)
	elif c.has("battle"):
		var won := true
		if world and world.has_method("battle"):
			won = await world.battle(c["battle"], c)
		var r4: Variant = await _exec_sub(c.get("then", []) if won else c.get("lose", []))
		if typeof(r4) == TYPE_STRING and r4 == "__stop":
			return r4
	elif c.has("stage"):
		if world and world.has_method("stage"):
			await world.stage(str(c["stage"]), c)
	elif c.has("station"):
		if world and world.has_method("enter_station"):
			await world.enter_station(c["station"])
	elif c.has("dungeon"):
		if world and world.has_method("enter_dungeon"):
			await world.enter_dungeon(c["dungeon"])
	elif c.has("boost"):
		if world and world.has_method("boost"):
			world.boost(float(c["boost"]), float(c.get("hours", 1)))
	elif c.has("drive"):
		if world and world.has_method("set_autodrive"):
			world.set_autodrive(c["drive"])
	elif c.has("time_add"):
		GS.advance_minutes(float(c["time_add"]))
		GS.changed.emit("clock")
	elif c.has("time"):
		GS.minute = _parse_time(c["time"])
		GS.changed.emit("clock")
	elif c.has("km"):
		GS.km_today += float(c["km"])
		GS.km_total += float(c["km"])
	elif c.has("save"):
		GS.save_game()
	elif c.has("end_day"):
		if world and world.has_method("end_day"):
			await world.end_day()
	elif c.has("call"):
		# escape hatch for one-off code: world.<method>(args...)
		if world and world.has_method(c["call"]):
			var r5: Variant = world.callv(c["call"], c.get("args", []))
			if r5 is Signal:
				await r5
	elif c.has("leaderboard"):
		if ui: await ui.leaderboard()
	elif c.has("ending"):
		if ui: await ui.ending(c["ending"])
	else:
		push_warning("story: unknown command %s" % str(c.keys()))
	return null


func _exec_sub(cmds: Array) -> Variant:
	for c in cmds:
		if typeof(c) != TYPE_DICTIONARY:
			continue
		var r: Variant = await _do(c)
		if typeof(r) == TYPE_STRING and r == "__stop":
			return r
	return null


func _say(kind: String, speaker: String, text: String, who: String = "") -> void:
	text = _fmt(text)
	if kind == "sys":
		Chat.log_sys(text)
	if ui:
		await ui.say(kind, speaker, text, who)


## {nick} {name} {day} {km} {coins} placeholders
func _fmt(s: String) -> String:
	if not s.contains("{"):
		return s
	return s.format({"nick": GS.nick, "name": GS.real_name, "day": GS.day, "km": int(GS.km_today),
			"km_total": int(GS.km_total), "coins": DB._num(GS.coins), "vehicle": GS.vehicle_name()})


func _quest_items() -> void:
	# objectives of type "have" complete themselves when the items arrive
	for qid in GS.quests:
		var q: Dictionary = GS.quests[qid]
		if q["state"] != "active":
			continue
		for o in DB.quest_by_id.get(qid, {}).get("objectives", []):
			if o.get("type", "") == "have" and not q["done"].has(o["id"]) and GS.has_all(o.get("items", {})):
				GS.quest_objective(qid, o["id"])
