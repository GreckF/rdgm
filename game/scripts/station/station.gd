class_name StationWindow
extends Control
## A roadside station shown as a framed "shop screen" (Fallout / Diablo
## town style): painted backdrop on the left with the keeper, menu on the
## right. Data: data/stations.json
##   {"id": {"name", "keeper": npc id, "bg": "#rrggbb", "greet": [cmds],
##           "shop": [{"id": item, "price": coins, "if": cond}],
##           "buy_kinds": ["material"…] or "scrap" (junk job), "services": [{"t", "do", "if"}]}}

signal _closed

var sid := ""
var def := {}
var body: VBoxContainer
var info: Label
var keeper_lbl: Label
var back: Control
var frame: PanelContainer
var split: BoxContainer
var keeper_tex: TextureRect
var _visit_scene_done := false


func run(id: String) -> void:
	sid = id
	def = DB.stations.get(id, {"name": id})
	theme = UITheme.get_theme()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build()
	Story.ui.raise_overlays()
	GS.phase = "station"
	var ui: GameUI = Story.ui
	ui.show_hud(false)
	GS.npc_state(def.get("keeper", id))["met"] = true
	Story.notify("station_enter", {"station": id})
	# a day script may own this visit; otherwise play the generic greeting
	var scene_id := "station_%s_d%d" % [id, GS.day]
	_menu()
	if not DB.scene(scene_id).is_empty():
		await Story.play_and_wait(scene_id)
	elif def.has("greet"):
		await Story.run_and_wait(def["greet"])
	_menu()
	await _closed
	Story.notify("station_exit", {"station": id})
	GS.phase = "drive"
	ui.show_hud(true)


func _build() -> void:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.85)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	frame = PanelContainer.new()
	add_child(frame)
	var h := BoxContainer.new()
	split = h
	frame.add_child(h)
	back = Control.new()
	back.draw.connect(_draw_back)
	back.clip_contents = true
	h.add_child(back)
	var bgp := "res://assets/stations/%s.png" % sid
	if ResourceLoader.exists(bgp):
		var bgt := TextureRect.new()
		bgt.texture = load(bgp)
		bgt.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		bgt.set_anchors_preset(Control.PRESET_FULL_RECT)
		bgt.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		back.add_child(bgt)
		back.set_meta("has_bg", true)
	var keeper: String = def.get("keeper", "")
	var tex: Texture2D = Story.ui.portrait_for(keeper) if keeper != "" else null
	if tex:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		keeper_tex = tr
		back.add_child(tr)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h.add_child(right)
	right.add_child(UITheme.label(def.get("name", sid), UITheme.GOLD, 16))
	keeper_lbl = UITheme.label("", UITheme.DIM)
	right.add_child(keeper_lbl)
	info = UITheme.label("", UITheme.TEXT)
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(info)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(sc)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(body)
	_place()
	Story.ui.layout_changed.connect(_place)
	_refresh_info()


## Landscape: painted shop on the left, menu on the right (880x380).
## Portrait phone: the picture as a strip on top, the menu under it; the
## bottom stays free for the dialog box.
func _place() -> void:
	var W := GameUI.W
	var H := GameUI.H
	split.vertical = GameUI.narrow
	var sz: Vector2
	if GameUI.narrow:
		sz = Vector2(W - 8, H - 150)
		back.custom_minimum_size = Vector2(0, clampf(H * 0.24, 140.0, 220.0))
	else:
		sz = Vector2(minf(880.0, W - 16), clampf(H - 160.0, 220.0, 380.0))
		back.custom_minimum_size = Vector2(minf(420.0, sz.x * 0.45), 0)
	frame.custom_minimum_size = sz
	frame.size = sz
	frame.position = Vector2((W - sz.x) / 2.0, 4.0 if GameUI.narrow else 24.0)
	if keeper_tex:
		var bh := back.custom_minimum_size.y if GameUI.narrow else sz.y - 30.0
		var bw := (sz.x - 30.0) if GameUI.narrow else back.custom_minimum_size.x
		var th := bh * 0.8
		keeper_tex.size = Vector2(th * 200.0 / 260.0, th)
		keeper_tex.position = Vector2((bw - keeper_tex.size.x) / 2.0, bh - th)
	back.queue_redraw()


func _refresh_info() -> void:
	var keeper: String = def.get("keeper", "")
	if keeper != "":
		keeper_lbl.text = "%s   好感度 %d" % [DB.npc_name(keeper), int(GS.npc_state(keeper)["favor"])]
	info.text = "求生币：%s    背包 %d/%d" % [DB._num(GS.coins), GS.used_slots(), GS.bag_slots]
	# the day's deadline: in a station the clock runs on what you do here
	var f := GS.km_forecast()
	if f["need"] > 0.0:
		info.text += "\n现在 %s，今日还差 %d 公里，赶完约需 %.1f 小时（21:00 停驶）" % [GS.clock_text(), int(ceilf(f["need"])), f["hours_need"]]
		if not f["ok"]:
			info.text += "  ⚠ 来不及了！"
		info.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35) if f["hours_need"] > f["hours_left"] - 1.0 else UITheme.TEXT)


## Painted interior: back wall, counter, shelves, a hanging lamp.
func _draw_back() -> void:
	if back.get_meta("has_bg", false):
		return
	var c := Color.from_string(def.get("bg", "#3b3328"), Color(0.23, 0.2, 0.16))
	var w := back.size.x
	var hh := back.size.y
	back.draw_rect(Rect2(0, 0, w, hh), c.darkened(0.55))
	back.draw_rect(Rect2(0, 0, w, hh * 0.62), c.darkened(0.2))
	for i in 7:   # planks
		back.draw_line(Vector2(0, hh * 0.62 + i * 18), Vector2(w, hh * 0.62 + i * 18), c.darkened(0.7))
	for sx in [20.0, w - 130.0]:   # shelves with junk
		for sy in [60.0, 120.0, 180.0]:
			back.draw_rect(Rect2(sx, sy, 110, 6), c.lightened(0.1))
			var rng := RandomNumberGenerator.new()
			rng.seed = int(sx * 13 + sy)
			var x: float = sx + 4
			while x < sx + 100:
				var bw := rng.randf_range(8, 18)
				var bh := rng.randf_range(10, 30)
				back.draw_rect(Rect2(x, sy - bh, bw, bh), Color.from_hsv(rng.randf(), 0.4, 0.5))
				x += bw + 3
	back.draw_rect(Rect2(40, hh * 0.68, w - 80, 46), c.lightened(0.05))           # counter
	back.draw_rect(Rect2(40, hh * 0.68, w - 80, 6), c.lightened(0.3))
	back.draw_line(Vector2(w / 2, 0), Vector2(w / 2, 40), Color(0.2, 0.2, 0.2), 2)  # lamp
	back.draw_circle(Vector2(w / 2, 46), 9, Color(1, 0.85, 0.5))
	var glow := Color(1, 0.8, 0.4, 0.06)
	for r in [40, 70, 110]:
		back.draw_circle(Vector2(w / 2, 46), r, glow)
	if not Story.ui.portrait_for(def.get("keeper", "")):
		_draw_keeper_silhouette(Vector2(w / 2, hh * 0.68))


func _draw_keeper_silhouette(foot: Vector2) -> void:
	var k: String = def.get("keeper", "")
	var col: Color = {"bear": Color(0.15, 0.12, 0.1), "elephant": Color(0.5, 0.52, 0.55), "fox_purple": Color(0.6, 0.35, 0.75),
			"fox_white": Color(0.98, 0.85, 0.9), "bull_admin": Color(0.4, 0.25, 0.15)}.get(k, Color(0.3, 0.3, 0.3))
	back.draw_circle(foot + Vector2(0, -70), 46, col)                # body
	back.draw_circle(foot + Vector2(0, -140), 34, col.lightened(0.05))  # head
	match k:
		"bear":
			back.draw_circle(foot + Vector2(-26, -168), 12, col)
			back.draw_circle(foot + Vector2(26, -168), 12, col)
		"elephant":
			back.draw_rect(Rect2(foot + Vector2(-8, -130), Vector2(16, 60)), col.darkened(0.1))
			back.draw_circle(foot + Vector2(-40, -140), 22, col.darkened(0.08))
			back.draw_circle(foot + Vector2(40, -140), 22, col.darkened(0.08))
		"fox_purple", "fox_white":
			back.draw_colored_polygon(PackedVector2Array([foot + Vector2(-30, -160), foot + Vector2(-16, -200), foot + Vector2(-6, -165)]), col)
			back.draw_colored_polygon(PackedVector2Array([foot + Vector2(30, -160), foot + Vector2(16, -200), foot + Vector2(6, -165)]), col)
			if k == "fox_white":   # two tails
				back.draw_circle(foot + Vector2(-60, -40), 20, Color(1, 0.75, 0.82))
				back.draw_circle(foot + Vector2(60, -40), 20, Color(1, 0.75, 0.82))
		"bull_admin":
			back.draw_line(foot + Vector2(-30, -165), foot + Vector2(-50, -195), Color(0.9, 0.85, 0.7), 5)
			back.draw_line(foot + Vector2(30, -165), foot + Vector2(50, -195), Color(0.9, 0.85, 0.7), 5)
	back.draw_circle(foot + Vector2(-11, -145), 4, Color(1, 1, 0.9))
	back.draw_circle(foot + Vector2(11, -145), 4, Color(1, 1, 0.9))


## Spending time here: warn when it would cost the day's distance (failing it
## ends the game).
func _time_ok(cost_min: float) -> bool:
	var f := GS.km_forecast(cost_min)
	if f["need"] <= 0.0:
		return true
	var ui: GameUI = Story.ui
	if not f["ok"]:
		return await ui.ask("【警告】这要花 %d 分钟。之后只剩 %.1f 小时，但还差 %d 公里、至少要开 %.1f 小时——今日里程将无法达标，游戏会失败！\n确定还要这么做吗？" % [int(cost_min), f["hours_left"], int(ceilf(f["need"])), f["hours_need"]], "还是要做", "算了，赶路要紧")
	if f["hours_left"] - f["hours_need"] < 1.5:
		return await ui.ask("这要花 %d 分钟。之后只剩 %.1f 小时，还差 %d 公里（约 %.1f 小时），时间会很紧。确定吗？" % [int(cost_min), f["hours_left"], int(ceilf(f["need"])), f["hours_need"]], "确定", "算了")
	return true


func _clear() -> void:
	for c in body.get_children():
		c.queue_free()
	_refresh_info()


func _menu() -> void:
	_clear()
	if GameUI.autoplay:
		_closed.emit.call_deferred()
	if def.has("shop"):
		body.add_child(UITheme.button("购买商品", _shop, 0))
	if def.get("scrap", false) and GS.job == "junk":
		body.add_child(UITheme.button("出售废品（废品回收工）", _scrap, 0))
	if def.has("buy_kinds"):
		body.add_child(UITheme.button("出售物资", _sell, 0))
	for sv in def.get("services", []):
		if sv.has("if") and not Story._cond(sv["if"]):
			continue
		var cmds: Array = sv.get("do", [])
		var cost := 0.0
		for c in cmds:
			if c is Dictionary and c.has("time_add"):
				cost += float(c["time_add"])
		body.add_child(UITheme.button(sv.get("t", "服务"), func():
			if cost > 0.0 and not await _time_ok(cost):
				return
			await Story.run_and_wait(cmds)
			_menu(), 380))
	var talk := "station_%s_talk" % sid
	if not DB.scene(talk).is_empty():
		body.add_child(UITheme.button("聊天", func():
			await Story.play_and_wait(talk)
			_menu(), 380))
	body.add_child(UITheme.button("离开", func(): _closed.emit(), 0))


func _shop() -> void:
	_clear()
	var discount := 1.0
	var keeper: String = def.get("keeper", "")
	if keeper != "" and int(GS.npc_state(keeper)["favor"]) >= 25:
		discount = 0.8
	if discount < 1.0:
		body.add_child(UITheme.label("好感度优惠：8折", UITheme.GREEN))
	for e in def.get("shop", []):
		if e.has("if") and not Story._cond(e["if"]):
			continue
		var id: String = e["id"]
		var price: float = float(e.get("price", 1)) * discount
		var n := int(e.get("n", 1))
		var row := HBoxContainer.new()
		var name_l := UITheme.label("%s%s" % [DB.item_name(id), ("×%d" % n) if n > 1 else ""], UITheme.TEXT)
		name_l.custom_minimum_size.x = 210 if not GameUI.narrow else 0
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.tooltip_text = DB.item(id).get("desc", "")
		name_l.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(name_l)
		row.add_child(UITheme.label("%s币" % DB._num(price), UITheme.GOLD))
		var b := UITheme.button("买", func():
			if GS.coins + 0.0001 < price:
				Story.ui.toast("求生币不足")
				return
			GS.coins -= price
			GS.give(id, n)
			GS.changed.emit("coins")
			Story.notify("bought", {"item": id, "station": sid})
			_refresh_info(), 50)
		row.add_child(b)
		body.add_child(row)
	body.add_child(UITheme.button("返回", _menu, 0))


func _sell() -> void:
	_clear()
	var kinds: Array = def.get("buy_kinds", [])
	var rate := float(def.get("sell_rate", 0.5))
	for id in GS.inv.keys():
		var it := DB.item(id)
		if not kinds.has(it.get("kind", "")):
			continue
		var price := DB.item_value(id) * rate * 0.1
		var row := HBoxContainer.new()
		var nl := UITheme.label("%s ×%d" % [DB.item_name(id), GS.count(id)], UITheme.TEXT)
		nl.custom_minimum_size.x = 210 if not GameUI.narrow else 0
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)
		row.add_child(UITheme.label("%s币/个" % DB._num(price), UITheme.GOLD))
		row.add_child(UITheme.button("卖1", func():
			if GS.take(id, 1, true):
				GS.coins += price
				GS.changed.emit("coins")
				_sell(), 50))
		body.add_child(row)
	body.add_child(UITheme.button("返回", _menu, 0))


## 废品回收工: scrap vehicles / junk collected on the road (items tagged "scrap").
func _scrap() -> void:
	_clear()
	var any := false
	for id in GS.inv.keys():
		var it := DB.item(id)
		if not it.get("tags", []).has("scrap") and it.get("kind", "") != "scrap":
			continue
		any = true
		var price := float(it.get("scrap_price", DB.item_value(id) * 0.2))
		var row := HBoxContainer.new()
		var nl := UITheme.label("%s ×%d" % [DB.item_name(id), GS.count(id)], UITheme.TEXT)
		nl.custom_minimum_size.x = 210 if not GameUI.narrow else 0
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nl)
		row.add_child(UITheme.button("扫描出售", func():
			var ok: bool = await Story.ui.ask("【废品回收工你好，%s鉴定价格为%s求生币，请问是否确定出售？】" % [it.get("scrap_note", DB.item_name(id) + "，"), DB._num(price)], "出售", "算了")
			if ok and GS.take(id, 1, true):
				GS.coins += price
				GS.changed.emit("coins")
				Story.notify("scrap_sold", {"item": id})
			_scrap(), 90))
		body.add_child(row)
	if not any:
		body.add_child(UITheme.label("没有可以出售的废品。", UITheme.DIM))
	body.add_child(UITheme.button("返回", _menu, 0))
