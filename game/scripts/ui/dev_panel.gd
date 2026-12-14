class_name DevPanel
extends Control
## Developer tool (F12, or tap the day label 5 times on a phone): jump to a
## day, set the clock and stats, give items, change the vehicle, spawn road
## things, start battles / the dungeon and play any story scene.

var content: VBoxContainer
var _scene_filter := ""
var _scene_box: VBoxContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	position = Vector2.ZERO
	size = Vector2(GameUI.W, GameUI.H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.6)
	shade.size = size
	add_child(shade)
	var frame := PanelContainer.new()
	var mx := 30.0 if not GameUI.narrow else 4.0
	var my := 14.0 if not GameUI.narrow else 4.0
	frame.position = Vector2(mx, my)
	frame.size = Vector2(GameUI.W - mx * 2, GameUI.H - my * 2)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.04, 0.96)
	sb.border_color = Color(0.9, 0.5, 0.2)
	sb.set_border_width_all(2)
	sb.set_content_margin_all(8)
	frame.add_theme_stylebox_override("panel", sb)
	add_child(frame)
	var v := VBoxContainer.new()
	frame.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var t := UITheme.label("开发者工具", Color(1, 0.6, 0.3), 16)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(UITheme.button("关闭 (F12)", close, 90))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	content = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(content)
	_build()
	get_tree().paused = true


func close() -> void:
	get_tree().paused = false
	queue_free()


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_F12, KEY_ESCAPE]:
		close()
		get_viewport().set_input_as_handled()


func _world() -> RoadWorld:
	return Story.world as RoadWorld


func _sec(title: String) -> HFlowContainer:
	content.add_child(UITheme.label(title, UITheme.GOLD, 13))
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 4)
	f.add_theme_constant_override("v_separation", 4)
	content.add_child(f)
	return f


func _b(parent: Control, text: String, cb: Callable, w := 0) -> Button:
	var b := UITheme.button(text, cb, w)
	parent.add_child(b)
	return b


## Run something on the live world after the panel is closed.
func _then(cb: Callable) -> void:
	get_tree().paused = false
	visible = false
	await get_tree().process_frame
	cb.call()
	queue_free()


func _build() -> void:
	_build_items()
	# phones: nothing in here may be wider than the screen
	for l in content.find_children("*", "Label", true, false):
		(l as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for o in content.find_children("*", "OptionButton", true, false):
		(o as OptionButton).fit_to_longest_item = false
		(o as OptionButton).clip_text = true
		(o as OptionButton).custom_minimum_size.x = minf(260.0, GameUI.W - 120.0)


func _build_items() -> void:
	var w := _world()
	content.add_child(UITheme.label("第%d天 %s  今日%.1f/%dkm  总%.1fkm  状态:%s  剧情运行:%s" % [GS.day, GS.clock_text(), GS.km_today, int(GS.km_required()), GS.km_total, w.state if w else "-", str(Story.running)], UITheme.TEXT))

	var f := _sec("进度：跳到某一天的早上（会补齐之前几天的载具、武器、配件和任务）")
	for d in range(1, 8):
		_b(f, "第%d天" % d, func(): _then(func(): if _world(): _world().dev_goto_day(d)), 60)

	f = _sec("时间与里程")
	for h in [8, 12, 18, 20]:
		_b(f, "%02d:00" % h, func(): GS.minute = h * 60; GS.changed.emit("time"); _refresh())
	_b(f, "20:55", func(): GS.minute = 20 * 60 + 55; _refresh())
	_b(f, "+1小时", func(): GS.advance_minutes(60); _refresh())
	_b(f, "+10km", func(): GS.km_today += 10; GS.km_total += 10; _refresh())
	_b(f, "跑满今日里程", func(): var need := GS.km_required() - GS.km_today; if need > 0: GS.km_today += need; GS.km_total += need; _refresh())
	_b(f, "立即入夜", func(): _then(func(): GS.minute = GS.NIGHT_START))
	_b(f, "结束这一天", func(): _then(func(): if _world(): _world().end_day()))

	f = _sec("状态")
	_b(f, "健康满", func(): GS.health = 100.0; GS.changed.emit("stats"); _refresh())
	_b(f, "疲劳清零", func(): GS.fatigue = 0.0; GS.changed.emit("stats"); _refresh())
	_b(f, "求生币+100", func(): GS.stat_add("coins", 100); _refresh())
	_b(f, "三属性+5", func(): for k in ["str", "con", "agi"]: GS.stat_add(k, 5, true); _refresh())
	_b(f, "电量满", func(): GS.vehicle["charge"] = 100.0; GS.changed.emit("vehicle"); _refresh())
	var god: bool = GS.flags.get("dev_god", false)
	_b(f, "无敌：" + ("开" if god else "关"), func(): GS.flags["dev_god"] = not GS.flags.get("dev_god", false); _refresh())
	_b(f, "剧情自动播放：" + ("开" if GameUI.autoplay else "关"), func(): GameUI.autoplay = not GameUI.autoplay; _refresh())
	for ts in [1.0, 2.0, 4.0, 8.0]:
		var tb := _b(f, "速度×%d" % int(ts), func(): Engine.time_scale = ts; _refresh())
		tb.modulate = Color(1.5, 1.2, 0.6) if is_equal_approx(Engine.time_scale, ts) else Color.WHITE

	f = _sec("物品")
	var pick := OptionButton.new()
	var ids: Array = DB.items.keys()
	ids.sort()
	for id in ids:
		pick.add_item("%s (%s)" % [DB.item_name(id), id])
		pick.set_item_metadata(pick.item_count - 1, id)
	f.add_child(pick)
	var n := SpinBox.new()
	n.min_value = 1
	n.max_value = 999
	n.value = 1
	f.add_child(n)
	_b(f, "给予", func(): GS.give(str(pick.get_item_metadata(pick.selected)), int(n.value)); _refresh())
	_b(f, "新手物资包", func():
		GS.give_all({"compressed_biscuit": 10, "mineral_water": 10, "battery": 3, "iron_block": 20, "nail": 30, "rubber": 5, "glass": 5, "plastic": 5}, true)
		_refresh())
	for wid in DB.weapons:
		_b(f, "装备" + str(DB.weapons[wid].get("name", wid)), func():
			if not GS.has(wid): GS.give(wid, 1, true)
			GS.weapon = wid
			GS.changed.emit("weapon")
			_refresh())

	f = _sec("载具")
	for bid in DB.vehicles.get("bodies", {}):
		_b(f, str(DB.vehicles["bodies"][bid].get("name", bid)), func():
			GS.set_body(bid)
			if _world(): _world().refresh_vehicle(true)
			_refresh())
	for look in ["blue", "pink"]:
		_b(f, "外观:" + look, func(): GS.vehicle["look"] = look; if _world(): _world().refresh_vehicle(false); _refresh())
	for pid in DB.vehicles.get("parts", {}):
		var on := GS.has_part(pid)
		var pb := _b(f, ("✓" if on else "") + str(DB.vehicles["parts"][pid].get("name", pid)), func():
			if GS.has_part(pid):
				GS.vehicle["parts"].erase(pid)
			else:
				GS.add_part(pid)
			if _world(): _world().refresh_vehicle(false)
			_refresh())
		pb.modulate = Color(0.7, 1.4, 0.7) if on else Color.WHITE

	f = _sec("刷物体（出现在前方）")
	for tier in ["wood", "bronze", "silver", "gold"]:
		_b(f, "箱子:" + tier, func(): _then(func(): _world().spawn({"spawn": "box", "sub": tier, "ahead": 12.0})))
	_b(f, "红绿灯", func(): _then(func(): _world().spawn({"spawn": "light", "ahead": 18.0})))
	for st in DB.stations:
		_b(f, "站点:" + str(DB.stations[st].get("name", st)), func(): _then(func(): _world().spawn({"spawn": "station", "sub": st, "name": str(DB.stations[st].get("name", st)), "ahead": 20.0})))
	for k in ["rock", "wreck", "nails", "car"]:
		_b(f, k, func(): _then(func(): _world().spawn({"spawn": k, "sub": k, "ahead": 14.0, "lane": 1})))
	for m in DB.monsters:
		_b(f, "怪:" + str(DB.monsters[m].get("name", m)), func(): _then(func(): _world().spawn({"spawn": "monster", "sub": m, "ahead": 12.0, "lane": 1})))
	_b(f, "怪物过马路", func(): _then(func(): _world().spawn({"spawn": "monsters_cross", "sub": "green_hair", "ahead": 16.0, "n": 5})))
	_b(f, "平行公路", func(): _then(func(): GS.flags.erase("parallel_day"); _world().traffic.parallel_event({"force": true, "ahead": 12.0})))
	_b(f, "收破烂车", func(): _then(func(): _world().traffic._spawn_junk(1)))
	_b(f, "红绿灯路口", func(): _then(func(): _world().stage("traffic_light", {"ahead": 12.0})))

	f = _sec("直接进站（跳过开车过去）")
	for st in DB.stations:
		_b(f, "进:" + str(DB.stations[st].get("name", st)), func(): _then(func(): _world().enter_station(st)))

	f = _sec("战斗 / 副本")
	for m in DB.monsters:
		_b(f, "打" + str(DB.monsters[m].get("name", m)), func(): _then(func(): _world().battle(m, {})))
	for dg in DB.dungeons:
		_b(f, "副本:" + str(DB.dungeons[dg].get("name", dg)), func(): _then(func(): _world().enter_dungeon(dg)))

	content.add_child(UITheme.label("剧情场景（点击播放）", UITheme.GOLD, 13))
	var filt := LineEdit.new()
	filt.placeholder_text = "筛选场景 id，比如 d4_"
	filt.text = _scene_filter
	filt.text_changed.connect(func(t): _scene_filter = t; _fill_scenes())
	content.add_child(filt)
	_scene_box = VBoxContainer.new()
	content.add_child(_scene_box)
	_fill_scenes()

	content.add_child(UITheme.label("标记 flags：" + JSON.stringify(GS.flags).left(600), UITheme.DIM))


func _fill_scenes() -> void:
	for c in _scene_box.get_children():
		c.queue_free()
	var all: Array = []
	for d in DB.days:
		for id in DB.days[d].get("scenes", {}):
			all.append(id)
	for id in DB.common.get("scenes", {}):
		all.append(id)
	all.sort()
	var flow := HFlowContainer.new()
	_scene_box.add_child(flow)
	var shown := 0
	for id in all:
		if _scene_filter != "" and not str(id).contains(_scene_filter):
			continue
		shown += 1
		if shown > 120:
			break
		_b(flow, id, func(): _then(func(): Story.play(id)))


func _refresh() -> void:
	for c in content.get_children():
		c.queue_free()
	_build()
