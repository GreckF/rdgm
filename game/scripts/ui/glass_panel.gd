class_name GlassPanel
extends Control
## 光屏: the player's system screen. Tabs: 面板 背包 载具 制作 公屏 交易 任务 好友.

signal closed

const TABS := [["stats", "面板"], ["bag", "背包"], ["vehicle", "载具"], ["craft", "制作"],
		["chat", "公屏"], ["trade", "交易"], ["quests", "任务"], ["friends", "好友"], ["help", "说明"]]

var tab := "stats"
var tabbar: HFlowContainer
var content: VBoxContainer
var scroll: ScrollContainer
var footer: HFlowContainer
var frame: PanelContainer
var _was_narrow := false
var chat_ch := "hall"
var pm_with := ""
var _input: LineEdit
var trade_filter := "all"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	frame = PanelContainer.new()
	# the system screen is translucent blue glass inside the iron frame
	var glass := StyleBoxFlat.new()
	glass.bg_color = Color(0.04, 0.09, 0.14, 0.94)
	glass.border_color = Color(0.45, 0.7, 0.85, 0.8)
	glass.set_border_width_all(2)
	glass.set_content_margin_all(10)
	glass.shadow_color = Color(0.3, 0.6, 0.9, 0.25)
	glass.shadow_size = 8
	frame.add_theme_stylebox_override("panel", glass)
	add_child(frame)
	var v := VBoxContainer.new()
	frame.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	tabbar = HFlowContainer.new()
	tabbar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(tabbar)
	for t in TABS:
		var b := UITheme.button(t[1], _set_tab.bind(t[0]), 0)
		b.custom_minimum_size = Vector2(66 if not GameUI.narrow else 56, 30)
		b.toggle_mode = true
		b.set_meta("tab", t[0])
		tabbar.add_child(b)
	var xb := UITheme.button("×", close, 32)
	xb.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	xb.custom_minimum_size.y = 30
	top.add_child(xb)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	content = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	footer = HFlowContainer.new()
	v.add_child(footer)
	_place()
	_was_narrow = GameUI.narrow
	(Story.ui as GameUI).layout_changed.connect(func():
		_place()
		if visible and _was_narrow != GameUI.narrow:
			_render()
			_place.call_deferred()   # once the old, wider content is gone
		_was_narrow = GameUI.narrow)
	Chat.message.connect(func(_c, _m): if visible and tab in ["chat"]: _render())
	Chat.listings_changed.connect(func(): if visible and tab == "trade": _render())
	Chat.offers_changed.connect(func(): if visible and tab == "trade": _render())
	GS.item_changed.connect(func(_a, _b, _c): if visible and tab in ["bag", "craft", "vehicle", "stats", "trade"]: _render.call_deferred())
	Chat.unread_changed.connect(_badges)


var _sz := Vector2(840, 504)


## The glass fills a phone screen; on a big screen it keeps its 840x504.
func _place() -> void:
	var m := 4.0 if GameUI.narrow else 8.0
	var sz := Vector2(minf(840.0, GameUI.W - m * 2), minf(504.0, GameUI.H - m * 2))
	if GameUI.narrow:
		sz.y = GameUI.H - m * 2   # a phone: the whole screen
	_sz = sz
	frame.custom_minimum_size = sz
	frame.size = sz
	frame.position = ((Vector2(GameUI.W, GameUI.H) - sz) / 2.0).floor()


## Min width for a wrapping label that also expands: `px` (capped to the
## glass minus `reserve` for its row-mates) on big screens; on a phone 0,
## so the row decides and nothing pushes past the glass.
func _mw(px: float, reserve: float) -> float:
	return 0.0 if GameUI.narrow else minf(px, _cw() - reserve)


## Usable text width inside the glass (frame margins and scrollbar off).
func _cw() -> float:
	return _sz.x - 34.0   # the intended size: frame.size can still be stretched by old content


func open(t: String) -> void:
	t = {"status": "stats", "panel": "stats", "inventory": "bag", "hall": "chat"}.get(t, t)
	visible = true
	_set_tab(t)


func close() -> void:
	visible = false
	closed.emit()


func _unhandled_input(e: InputEvent) -> void:
	if visible and e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()


func _set_tab(t: String) -> void:
	tab = t
	for b in tabbar.get_children():
		b.button_pressed = b.get_meta("tab") == t
	_render()
	_badges()


## Unread counts on the tab buttons: private chats / group on 公屏, pending
## trade requests on 交易.
func _badges() -> void:
	if not tabbar:
		return
	for b in tabbar.get_children():
		var id: String = b.get_meta("tab")
		var base := ""
		for t in TABS:
			if t[0] == id:
				base = t[1]
		var n := 0
		if id == "chat":
			n = int(Chat.unread["pm"]) + int(Chat.unread.get("group", 0))
		elif id == "trade":
			n = Chat.offers.size()
		(b as Button).text = base if n == 0 else "%s %d" % [base, n]
		(b as Button).modulate = Color(1.5, 1.2, 0.6) if n > 0 else Color.WHITE


## A framed box inside the glass; returns its inner VBox.
func _card(border: Color, parent: Control = null, bg := Color(0.06, 0.12, 0.18, 0.9)) -> VBoxContainer:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	sb.set_content_margin_all(6)
	pc.add_theme_stylebox_override("panel", sb)
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	(parent if parent else content).add_child(pc)
	var v := VBoxContainer.new()
	pc.add_child(v)
	return v


func _wl(text: String, c: Color, w: float, parent: Control) -> Label:
	var l := UITheme.label(text, c)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = _mw(w, 100.0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(l)
	return l


func _clear() -> void:
	# detach at once so the old rows stop sizing the glass this frame
	for box in [content, footer]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()


func _l(text: String, c: Color = UITheme.TEXT, size := 12) -> Label:
	var l := UITheme.label(text, c, size)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = _cw()
	content.add_child(l)
	return l


func _row() -> HBoxContainer:
	var h := HBoxContainer.new()
	content.add_child(h)
	return h


func _render() -> void:
	_clear()
	match tab:
		"stats": _stats()
		"bag": _bag()
		"vehicle": _vehicle()
		"craft": _craft()
		"chat": _chat()
		"trade": _trade()
		"quests": _quests()
		"friends": _friends()
		"help": _help()
	scroll.scroll_vertical = 0 if tab != "chat" else 999999


# ---------------------------------------------------------------------------

func _stats() -> void:
	var ts := ""
	for t in GS.titles:
		ts += "〖%s〗" % GS.title_name(t)
	if GS.job == "junk":
		ts += "〖废品回收工〗"
	_l("【玩家：%s %s %d岁 %s" % [GS.real_name, GS.gender, GS.age, ts], UITheme.SYS)
	_l("网名：%s    ID：%s    第%d天" % [GS.nick, GS.player_id, GS.day], UITheme.DIM)
	var com: Dictionary = DB.panel_comments
	var stat_line := func(name: String, key: String, v: float) -> void:
		var note := ""
		for r in com.get(key, []):
			if v <= float(r.get("max", 999)):
				note = r.get("t", "")
				break
		var bonus := GS.title_bonus(key) if key in ["str", "con", "agi"] else 0.0
		_l("%s：%d%s%s" % [name, int(v), ("（+%d）" % int(bonus)) if bonus > 0 else "", ("  " + note) if note != "" else ""],
				UITheme.TEXT)
	stat_line.call("健康值", "health", GS.health)
	stat_line.call("疲劳值", "fatigue", GS.fatigue)
	stat_line.call("力量", "str", GS.stat("str"))
	stat_line.call("体质", "con", GS.stat("con"))
	stat_line.call("敏捷", "agi", GS.stat("agi"))
	_l("战斗力：%d" % GS.combat_power(), UITheme.GOLD)
	_l("载具：%s    电量 %d%%" % [GS.vehicle_name(), int(GS.vehicle.get("charge", 0))])
	var wname := "空手" if GS.weapon == "" else DB.item_name(GS.weapon) + ("+%d" % int(GS.weapon_lv.get(GS.weapon, 0)) if int(GS.weapon_lv.get(GS.weapon, 0)) > 0 else "")
	_l("武器：%s    求生币：%s    背包：%d/%d格" % [wname, DB._num(GS.coins), GS.used_slots(), GS.bag_slots])
	_l("今日里程：%d/%d公里    总里程：%d公里】" % [int(GS.km_today), int(GS.km_required()), int(GS.km_total)], UITheme.SYS)
	if GS.titles.size() > 0:
		_l(" ")
		_l("称号（佩戴一个生效）", UITheme.GOLD)
		for t in GS.titles:
			var td: Dictionary = DB.titles.get(t, {})
			var h := _row()
			var nl := UITheme.label("〖%s〗 %s" % [GS.title_name(t), td.get("desc", "")], UITheme.TEXT)
			nl.custom_minimum_size.x = _mw(600.0, 80.0)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			h.add_child(nl)
			if GS.title == t:
				h.add_child(UITheme.label("佩戴中", UITheme.GREEN))
			else:
				h.add_child(UITheme.button("佩戴", func(): GS.equip_title(t); _render(), 60))
	footer.add_child(UITheme.button("存档", func(): GS.save_game("manual"); Chat.log_sys("已存档"); Story.ui.toast("已存档"), 80))
	footer.add_child(UITheme.button("导出存档", func(): Story.ui.save_manager(false), 100))


func _bag() -> void:
	_l("背包 %d/%d格   求生币 %s" % [GS.used_slots(), GS.bag_slots, DB._num(GS.coins)], UITheme.GOLD)
	var ids: Array = GS.inv.keys()
	ids.sort_custom(func(a, b): return DB.item(a).get("kind", "") < DB.item(b).get("kind", ""))
	for id in ids:
		var it := DB.item(id)
		var h := _row()
		var nl := UITheme.label("%s ×%d" % [DB.item_name(id), GS.count(id)], UITheme.TEXT)
		nl.custom_minimum_size.x = 200
		h.add_child(nl)
		var dl := UITheme.label(it.get("desc", ""), UITheme.DIM)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if GameUI.narrow:
			# name + button on one line, the description under it
			nl.custom_minimum_size.x = 0
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			dl.custom_minimum_size.x = _cw() - 12.0
			var ind := MarginContainer.new()
			ind.add_theme_constant_override("margin_left", 12)
			ind.add_theme_constant_override("margin_bottom", 4)
			ind.add_child(dl)
			content.add_child(ind)
		else:
			dl.custom_minimum_size.x = _mw(440.0, 280.0)
			dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(dl)
		if it.get("kind", "") == "weapon":
			if GS.weapon == id:
				h.add_child(UITheme.label("装备中", UITheme.GREEN))
			else:
				h.add_child(UITheme.button("装备", func(): GS.weapon = id; GS.changed.emit("weapon"); _render(), 60))
		elif it.get("kind", "") == "clothing" and it.has("outfit"):
			h.add_child(UITheme.button("换上", func(): GS.outfit = it["outfit"]; GS.changed.emit("outfit"); Story.ui.toast("已换上" + DB.item_name(id)), 60))
		elif it.has("use"):
			h.add_child(UITheme.button("使用", func(): _use(id), 60))


func _use(id: String) -> void:
	var it := DB.item(id)
	if not it.get("keep", false):
		if not GS.take(id, 1, true):
			return
	close()
	await Story.run_and_wait(it.get("use", []))
	Story.notify("item_used", {"item": id})
	Story.ui.toast("使用了" + DB.item_name(id))


## A turning-in-place picture of a vehicle body (its baked sprite set).
func _veh_preview(body_id: String, parent: Control, caption: String, parts: Array) -> void:
	var bd: Dictionary = DB.vehicles.get("bodies", {}).get(body_id, {})
	var box := _card(Color(0.35, 0.55, 0.7), parent, Color(0.03, 0.05, 0.07, 0.95))
	box.add_child(UITheme.label(caption, UITheme.GOLD))
	var stage := Control.new()
	stage.custom_minimum_size = Vector2(minf(260.0, _cw() - 16.0), 170)
	stage.clip_contents = true
	box.add_child(stage)
	var ss := RM.sprite_set(str(bd.get("sprite", "veh_" + body_id)))
	if ss == null:
		stage.add_child(UITheme.label("（美术制作中）", UITheme.DIM))
		return
	var a := IsoActor.new()
	a.sprite_set = ss
	a.direction = 0
	a.shadow_opacity = 0.45
	var looks: Array = bd.get("looks", ["blue", "pink"])
	var look: String = GS.vehicle.get("look", "blue")
	if not looks.has(look):
		look = looks[0]
	a.hidden_layers = RoadVehicle.hidden_for(ss, bd, look, parts, true)
	a.position = Vector2(130, 130)
	a.scale = Vector2.ONE * (0.75 if body_id != "truck" else 0.55)
	stage.add_child(a)
	a.play.call_deferred("drive")
	box.add_child(UITheme.label("时速 %d km/h · 续航 %d km" % [int(bd.get("speed", 0)), int(bd.get("range_km", 0))], UITheme.DIM))


func _vehicle() -> void:
	var b := GS.body_data()
	var pics := HFlowContainer.new()
	content.add_child(pics)
	_veh_preview(GS.vehicle["body"], pics, "当前：" + GS.vehicle_name(), GS.vehicle["parts"])
	var up0: Dictionary = b.get("upgrade", {})
	if not up0.is_empty():
		var nb: String = up0.get("to", "")
		_veh_preview(nb, pics, "升级后：" + str(DB.vehicles.get("bodies", {}).get(nb, {}).get("name", nb)), GS.vehicle["parts"])
	_l(GS.vehicle_name(), UITheme.GOLD, 16)
	_l("%s    时速%dkm/h    续航%dkm/块电池    电量%d%%" % [b.get("desc", ""), int(b.get("speed", 50)), int(b.get("range_km", 50)), int(GS.vehicle.get("charge", 0))])
	_l("已装配件：" + ("、".join(GS.vehicle["parts"].map(func(p): return DB.vehicles.get("parts", {}).get(p, {}).get("name", p))) if GS.vehicle["parts"].size() > 0 else "无"))
	if GS.has("battery"):
		var h0 := _row()
		h0.add_child(UITheme.label("背包电池 ×%d" % GS.count("battery"), UITheme.TEXT))
		h0.add_child(UITheme.button("更换电池", func():
			if GS.take("battery", 1, true):
				GS.vehicle["charge"] = 100.0
				GS.flags["_batt_warned"] = false
				Story.ui.toast("电池已更换，电量100%")
				_render(), 90))
	# upgrades of the body
	var up: Dictionary = b.get("upgrade", {})
	if not up.is_empty():
		_l(" ")
		_l("升级 → %s" % DB.vehicles.get("bodies", {}).get(up.get("to", ""), {}).get("name", up.get("to", "")), UITheme.GOLD)
		var need: Dictionary = up.get("cost", {})
		var ok := GS.has_all(need)
		for id in need:
			var have := GS.count(id)
			_l("  %s  %d/%d" % [DB.item_name(id), have, int(need[id])], UITheme.GREEN if have >= int(need[id]) else UITheme.RED)
		if up.has("if") and not Story._cond(up["if"]):
			_l(up.get("locked", "条件未满足"), UITheme.DIM)
			ok = false
		var btn := UITheme.button("升级载具", func(): _upgrade_body(up), 140)
		btn.disabled = not ok
		content.add_child(btn)
	# parts that can be installed
	var parts: Dictionary = DB.vehicles.get("parts", {})
	var any := false
	for pid in parts:
		var p: Dictionary = parts[pid]
		if GS.has_part(pid):
			continue
		if not (p.get("bodies", []) as Array).has(GS.vehicle["body"]) and not p.get("bodies", []).is_empty():
			continue
		if p.has("if") and not Story._cond(p["if"]):
			continue
		if not any:
			_l(" ")
			_l("可装配件", UITheme.GOLD)
			any = true
		var h := _row()
		var nl := UITheme.label("%s：%s" % [p.get("name", pid), p.get("desc", "")], UITheme.TEXT)
		nl.custom_minimum_size.x = _mw(480.0, 170.0)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		h.add_child(nl)
		var cost: Dictionary = p.get("cost", {})
		h.add_child(UITheme.label(DB.items_text(cost), UITheme.DIM))
		var ib := UITheme.button("装配", func():
			if GS.take_all(cost, true):
				GS.add_part(pid)
				close()
				if Story.world: Story.world.refresh_vehicle(true)
				Story.ui.toast("装配成功：" + p.get("name", pid))
				Story.notify("part_added", {"part": pid}), 60)
		ib.disabled = not GS.has_all(cost)
		h.add_child(ib)


func _upgrade_body(up: Dictionary) -> void:
	if not GS.take_all(up.get("cost", {}), true):
		return
	close()
	var keep_look: String = GS.vehicle.get("look", "blue")
	GS.set_body(up["to"])
	GS.vehicle["look"] = keep_look
	await Story.ui.say("sys", "", "【恭喜玩家，载具升级成功：%s】" % GS.vehicle_name())
	if Story.world:
		Story.world.refresh_vehicle(true)
	Story.notify("vehicle_upgraded", {"body": up["to"]})
	if up.has("do"):
		await Story.run_and_wait(up["do"])


func _craft() -> void:
	if not GS.has_part("workbench") and not GS.has("workbench"):
		_l("需要制作台（垃圾站可以找到）。", UITheme.DIM)
	else:
		_l("制作台", UITheme.GOLD)
		for rid in DB.recipes:
			var r: Dictionary = DB.recipes[rid]
			if r.has("if") and not Story._cond(r["if"]):
				continue
			var h := _row()
			var out: Dictionary = r.get("out", {})
			var nl := UITheme.label("%s ← %s" % [DB.items_text(out), DB.items_text(r.get("in", {}))], UITheme.TEXT)
			nl.custom_minimum_size.x = _mw(640.0, 80.0)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			h.add_child(nl)
			var b := UITheme.button("制作", func():
				if GS.take_all(r.get("in", {}), true):
					GS.give_all(out)
					Story.notify("crafted", {"recipe": rid})
					_render(), 60)
			b.disabled = not GS.has_all(r.get("in", {}))
			h.add_child(b)
	# weapon upgrades
	_l(" ")
	_l("武器强化", UITheme.GOLD)
	var anyw := false
	for wid in DB.weapons:
		if not GS.has(wid):
			continue
		anyw = true
		var w: Dictionary = DB.weapons[wid]
		var lv := int(GS.weapon_lv.get(wid, 0))
		var ups: Array = w.get("upgrade", [])
		var h := _row()
		var dmg := float(w.get("atk", 5)) * (1.0 + 0.3 * lv)
		var nl := UITheme.label("%s +%d   攻击%d   %s" % [w.get("name", DB.item_name(wid)), lv, int(dmg), w.get("desc", "")], UITheme.TEXT)
		nl.custom_minimum_size.x = _mw(520.0, 170.0)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		h.add_child(nl)
		if lv < ups.size():
			var cost: Dictionary = ups[lv]
			h.add_child(UITheme.label(DB.items_text(cost), UITheme.DIM))
			var b := UITheme.button("强化", func():
				if GS.take_all(cost, true):
					GS.weapon_lv[wid] = lv + 1
					Story.ui.toast("%s 强化至 +%d" % [w.get("name", wid), lv + 1])
					Story.notify("weapon_up", {"weapon": wid, "lv": lv + 1})
					_render(), 60)
			b.disabled = not GS.has_all(cost)
			h.add_child(b)
		else:
			h.add_child(UITheme.label("已满级", UITheme.GREEN))
	if not anyw:
		_l("没有武器。", UITheme.DIM)


func _chat() -> void:
	if chat_ch == "pm" and pm_with != "":
		Chat.mark_read("pm:" + pm_with)
	else:
		Chat.mark_read(chat_ch)
	var hb := BoxContainer.new()
	hb.vertical = GameUI.narrow
	hb.add_theme_constant_override("separation", 8)
	content.add_child(hb)
	# left: channels, private chats with unread counts first (a wrapping row
	# above the messages on a phone)
	var left: Container
	if GameUI.narrow:
		left = HFlowContainer.new()
	else:
		left = VBoxContainer.new()
		left.custom_minimum_size.x = 150
		left.add_child(UITheme.label("频道", UITheme.DIM))
	hb.add_child(left)
	var chans: Array = [["hall", "", "大厅（%d人）" % Chat.zone_people]]
	if GS.groups.size() > 0:
		chans.append(["group", "", "小群"])
	var pmids: Array = Chat.pms.keys().filter(func(n): return not GS.is_blocked(n))
	pmids.sort_custom(func(a, b): return int(Chat.pm_unread.get(a, 0)) > int(Chat.pm_unread.get(b, 0)))
	for npc in pmids:
		chans.append(["pm", npc, DB.npc_name(npc)])
	for c in chans:
		var ch: String = c[0]
		var npc: String = c[1]
		var n := int(Chat.pm_unread.get(npc, 0)) if ch == "pm" else (int(Chat.unread.get("group", 0)) if ch == "group" else 0)
		var label: String = c[2] if n == 0 else "● %s  %d" % [c[2], n]
		var b := UITheme.button(label, func(): chat_ch = ch; pm_with = npc; _render(), 150 if not GameUI.narrow else 0)
		b.toggle_mode = true
		b.button_pressed = chat_ch == ch and pm_with == npc
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if n > 0:
			b.modulate = Color(1.6, 0.95, 1.2)
		left.add_child(b)
	# right: the conversation as bubbles
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(right)
	var title := "私聊 · " + DB.npc_name(pm_with) if chat_ch == "pm" else ("区域大厅" if chat_ch == "hall" else "小群")
	right.add_child(UITheme.label(title, UITheme.GOLD, 14))
	var msgs: Array = Chat.pms.get(pm_with, []) if chat_ch == "pm" else Chat.channels.get(chat_ch, [])
	if msgs.is_empty():
		right.add_child(UITheme.label("还没有消息。", UITheme.DIM))
	var start := maxi(0, msgs.size() - 60)
	for i in range(start, msgs.size()):
		var m: Dictionary = msgs[i]
		var mine: bool = m.get("me", false) or m.get("id", "") == "me" or (chat_ch != "pm" and m.get("from", "") == GS.nick)
		var sys: bool = m.get("sys", false)
		var row := HBoxContainer.new()
		right.add_child(row)
		if mine:
			var sp := Control.new()
			sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(sp)
		var border := UITheme.SYS if sys else (UITheme.PINK if mine else Color(0.35, 0.55, 0.7))
		var bg := Color(0.2, 0.08, 0.14, 0.9) if mine else (Color(0.16, 0.13, 0.04, 0.9) if sys else Color(0.06, 0.12, 0.18, 0.9))
		var v := _card(border, row, bg)
		(v.get_parent() as Control).size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		v.add_child(UITheme.label("%s  %s" % [m.get("from", ""), m.get("time", "")], border.lightened(0.2)))
		var body := str(m.get("t", m.get("text", "")))
		var t := UITheme.label(body, UITheme.TEXT)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.custom_minimum_size.x = mini(mini(420, int(_cw() * 0.8)), 14 + body.length() * 12)
		v.add_child(t)
	if chat_ch == "pm" and pm_with != "":
		footer.add_child(UITheme.button("拉黑", func():
			GS.npc_state(pm_with)["blocked"] = true
			GS.npc_log(pm_with, "被我拉黑")
			pm_with = ""
			chat_ch = "hall"
			_render(), 60))
	_input = LineEdit.new()
	_input.placeholder_text = "说点什么…（回车发送）"
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.custom_minimum_size.x = 150
	_input.text_submitted.connect(_send)
	footer.add_child(_input)
	footer.add_child(UITheme.button("发送", func(): _send(_input.text), 60))


func _send(t: String) -> void:
	t = t.strip_edges()
	if t == "":
		return
	if chat_ch == "pm" and pm_with != "":
		Chat.pm(pm_with, t, true)
	else:
		Chat.post(chat_ch, GS.nick, t)
	Story.notify("said", {"text": t, "ch": chat_ch})
	_render()


func _items_rich(d: Dictionary, check_have: bool) -> String:
	var parts := PackedStringArray()
	for id in d:
		var need := int(d[id])
		if check_have:
			var have := GS.count(id)
			parts.append("[color=%s]%s×%d[/color][color=#7f8a90]（有%d）[/color]" % ["#7ee07e" if have >= need else "#ff7070", DB.item_name(id), need, have])
		else:
			parts.append("[color=#ffd27a]%s×%d[/color]" % [DB.item_name(id), need])
	return "、".join(parts)


func _rich(text: String, parent: Control, w := 560.0) -> RichTextLabel:
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.scroll_active = false
	rt.custom_minimum_size.x = _mw(w, 110.0)
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.text = text
	parent.add_child(rt)
	return rt


func _trade() -> void:
	Chat.unread["trade"] = 0
	# 1) requests made to me: the important part, highlighted
	if Chat.offers.size() > 0:
		_l("★ 等你回复的交易请求（%d）" % Chat.offers.size(), UITheme.GOLD, 14)
		for o in Chat.offers.duplicate():
			var v := _card(Color(1.0, 0.8, 0.3), null, Color(0.16, 0.12, 0.04, 0.95))
			var h := HBoxContainer.new()
			v.add_child(h)
			var who: String = o.get("from", "")
			var pp := "res://assets/portraits/%s.png" % who
			if ResourceLoader.exists(pp):
				var tr := TextureRect.new()
				tr.texture = load(pp)
				tr.custom_minimum_size = Vector2(48, 48)
				tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
				h.add_child(tr)
			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h.add_child(info)
			info.add_child(UITheme.label(DB.npc_name(who), UITheme.PINK, 14))
			_rich("他给你：" + _items_rich(o.get("give", {}), false), info)
			_rich("要你的：" + _items_rich(o.get("want", {}), true), info)
			if str(o.get("text", "")) != "":
				_wl("「%s」" % Story._fmt(str(o["text"])), UITheme.DIM, 560, info)
			var bt := VBoxContainer.new()
			h.add_child(bt)
			var ok := UITheme.button("同意交易", func(): Chat.resolve_offer(o, true); _render(), 90)
			ok.disabled = not GS.has_all(o.get("want", {}))
			bt.add_child(ok)
			bt.add_child(UITheme.button("拒绝", func(): Chat.resolve_offer(o, false); _render(), 90))
			# a slow glow on the pending card
			var tw := (v.get_parent() as Node).create_tween().set_loops()
			tw.tween_property(v.get_parent(), "modulate", Color(1.25, 1.15, 0.85), 0.6)
			tw.tween_property(v.get_parent(), "modulate", Color.WHITE, 0.6)
	# 2) the trade hall
	var bar := _row()
	bar.add_child(UITheme.label("交易大厅", UITheme.GOLD, 14))
	for f in [["all", "全部"], ["can", "我能换的"], ["mine", "我的挂单"]]:
		var fid: String = f[0]
		var fb := UITheme.button(f[1], func(): trade_filter = fid; _render(), 80)
		fb.toggle_mode = true
		fb.button_pressed = trade_filter == fid
		bar.add_child(fb)
	var shown := 0
	for l in Chat.listings.duplicate():
		var mine: bool = l.get("mine", false)
		var can := not mine and GS.has_all(l["want"])
		if trade_filter == "mine" and not mine:
			continue
		if trade_filter == "can" and not can:
			continue
		shown += 1
		var border := UITheme.PINK if mine else (UITheme.GREEN if can else Color(0.3, 0.42, 0.5))
		var v := _card(border)
		var h2 := HBoxContainer.new()
		v.add_child(h2)
		var who: String = "我" if mine else (DB.npc_name(l.get("from", "")) if DB.npcs.has(l.get("from", "")) else l.get("from", ""))
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h2.add_child(info)
		_rich("[color=#9fc7e8]%s[/color]  出：%s   求：%s" % [who, _items_rich(l["give"], false), _items_rich(l["want"], not mine)], info, 640)
		if str(l.get("note", "")) != "":
			_wl(str(l["note"]), UITheme.DIM, 640, info)
		if mine:
			h2.add_child(UITheme.button("撤下", func(): Chat.cancel_listing(l); _render(), 60))
		else:
			var b := UITheme.button("交易", func():
				var r := Chat.take_listing(l)
				if r != "": Story.ui.toast(r)
				_render(), 60)
			b.disabled = not can
			h2.add_child(b)
	if shown == 0:
		_l("（没有符合条件的挂单）", UITheme.DIM)
	# 3) post a listing
	footer.add_child(UITheme.label("挂单：出", UITheme.DIM))
	var give := OptionButton.new()
	for id in GS.inv.keys():
		give.add_item("%s(%d)" % [DB.item_name(id), GS.count(id)])
		give.set_item_metadata(give.item_count - 1, id)
	footer.add_child(give)
	var gn := SpinBox.new()
	gn.min_value = 1
	gn.max_value = 99
	footer.add_child(gn)
	footer.add_child(UITheme.label("求", UITheme.DIM))
	var want := OptionButton.new()
	for id in ["compressed_biscuit", "mineral_water", "battery", "iron_block", "nail", "glass", "rubber", "plastic", "gasoline", "meat_bun", "electric_wire", "wood_block"]:
		if DB.items.has(id):
			want.add_item(DB.item_name(id))
			want.set_item_metadata(want.item_count - 1, id)
	footer.add_child(want)
	var wn := SpinBox.new()
	wn.min_value = 1
	wn.max_value = 99
	footer.add_child(wn)
	footer.add_child(UITheme.button("挂出", func():
		if give.item_count == 0 or want.item_count == 0:
			return
		var gid: String = give.get_item_metadata(give.selected)
		var wid: String = want.get_item_metadata(want.selected)
		var r := Chat.post_listing({gid: int(gn.value)}, {wid: int(wn.value)})
		if r != "": Story.ui.toast(r)
		_render(), 60))


func _quests() -> void:
	var any := false
	for qid in GS.quests:
		var q: Dictionary = GS.quests[qid]
		var d: Dictionary = DB.quest_by_id.get(qid, {})
		any = true
		_l(("【完成】" if q["state"] == "done" else "【进行中】") + d.get("title", qid), UITheme.GREEN if q["state"] == "done" else UITheme.GOLD)
		if d.has("desc"):
			_l("  " + d["desc"], UITheme.DIM)
		for o in d.get("objectives", []):
			var done: bool = q["done"].has(o["id"])
			_l("   %s %s" % ["☑" if done else "☐", o.get("t", o.get("text", o["id"]))], UITheme.TEXT if not done else UITheme.DIM)
	if not any:
		_l("暂无任务。", UITheme.DIM)
	_l(" ")
	_l("今日目标：行驶%d公里（%d/%d）" % [int(GS.km_required()), int(GS.km_today), int(GS.km_required())], UITheme.SYS)


func _friends() -> void:
	_l("好友 / 认识的人（NPC 会记得你对他们做过的事）", UITheme.GOLD)
	var ids: Array = GS.npc.keys()
	ids.sort_custom(func(a, b): return GS.friends.has(a) and not GS.friends.has(b))
	for id in ids:
		var st: Dictionary = GS.npc[id]
		if not st.get("met", false) and not GS.friends.has(id):
			continue
		var tag := "【好友】" if GS.friends.has(id) else ""
		if st.get("blocked", false):
			tag = "【已拉黑】"
		var fv := ("  好感度%d" % int(st["favor"])) if DB.npc(id).get("kind", "") in ["monster", "keeper"] or st.get("favor_shown", false) else ""
		_l("%s%s%s" % [DB.npc_name(id), tag, fv], UITheme.PINK if GS.friends.has(id) else UITheme.TEXT)
		for line in st.get("log", []).slice(-4):
			_l("    · " + line, UITheme.DIM)
		if not st.get("blocked", false) and Chat.pms.has(id):
			var h := _row()
			h.add_child(UITheme.button("私聊", func(): chat_ch = "pm"; pm_with = id; _set_tab("chat"), 60))


func _help() -> void:
	_l("操作说明", UITheme.GOLD, 16)
	var rows := [
		["开车", "W/↑ 加速    S/↓ 刹车    A/D 或 ←/→ 换车道    （手机：屏幕下方的方向键）"],
		["自动巡航", "车会按当前车速一直往前开；刹车停下后再踩油门恢复"],
		["互动", "E / F 或屏幕上的提示按钮：开箱、进站、捡东西。靠近物体时会出现提示"],
		["下车", "停车后点「下车」，可以步行在公路上捡东西、战斗；点「上车」回到车上"],
		["战斗", "点地面移动、点怪物攻击；空格暂停后下令；K 踢（把怪踢进路边浓雾里会直接死亡）"],
		["对话", "点击屏幕任意处、空格或回车翻页；选项可以点，也可以按数字键"],
		["光屏", "Tab / C 打开光屏    I / B 背包    T 公屏    Esc 关闭"],
		["公屏", "大厅是全区玩家；私聊、小群有未读时，按钮会高亮并显示数字"],
		["交易", "别人向你发起的交易会在「交易」页置顶并闪烁；绿色边框的挂单是你现在就能换的"],
		["载具", "「载具」页可以换电池、装配件、升级载具（材料够了按钮才能点）"],
		["存档", "每天早上、进出站点、每过一个游戏小时都会自动存档；「面板」页可以手动存档"],
		["规则", "每天 21:00 前必须跑够当天的公里数，否则判定死亡；路边是浓雾，进去就出不来"],
		["开发者", "F12（手机上连点左上角日期 5 次）打开开发者工具：选天数、改状态、刷物体、跳剧情"],
	]
	for r in rows:
		var h := _row()
		var k := UITheme.label(r[0], UITheme.GOLD)
		k.custom_minimum_size.x = 80 if not GameUI.narrow else 56
		h.add_child(k)
		_wl(r[1], UITheme.TEXT, 680, h)
