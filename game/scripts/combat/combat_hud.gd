class_name CombatHUD
extends Control
## Battle controls on the UI layer (CanvasLayer 100): pause, kick, roll,
## item hot bar, target readout, pause banner; in explore mode the
## interact and "上车" buttons. Works with mouse and touch alike.

var b: Battle
var btn_pause: Button
var btn_kick: Button
var btn_roll: Button
var btn_board: Button
var btn_use: Button
var lbl_pause: Label
var lbl_target: Label
var bar: HBoxContainer
var _slots: Array[Button] = []
var _items_t := 0.0


func setup(battle: Battle) -> void:
	b = battle
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UITheme.get_theme()
	var fighting := not b.is_explore() or not b.units.is_empty()
	btn_pause = _btn("暂停", Vector2.ZERO, Vector2(62, 40), func(): b.set_paused(not b.is_paused()))
	btn_kick = _btn("踢", Vector2.ZERO, Vector2(62, 40), func(): b.kick())
	btn_roll = _btn("翻滚", Vector2.ZERO, Vector2(62, 40), func(): b.roll())
	btn_pause.visible = fighting
	btn_kick.visible = fighting
	btn_roll.visible = fighting
	btn_board = _btn("上车", Vector2.ZERO, Vector2(62, 40), func(): b.get_on())
	btn_board.visible = b.is_explore()
	btn_use = _btn("", Vector2.ZERO, Vector2(160, 34), func(): b.explore_interact())
	btn_use.visible = false
	lbl_pause = UITheme.label("‖ 已暂停 —— 点地面移动、点怪物攻击，按技能排队；[空格]/继续 恢复", UITheme.SYS, 14)
	lbl_pause.add_theme_constant_override("outline_size", 5)
	lbl_pause.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl_pause.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_pause.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl_pause.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl_pause.visible = false
	add_child(lbl_pause)
	lbl_target = UITheme.label("", UITheme.TEXT, 12)
	lbl_target.add_theme_constant_override("outline_size", 4)
	lbl_target.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl_target.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_target.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lbl_target)
	bar = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)
	refresh_items()
	GS.item_changed.connect(_on_items)
	_place()
	(Story.ui as GameUI).layout_changed.connect(_place)


## Right-hand column under the HUD's top-right buttons; the hot bar and
## target line along the bottom. Re-run when the screen rotates.
func _place() -> void:
	var W := GameUI.W
	var H := GameUI.H
	var x := W - 70.0
	var y0 := 104.0 if not GameUI.narrow else 130.0
	btn_board.position = Vector2(x, y0)
	btn_pause.position = Vector2(x, y0 + 46)
	btn_kick.position = Vector2(x, y0 + 92)
	btn_roll.position = Vector2(x, y0 + 138)
	btn_use.position = Vector2(W / 2 - 80, H - (190.0 if not GameUI.narrow else 200.0))
	lbl_pause.position = Vector2(8, 150.0 if not GameUI.narrow else H * 0.35)
	lbl_pause.size = Vector2(W - 16, 20)
	lbl_target.position = Vector2(0, H - 68)
	lbl_target.size = Vector2(W, 18)
	_place_bar()


func _place_bar() -> void:
	bar.reset_size()
	bar.position = Vector2((GameUI.W - bar.size.x) / 2.0, GameUI.H - 46)


func _exit_tree() -> void:
	if GS.item_changed.is_connected(_on_items):
		GS.item_changed.disconnect(_on_items)


func _on_items(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	refresh_items()


func _btn(text: String, pos: Vector2, sz: Vector2, cb: Callable) -> Button:
	var bt := Button.new()
	bt.text = text
	bt.position = pos
	bt.custom_minimum_size = sz
	bt.size = sz
	bt.focus_mode = Control.FOCUS_NONE
	bt.add_theme_font_size_override("font_size", 14)
	bt.pressed.connect(cb)
	add_child(bt)
	return bt


func refresh_items() -> void:
	for s in _slots:
		s.queue_free()
	_slots.clear()
	if b == null or (b.is_explore() and b.units.is_empty()):
		return
	var items := CombatRules.hotbar_items()
	for i in items.size():
		var it: Dictionary = items[i]
		var bt := Button.new()
		bt.focus_mode = Control.FOCUS_NONE
		bt.custom_minimum_size = Vector2(62, 38)
		bt.add_theme_font_size_override("font_size", 12)
		var nm := String(it["name"])
		if nm.length() > 4:
			nm = nm.substr(0, 4)
		bt.text = "%d %s×%d" % [i + 1, nm, GS.count(String(it["id"]))]
		bt.tooltip_text = "%s  健康+%d" % [String(it["name"]), int(float(it["heal"]))]
		var idx := i
		bt.pressed.connect(func(): b.use_slot(idx))
		bar.add_child(bt)
		_slots.append(bt)
	_place_bar.call_deferred()


## Called by the battle every frame it simulates (and while paused).
func refresh() -> void:
	if b == null:
		return
	var paused := b.is_paused()
	btn_pause.text = "继续" if paused else "暂停"
	lbl_pause.visible = paused
	var kc: float = b._kick_cd
	btn_kick.text = "踢" if kc <= 0.0 else "踢 %.1f" % kc
	btn_kick.modulate = Color(1, 1, 1) if kc <= 0.0 else Color(0.6, 0.6, 0.6)
	var rc: float = b._roll_cd
	btn_roll.text = "翻滚" if rc <= 0.0 else "滚 %.1f" % rc
	btn_roll.modulate = Color(1, 1, 1) if rc <= 0.0 else Color(0.6, 0.6, 0.6)
	var t := b.me.target
	if t and not t.dead:
		lbl_target.text = "目标：%s  %d/%d" % [t.name, int(ceilf(maxf(t.hp, 0.0))), int(t.max_hp)]
	else:
		lbl_target.text = ""
	if b.is_explore():
		var nt := b.near_thing()
		if nt:
			btn_use.text = "[E] %s%s" % [nt.interact, nt.label]
			btn_use.visible = true
		elif b.near_car():
			btn_use.text = "[E] 上车"
			btn_use.visible = true
		else:
			btn_use.visible = false
