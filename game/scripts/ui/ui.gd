class_name GameUI
extends CanvasLayer
## Story presenter + HUD. Story.ui points here. Everything is built in code
## so the 90s frame theme from UITheme applies everywhere.

signal advance
signal chosen(idx: int)
signal panel_closed
## Emitted after the screen size or orientation changed and W/H were updated.
signal layout_changed

## UI layout size in UI pixels. Not fixed: it follows the screen so the
## 12 px pixel font always lands at a readable size in CSS pixels
## (>= MIN_CSS_TOUCH on phones). Landscape desktop: 960x540 as designed;
## a portrait phone gets e.g. 340x735.
static var W := 960.0
static var H := 540.0
static var portrait := false
## True when the layout is too narrow for side-by-side panels (portrait phones).
static var narrow := false
## CSS px per UI px floor: mouse screens / touch screens.
const MIN_CSS_MOUSE := 1.0
const MIN_CSS_TOUCH := 1.15
## The world (iso view) renders at this base size, widened to the screen.
const WORLD_LANDSCAPE := Vector2i(1280, 720)
const WORLD_PORTRAIT := Vector2i(720, 1280)


## A width that fits the current layout: `px`, or less on narrow screens.
static func fit_w(px: float, margin := 16.0) -> float:
	return minf(px, W - margin)

var root: Control
var hud: Control
var dialog: PanelContainer
var dlg_name: Label
var dlg_text: RichTextLabel
var dlg_portrait: TextureRect
var dlg_more: Label
var sysbox: PanelContainer
var sys_text: RichTextLabel
var choice_box: VBoxContainer
var choice_panel: PanelContainer
var choice_prompt: Label
var toast_box: VBoxContainer
var banner_lbl: Label
var modal: Control
var panel: Node            # GlassPanel, created lazily
var touch: Control

# HUD widgets
var hp_orb: Orb
var fat_orb: Orb
var lbl_day: Label
var lbl_clock: Label
var lbl_km: Label
var lbl_total: Label
var lbl_speed: Label
var bar_km: ProgressBar
var bar_batt: ProgressBar
var lbl_batt: Label
var lbl_power: Label
var btn_panel: Button
var btn_chat: Button
var chat_ticker: RichTextLabel
var _hud_top: PanelContainer
var _hud_tr: HBoxContainer

static var autoplay := false   # tests: answer everything instantly

var _typing := false
var _skip := false
var _busy_dialog := 0
var _tw_speed := 60.0   # chars/sec
var _auto := false


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.theme = UITheme.get_theme()
	root.position = Vector2.ZERO
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_measure()
	_build_hud()
	_build_touch()
	_build_dialog()
	_build_sysbox()
	_build_choice()
	_build_toasts()
	_build_banner()
	Story.ui = self
	GS.toast.connect(toast)
	GS.changed.connect(func(_w): _refresh_hud())
	GS.item_changed.connect(func(_a, _b, _c): _refresh_hud())
	Chat.message.connect(_on_chat)
	Chat.unread_changed.connect(_on_unread)
	get_viewport().size_changed.connect(_on_resized)
	_layout()
	_layout.call_deferred()   # again once the containers have sized themselves


# ---------------------------------------------------------------------------
# screen size / orientation
# ---------------------------------------------------------------------------

var _resize_pending := false

func _on_resized() -> void:
	# coalesce the burst of size_changed a rotation (and our own
	# content_scale_size change) produces
	if _resize_pending:
		return
	_resize_pending = true
	await get_tree().process_frame
	_resize_pending = false
	_measure()
	_layout()
	layout_changed.emit()


## Screen size in CSS pixels (what the player's eye sees).
func _css_size() -> Vector2:
	if OS.has_feature("web"):
		var w = JavaScriptBridge.eval("window.innerWidth", true)
		var h = JavaScriptBridge.eval("window.innerHeight", true)
		if w != null and h != null and float(w) > 0.0 and float(h) > 0.0:
			return Vector2(float(w), float(h))
	var ws := Vector2(DisplayServer.window_get_size())
	return ws / maxf(DisplayServer.screen_get_scale(), 1.0)


## Picks the world base size for the orientation and the UI size/scale.
func _measure() -> void:
	var css := _css_size()
	if css.x < 160.0 or css.y < 160.0:   # headless / minimised: keep the design size
		css = Vector2(1280, 720)
	portrait = css.y > css.x * 1.05
	var win := get_window()
	var base := WORLD_PORTRAIT if portrait else WORLD_LANDSCAPE
	if win.content_scale_size != base:
		win.content_scale_size = base
	# what stretch "viewport" + aspect "expand" will show: the base size
	# grown along one axis to the window's shape. Computed, not read back,
	# because the visible rect lags a frame behind a content_scale_size change.
	var aspect := css.x / css.y
	var vis := Vector2(base)
	if aspect > vis.x / vis.y:
		vis.x = vis.y * aspect
	else:
		vis.y = vis.x / aspect
	var min_css := MIN_CSS_TOUCH if _touch_wanted() else MIN_CSS_MOUSE
	var f := maxf(minf(css.x, css.y) / 540.0, min_css)
	W = floorf(css.x / f)
	H = floorf(W * vis.y / vis.x)
	narrow = W < 640.0
	scale = Vector2.ONE * (vis.x / W)
	root.size = Vector2(W, H)
	# world-space text (names over cars, damage numbers): at least as big
	# on screen as 12 px UI text
	UITheme.world_text = clampf(min_css * vis.x / css.x, 1.0, 2.6)


## Places every always-present widget for the current W/H.
func _layout() -> void:
	if not hud:
		return
	var btn_w := 64.0 if not narrow else 54.0
	btn_chat.custom_minimum_size.x = btn_w
	btn_panel.custom_minimum_size.x = btn_w
	_hud_tr.reset_size()
	_hud_tr.position = Vector2(W - _hud_tr.size.x - 6, 6)
	var top_w := 250.0 if not narrow else _hud_tr.position.x - 8.0
	_hud_top.position = Vector2(4, 4)
	_hud_top.custom_minimum_size = Vector2(top_w, 0)
	bar_km.custom_minimum_size.x = 110.0 if not narrow else 40.0
	bar_batt.custom_minimum_size.x = bar_km.custom_minimum_size.x
	_hud_top.reset_size()
	var orb_y := H - 82.0 if not narrow else H - 152.0
	hp_orb.position = Vector2(6, orb_y)
	fat_orb.position = Vector2(80, orb_y)
	lbl_power.position = Vector2(12, orb_y - 18)
	if narrow:
		chat_ticker.position = Vector2(4, _hud_top.position.y + _hud_top.size.y + 4)
		chat_ticker.custom_minimum_size = Vector2(W - 8, 0)
	else:
		chat_ticker.position = Vector2(W - 300, 42)
		chat_ticker.custom_minimum_size = Vector2(294, 0)
	chat_ticker.size.x = chat_ticker.custom_minimum_size.x
	# touch pads: steering bottom-left (right of the orbs when there is room)
	var sx := 170.0 if not narrow else 8.0
	_touch_place("steer_left", Vector2(sx, H - 64))
	_touch_place("steer_right", Vector2(sx + 60, H - 64))
	_touch_place("brake", Vector2(W - 128, H - 64))
	_touch_place("throttle", Vector2(W - 64, H - 64))
	_touch_place("attack", Vector2(W - 64, H - 128))
	_touch_place("kick", Vector2(W - 128, H - 128))
	_place_dialog()
	var sys_w := fit_w(600.0)
	sysbox.custom_minimum_size = Vector2(sys_w, 0)
	sysbox.size = Vector2(sys_w, 0)
	sysbox.position = Vector2((W - sys_w) / 2.0, 120.0 if not narrow else H * 0.2)
	var tw := fit_w(400.0)
	toast_box.custom_minimum_size = Vector2(tw, 0)
	toast_box.size.x = tw
	toast_box.position = Vector2((W - tw) / 2.0, 64.0 if not narrow else H * 0.27)
	banner_lbl.custom_minimum_size = Vector2(W - (160.0 if not narrow else 96.0), 0)   # narrow: clear of the combat buttons on the right
	banner_lbl.size.x = banner_lbl.custom_minimum_size.x
	banner_lbl.position = Vector2((W - banner_lbl.size.x) / 2.0 if not narrow else 8.0, 196.0 if not narrow else H * 0.3)
	if choice_panel.visible:
		_place_choice()


## Shrink-wrap the dialog and system boxes around their current text.
func _fit_boxes() -> void:
	_place_dialog()
	var sys_w := fit_w(600.0)
	sysbox.size = Vector2(sys_w, 0)
	sysbox.reset_size()


func _place_dialog() -> void:
	var dw := 660.0 if not narrow else W - 8.0
	if not narrow and W < 680.0:
		dw = W - 8.0
	dialog.custom_minimum_size = Vector2(dw, 126.0 if not narrow else 110.0)
	dialog.size = Vector2(dw, 0)
	dialog.reset_size()
	dialog.position = Vector2((W - dw) / 2.0, H - dialog.size.y - 6.0)


func _touch_place(action: String, pos: Vector2) -> void:
	for b in touch.get_children():
		if b.get_meta("action", "") == action:
			(b as Control).position = pos


# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------

func _build_hud() -> void:
	hud = Control.new()
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hud)

	# top-left: day, clock, km progress
	var top := PanelContainer.new()
	_hud_top = top
	hud.add_child(top)
	var v := VBoxContainer.new()
	top.add_child(v)
	var row := HBoxContainer.new()
	v.add_child(row)
	lbl_day = UITheme.label("第1天", UITheme.GOLD, 12)
	lbl_day.mouse_filter = Control.MOUSE_FILTER_STOP
	lbl_day.gui_input.connect(_on_day_tap)
	row.add_child(lbl_day)
	lbl_clock = UITheme.label("09:30", UITheme.TEXT)
	row.add_child(lbl_clock)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	lbl_speed = UITheme.label("0km/h", UITheme.DIM)
	row.add_child(lbl_speed)
	var row2 := HBoxContainer.new()
	v.add_child(row2)
	row2.add_child(UITheme.label("里程", UITheme.DIM))
	bar_km = ProgressBar.new()
	bar_km.show_percentage = false
	bar_km.custom_minimum_size = Vector2(110, 9)
	bar_km.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var f := StyleBoxFlat.new()
	f.bg_color = Color(0.75, 0.6, 0.25)
	bar_km.add_theme_stylebox_override("fill", f)
	row2.add_child(bar_km)
	lbl_km = UITheme.label("0/50", UITheme.TEXT)
	row2.add_child(lbl_km)
	var row3 := HBoxContainer.new()
	v.add_child(row3)
	row3.add_child(UITheme.label("电量", UITheme.DIM))
	bar_batt = ProgressBar.new()
	bar_batt.show_percentage = false
	bar_batt.custom_minimum_size = Vector2(110, 9)
	bar_batt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var f2 := StyleBoxFlat.new()
	f2.bg_color = Color(0.3, 0.75, 0.4)
	bar_batt.add_theme_stylebox_override("fill", f2)
	row3.add_child(bar_batt)
	lbl_batt = UITheme.label("100%", UITheme.TEXT)
	row3.add_child(lbl_batt)
	lbl_total = UITheme.label("总里程 0km", UITheme.DIM)
	lbl_total.clip_text = true
	lbl_total.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(lbl_total)

	# bottom-left: health + fatigue orbs (Diablo nod)
	hp_orb = Orb.new()
	hp_orb.color = Color(0.75, 0.08, 0.06)
	hp_orb.caption = "健康"
	hud.add_child(hp_orb)
	fat_orb = Orb.new()
	fat_orb.color = Color(0.2, 0.3, 0.8)
	fat_orb.caption = "疲劳"
	fat_orb.invert = true
	hud.add_child(fat_orb)
	lbl_power = UITheme.label("战斗力 18", UITheme.GOLD)
	hud.add_child(lbl_power)

	# top-right: 光屏 / 聊天 buttons
	var tr := HBoxContainer.new()
	_hud_tr = tr
	hud.add_child(tr)
	btn_chat = UITheme.button("公屏", func(): open_panel("chat"), 64)
	btn_chat.custom_minimum_size.y = 30
	tr.add_child(btn_chat)
	btn_panel = UITheme.button("光屏", func(): open_panel("stats"), 64)
	btn_panel.custom_minimum_size.y = 30
	tr.add_child(btn_panel)

	# chat ticker: last few hall lines, faded, top-right under buttons
	chat_ticker = RichTextLabel.new()
	chat_ticker.bbcode_enabled = true
	chat_ticker.scroll_active = false
	chat_ticker.fit_content = true
	chat_ticker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chat_ticker.add_theme_color_override("default_color", Color(0.85, 0.82, 0.72, 0.85))
	chat_ticker.add_theme_constant_override("outline_size", 3)
	chat_ticker.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	hud.add_child(chat_ticker)
	_refresh_hud()


var _ticker_lines: Array = []

func _on_chat(ch: String, msg: Dictionary) -> void:
	var body := _esc(str(msg.get("t", msg.get("text", ""))))
	if body.length() > 46:
		body = body.substr(0, 45) + "…"
	if ch.begins_with("pm:"):
		if msg.get("me", false):
			return
		Sfx.play("chat_pm", 0.7, 0.0)
		_ticker_lines.append("[color=#ff9ad0]【私聊】%s[/color]：[color=#ffd6ea]%s[/color]" % [_esc(msg.get("from", "")), body])
	elif ch == "group":
		_ticker_lines.append("[color=#9fe8a8]【小群】%s[/color]：%s" % [_esc(msg.get("from", "")), body])
	elif ch == "hall":
		var col := "#e8c870" if msg.get("sys", false) else "#9fc7e8"
		_ticker_lines.append("[color=%s]%s[/color]：%s" % [col, _esc(msg.get("from", "")), body])
	else:
		return
	while _ticker_lines.size() > (5 if not narrow else 3):
		_ticker_lines.pop_front()
	chat_ticker.text = "\n".join(_ticker_lines)


func _on_unread() -> void:
	if not btn_chat:
		return
	var n := int(Chat.unread["pm"]) + int(Chat.unread.get("group", 0))
	btn_chat.text = "公屏" if n == 0 else "公屏 %d" % n
	btn_chat.modulate = Color(1.4, 0.9, 1.1) if n > 0 else Color.WHITE
	var t := Chat.offers.size()
	btn_panel.text = "光屏" if t == 0 else "光屏 %d" % t
	btn_panel.modulate = Color(1.4, 1.25, 0.7) if t > 0 else Color.WHITE


func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


func _refresh_hud() -> void:
	if not lbl_day:
		return
	lbl_day.text = "第%d天" % GS.day
	lbl_clock.text = GS.clock_text()
	var req := GS.km_required()
	bar_km.max_value = req
	bar_km.value = minf(GS.km_today, req)
	lbl_km.text = "%d/%dkm" % [int(GS.km_today), int(req)]
	lbl_total.text = "总里程 %dkm   %s" % [int(GS.km_total), GS.vehicle_name()]
	var ch: float = GS.vehicle.get("charge", 100.0)
	bar_batt.value = ch
	lbl_batt.text = "%d%%" % int(ch)
	hp_orb.value = GS.health / 100.0
	fat_orb.value = GS.fatigue / 100.0
	hp_orb.label = str(int(GS.health))
	fat_orb.label = str(int(GS.fatigue))
	lbl_power.text = "战斗力 %d" % GS.combat_power()


func set_speed(kmh: float) -> void:
	if lbl_speed:
		lbl_speed.text = "%dkm/h" % int(kmh)


func _process(_d: float) -> void:
	# driving pedals are useless on foot / in battle (the combat HUD has its own)
	if touch and hud.visible and _touch_wanted():
		var w: Node = Story.world
		touch.visible = not (w != null and str(w.get("state")) == "battle")
	if lbl_clock:
		lbl_clock.text = GS.clock_text()
		lbl_km.text = "%d/%dkm" % [int(GS.km_today), int(GS.km_required())]
		bar_km.value = minf(GS.km_today, GS.km_required())
		var ch: float = GS.vehicle.get("charge", 100.0)
		bar_batt.value = ch
		lbl_batt.text = "%d%%" % int(ch)


func show_hud(on: bool) -> void:
	hud.visible = on
	touch.visible = on and _touch_wanted()


# ---------------------------------------------------------------------------
# touch controls (phones): steering pad left, pedals right
# ---------------------------------------------------------------------------

func _touch_wanted() -> bool:
	return DisplayServer.is_touchscreen_available() or OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")


func _build_touch() -> void:
	touch = Control.new()
	touch.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(touch)
	_touch_btn("◀", "steer_left", Vector2.ZERO)
	_touch_btn("▶", "steer_right", Vector2.ZERO)
	_touch_btn("刹", "brake", Vector2.ZERO)
	_touch_btn("油", "throttle", Vector2.ZERO)
	_touch_btn("攻", "attack", Vector2.ZERO)
	_touch_btn("踢", "kick", Vector2.ZERO)
	touch.visible = _touch_wanted()


func _touch_btn(t: String, action: String, pos: Vector2) -> void:
	var b := Button.new()
	b.text = t
	b.position = pos
	b.set_meta("action", action)
	b.custom_minimum_size = Vector2(56, 56)
	b.add_theme_font_size_override("font_size", 16)
	b.modulate = Color(1, 1, 1, 0.75)
	b.button_down.connect(func(): Input.action_press(action))
	b.button_up.connect(func(): Input.action_release(action))
	touch.add_child(b)


# ---------------------------------------------------------------------------
# dialog
# ---------------------------------------------------------------------------

func _build_dialog() -> void:
	dialog = PanelContainer.new()
	dialog.visible = false
	dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dialog)
	dialog.gui_input.connect(_on_dialog_input)
	var h := HBoxContainer.new()
	dialog.add_child(h)
	dlg_portrait = TextureRect.new()
	dlg_portrait.custom_minimum_size = Vector2(0, 0)
	dlg_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	dlg_portrait.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	h.add_child(dlg_portrait)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(v)
	dlg_name = UITheme.label("", UITheme.GOLD, 12)
	v.add_child(dlg_name)
	dlg_text = RichTextLabel.new()
	dlg_text.bbcode_enabled = true
	dlg_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dlg_text.scroll_active = false
	# grow the box for long lines on narrow screens; lay out the whole line
	# up front so the typewriter does not make it jump
	dlg_text.fit_content = true
	dlg_text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	dlg_text.mouse_filter = Control.MOUSE_FILTER_PASS
	dlg_text.add_theme_font_size_override("normal_font_size", 12)
	v.add_child(dlg_text)
	dlg_more = UITheme.label("▼", UITheme.GOLD)
	dlg_more.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_child(dlg_more)


func _build_sysbox() -> void:
	# the 公路求生 system voice: gold-bordered box centred near the top
	sysbox = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.02, 0.92)
	sb.border_color = UITheme.SYS
	sb.set_border_width_all(2)
	sb.set_content_margin_all(10)
	sb.shadow_color = Color(1, 0.8, 0.3, 0.25)
	sb.shadow_size = 6
	sysbox.add_theme_stylebox_override("panel", sb)
	sysbox.visible = false
	sysbox.mouse_filter = Control.MOUSE_FILTER_STOP
	sysbox.gui_input.connect(_on_dialog_input)
	root.add_child(sysbox)
	sys_text = RichTextLabel.new()
	sys_text.bbcode_enabled = true
	sys_text.fit_content = true
	sys_text.scroll_active = false
	sys_text.mouse_filter = Control.MOUSE_FILTER_PASS
	sys_text.add_theme_color_override("default_color", UITheme.SYS)
	sysbox.add_child(sys_text)


func _on_dialog_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		_press()


var _dev_taps: Array = []




func open_dev() -> void:
	if GS.phase == "title" or not Story.world:
		return
	for c in root.get_children():
		if c is DevPanel:
			return
	root.add_child(DevPanel.new())


## Five quick taps on the day label open the dev tool (phones have no F12).
func _on_day_tap(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		var now := Time.get_ticks_msec()
		_dev_taps = _dev_taps.filter(func(t): return now - int(t) < 2500)
		_dev_taps.append(now)
		if _dev_taps.size() >= 5:
			_dev_taps.clear()
			open_dev()


func _unhandled_input(e: InputEvent) -> void:
	var tap: bool = e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT
	if (dialog.visible or sysbox.visible) and not choice_panel.visible and tap:
		_press()
		get_viewport().set_input_as_handled()
		return
	if _busy_dialog > 0 and (e.is_action_pressed("ui_accept") or (e is InputEventKey and e.pressed and e.keycode == KEY_SPACE)):
		_press()
		get_viewport().set_input_as_handled()
	if e is InputEventKey and e.pressed and not e.echo and _busy_dialog == 0 and not _modal_open():
		match e.keycode:
			KEY_TAB, KEY_C:
				open_panel("stats")
			KEY_T:
				open_panel("chat")
			KEY_I, KEY_B:
				open_panel("bag")


func _modal_open() -> bool:
	return (panel and panel.visible) or (modal and is_instance_valid(modal))


func _press() -> void:
	if _typing:
		_skip = true
	else:
		advance.emit()


func portrait_for(who: String) -> Texture2D:
	var p := "res://assets/portraits/%s.png" % who
	if who != "" and ResourceLoader.exists(p):
		return load(p)
	return null


## kind: sys | narr | think | me | npc
func say(kind: String, speaker: String, text: String, who: String = "") -> void:
	if kind == "sys":
		Sfx.play("sys_chime", 0.8, 0.0)
	if autoplay:
		print("  [%s] %s：%s" % [kind, speaker, text])
		await get_tree().process_frame
		return
	_busy_dialog += 1
	var lbl: RichTextLabel
	if kind == "sys":
		sysbox.visible = true
		dialog.visible = false
		lbl = sys_text
		text = text if text.begins_with("【") else "【" + text + "】"
		lbl.text = _esc(text)
	else:
		sysbox.visible = false
		dialog.visible = true
		lbl = dlg_text
		var tex: Texture2D = portrait_for(who if kind == "npc" else ("me" if kind in ["me", "think"] else ""))
		dlg_portrait.texture = tex
		var ps := 96.0 if not narrow else 64.0
		dlg_portrait.custom_minimum_size = Vector2(ps, ps) if tex else Vector2.ZERO
		match kind:
			"narr":
				dlg_name.text = ""
				lbl.text = "[color=#b8ad94]" + _esc(text) + "[/color]"
			"think":
				dlg_name.text = speaker
				dlg_name.add_theme_color_override("font_color", UITheme.PINK)
				lbl.text = "[color=#a9c4dd]（" + _esc(text) + "）[/color]"
			"me":
				dlg_name.text = speaker
				dlg_name.add_theme_color_override("font_color", UITheme.PINK)
				lbl.text = _esc(text)
			_:
				dlg_name.text = speaker
				dlg_name.add_theme_color_override("font_color", UITheme.GOLD)
				lbl.text = _esc(text)
	_fit_boxes()
	_fit_boxes.call_deferred()
	# typewriter
	lbl.visible_characters = 0
	dlg_more.visible = false
	_typing = true
	_skip = false
	var total := lbl.get_total_character_count()
	var shown := 0.0
	var frames := 0
	while shown < total and not _skip:
		shown += _tw_speed * get_process_delta_time()
		lbl.visible_characters = int(shown)
		await get_tree().process_frame
		frames += 1
		if frames <= 2:   # the rich text has wrapped at its real width by now
			_fit_boxes()
	lbl.visible_characters = -1
	_typing = false
	dlg_more.visible = true
	await advance
	_busy_dialog -= 1
	# keep the box up if another line follows immediately; hide next frame otherwise
	await get_tree().process_frame
	if _busy_dialog == 0:
		dialog.visible = false
		sysbox.visible = false


## Keep dialog / choices / toasts above windows added later (stations…).
func raise_overlays() -> void:
	for n in [dialog, sysbox, choice_panel, toast_box, banner_lbl]:
		root.move_child(n, root.get_child_count() - 1)


func hide_dialog() -> void:
	dialog.visible = false
	sysbox.visible = false


# ---------------------------------------------------------------------------
# choices
# ---------------------------------------------------------------------------

func _build_choice() -> void:
	choice_panel = PanelContainer.new()
	choice_panel.visible = false
	root.add_child(choice_panel)
	var v := VBoxContainer.new()
	choice_panel.add_child(v)
	choice_prompt = UITheme.label("", UITheme.GOLD)
	choice_prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	choice_prompt.custom_minimum_size.x = fit_w(360.0, 40.0)
	v.add_child(choice_prompt)
	choice_box = VBoxContainer.new()
	v.add_child(choice_box)


func choose(labels: Array, prompt: String = "") -> int:
	if autoplay:
		print("  [choice] %s -> %s" % [prompt, labels[0]])
		await get_tree().process_frame
		return 0
	_busy_dialog += 1
	for c in choice_box.get_children():
		c.queue_free()
	choice_prompt.text = prompt
	choice_prompt.visible = prompt != ""
	var i := 0
	for l in labels:
		var idx := i
		var b := UITheme.button("%d. %s" % [i + 1, l], func(): chosen.emit(idx), fit_w(360.0, 40.0))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size.y = 30
		choice_box.add_child(b)
		i += 1
	choice_prompt.custom_minimum_size.x = fit_w(360.0, 40.0)
	choice_panel.visible = true
	choice_panel.reset_size()
	await get_tree().process_frame
	_place_choice()
	var r: int = await chosen
	choice_panel.visible = false
	_busy_dialog -= 1
	return r


func _place_choice() -> void:
	choice_panel.reset_size()
	var bottom := 140.0 if not narrow else 200.0
	choice_panel.position = Vector2((W - choice_panel.size.x) / 2.0, maxf(40.0, H - bottom - choice_panel.size.y))


func _input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_F12:
		open_dev()
		get_viewport().set_input_as_handled()
		return
	# number keys pick choices
	if choice_panel and choice_panel.visible and e is InputEventKey and e.pressed and not e.echo:
		var n: int = e.keycode - KEY_1
		if n >= 0 and n < choice_box.get_child_count():
			chosen.emit(n)
			get_viewport().set_input_as_handled()


## Modal yes/no question.
func ask(text: String, yes := "是", no := "否") -> bool:
	if autoplay:
		print("  [ask] %s -> %s" % [text, yes])
		await get_tree().process_frame
		return true
	_busy_dialog += 1
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(shade)
	modal = shade
	var p := PanelContainer.new()
	shade.add_child(p)
	var v := VBoxContainer.new()
	p.add_child(v)
	var l := UITheme.label(text, UITheme.SYS)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = fit_w(380.0, 40.0)
	v.add_child(l)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(h)
	var res := [false]
	var done := func(r: bool): res[0] = r; chosen.emit(-1)
	h.add_child(UITheme.button(yes, done.bind(true), 100))
	h.add_child(UITheme.button(no, done.bind(false), 100))
	await get_tree().process_frame
	p.position = (Vector2(W, H) - p.size) / 2.0
	await chosen
	shade.queue_free()
	modal = null
	_busy_dialog -= 1
	return res[0]


## Modal text entry (rename etc.).
func input_text(prompt: String, default := "") -> String:
	if autoplay:
		await get_tree().process_frame
		return default
	_busy_dialog += 1
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(shade)
	modal = shade
	var p := PanelContainer.new()
	shade.add_child(p)
	var v := VBoxContainer.new()
	p.add_child(v)
	var l := UITheme.label(prompt, UITheme.SYS)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = fit_w(380.0, 40.0)
	v.add_child(l)
	var e := LineEdit.new()
	e.text = default
	e.max_length = 12
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(e)
	var ok := UITheme.button("确定", func(): chosen.emit(-3), 120)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(ok)
	e.text_submitted.connect(func(_t): chosen.emit(-3))
	await get_tree().process_frame
	p.position = (Vector2(W, H) - p.size) / 2.0
	e.grab_focus()
	await chosen
	var r := e.text.strip_edges()
	shade.queue_free()
	modal = null
	_busy_dialog -= 1
	return r


## Generic modal with arbitrary content; returns when closed.
func popup(title: String, content: Control, close_text := "关闭") -> void:
	if autoplay:
		print("  [popup] " + title)
		content.queue_free()
		await get_tree().process_frame
		return
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.5)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(shade)
	modal = shade
	var p := PanelContainer.new()
	shade.add_child(p)
	var v := VBoxContainer.new()
	p.add_child(v)
	v.add_child(UITheme.label(title, UITheme.GOLD, 16))
	v.add_child(content)
	var b := UITheme.button(close_text, func(): shade.set_meta("done", true); chosen.emit(-2), 120)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(b)
	await get_tree().process_frame
	p.position = (Vector2(W, H) - p.size) / 2.0
	while not shade.get_meta("done", false):
		await chosen
	shade.queue_free()
	modal = null


## Save export / import window. In game only export is offered (current
## progress); on the title screen both, and `on_imported` runs after a
## successful import into the auto slot.
func save_manager(allow_import := false, on_imported := Callable()) -> void:
	var v := VBoxContainer.new()
	var sw := fit_w(540.0, 40.0)
	v.custom_minimum_size.x = sw
	v.add_theme_constant_override("separation", 6)
	var hint := UITheme.label("存档只保存在当前浏览器里。换手机/电脑、换浏览器或清理浏览器数据前，先导出存档码或存档文件。", UITheme.DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)

	# --- export ---
	v.add_child(UITheme.label("导出", UITheme.GOLD, 14))
	var src_row := HBoxContainer.new()
	v.add_child(src_row)
	var src_info := UITheme.label("", UITheme.TEXT)
	src_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(src_info)
	var out := TextEdit.new()
	out.editable = false
	out.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	out.custom_minimum_size = Vector2(sw, 56)
	out.placeholder_text = "（没有可导出的存档）"
	v.add_child(out)
	var cur := {"d": {}}
	var pick := func(d: Dictionary, what: String):
		cur["d"] = d
		out.text = SaveIO.encode(d) if not d.is_empty() else ""
		src_info.text = "%s：%s" % [what, SaveIO.summary(d)] if not d.is_empty() else ""
	var out_row := HBoxContainer.new()
	v.add_child(out_row)
	var status := UITheme.label("", UITheme.GREEN)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	out_row.add_child(UITheme.button("复制存档码", func():
		if out.text == "":
			return
		SaveIO.copy(out.text)
		status.add_theme_color_override("font_color", UITheme.GREEN)
		status.text = "已复制。粘贴到备忘录或发给自己，换设备时在标题页「存档导入/导出」里粘贴即可。", 130))
	out_row.add_child(UITheme.button("下载存档文件", func():
		if (cur["d"] as Dictionary).is_empty():
			return
		status.add_theme_color_override("font_color", UITheme.GREEN)
		status.text = SaveIO.download(JSON.stringify(cur["d"], "\t"), SaveIO.file_name(cur["d"])), 130))
	if allow_import:
		var auto_d := SaveIO.read_slot("auto")
		var man_d := SaveIO.read_slot("manual")
		if not auto_d.is_empty():
			src_row.add_child(UITheme.button("自动存档", pick.bind(auto_d, "自动存档"), 100))
		if not man_d.is_empty():
			src_row.add_child(UITheme.button("手动存档", pick.bind(man_d, "手动存档"), 100))
		if not auto_d.is_empty():
			pick.call(auto_d, "自动存档")
		elif not man_d.is_empty():
			pick.call(man_d, "手动存档")
	else:
		pick.call(GS.to_dict(), "当前进度")

	# --- import ---
	if allow_import:
		v.add_child(UITheme.label("导入", UITheme.GOLD, 14))
		var inp := TextEdit.new()
		inp.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
		inp.custom_minimum_size = Vector2(sw, 56)
		inp.placeholder_text = "把存档码粘贴到这里（以 %s 开头），或选择存档文件" % SaveIO.PREFIX
		v.add_child(inp)
		var in_row := HBoxContainer.new()
		v.add_child(in_row)
		var fail := func(msg: String):
			status.add_theme_color_override("font_color", UITheme.RED)
			status.text = msg
		var do_import := func(text: String):
			var r := SaveIO.decode(text)
			if not r["ok"]:
				fail.call("导入失败：" + str(r["err"]))
				return
			var d: Dictionary = r["data"]
			var q := "导入这个存档？\n%s" % SaveIO.summary(d)
			var old := SaveIO.read_slot("auto")
			if not old.is_empty():
				q += "\n\n会覆盖现在的自动存档：\n%s" % SaveIO.summary(old)
			if not await ask(q, "导入", "取消"):
				return
			if not SaveIO.write_slot(d, "auto"):
				fail.call("导入失败：无法写入存档")
				return
			toast("存档已导入：" + SaveIO.summary(d))
			var shade := v.get_parent().get_parent().get_parent()
			shade.set_meta("done", true)
			chosen.emit(-2)
			if on_imported.is_valid():
				on_imported.call()
		in_row.add_child(UITheme.button("从剪贴板粘贴", func():
			SaveIO.paste(func(t: String):
				if t.strip_edges() == "":
					fail.call("剪贴板是空的，或浏览器不允许读取——请长按/Ctrl+V 粘贴到上面的框里")
				else:
					inp.text = t.strip_edges()), 130))
		in_row.add_child(UITheme.button("选择存档文件", func():
			SaveIO.pick_file(func(t: String):
				inp.text = t.strip_edges()
				do_import.call(t)), 130))
		in_row.add_child(UITheme.button("导入", func(): do_import.call(inp.text), 100))
	v.add_child(status)
	await popup("存档导入 / 导出" if allow_import else "导出存档", v)


# ---------------------------------------------------------------------------
# toast + banner
# ---------------------------------------------------------------------------

func _build_toasts() -> void:
	toast_box = VBoxContainer.new()
	toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(toast_box)


func toast(text: String) -> void:
	if text.begins_with("获得"):
		Sfx.play("item_get", 0.7)
	if autoplay:
		print("  [toast] " + text)
	var l := UITheme.label(text, UITheme.SYS)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_constant_override("outline_size", 4)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	toast_box.add_child(l)
	while toast_box.get_child_count() > 5:
		toast_box.get_child(0).free()
	var tw := l.create_tween()
	tw.tween_interval(2.6)
	tw.tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)


func _build_banner() -> void:
	banner_lbl = UITheme.label("", UITheme.SYS, 16)
	banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_lbl.add_theme_constant_override("outline_size", 6)
	banner_lbl.add_theme_color_override("font_outline_color", Color(0.15, 0.05, 0))
	banner_lbl.modulate.a = 0
	banner_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(banner_lbl)


func banner(text: String) -> void:
	banner_lbl.text = text
	var tw := banner_lbl.create_tween()
	banner_lbl.modulate.a = 0
	tw.tween_property(banner_lbl, "modulate:a", 1.0, 0.4)
	tw.tween_interval(3.5)
	tw.tween_property(banner_lbl, "modulate:a", 0.0, 0.8)


## Full-screen title card (day start, chapter).
## A small "saved" mark in the corner that fades out.
func saved_hint() -> void:
	var l := UITheme.label("◆ 已自动存档", UITheme.DIM)
	l.position = Vector2(W - 110, H - 22) if not narrow else Vector2(W - 110, H - 214)
	root.add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(1.2)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)


func card(title: String, sub := "", hold := 2.2) -> void:
	if autoplay:
		print("== %s  %s" % [title, sub])
		hold = 0.05
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 1)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(shade)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(v)
	var t := UITheme.label(title, UITheme.GOLD, 24)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	if sub != "":
		var s := UITheme.label(sub, UITheme.DIM, 12)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(s)
	shade.modulate.a = 0
	var tw := shade.create_tween()
	tw.tween_property(shade, "modulate:a", 1.0, 0.5)
	tw.tween_interval(hold)
	tw.tween_property(shade, "modulate:a", 0.0, 0.7)
	await tw.finished
	shade.queue_free()


func fade(to_black: bool, time := 0.5) -> void:
	var shade: ColorRect = root.get_node_or_null("Fade")
	if shade == null:
		shade = ColorRect.new()
		shade.name = "Fade"
		shade.color = Color.BLACK
		shade.set_anchors_preset(Control.PRESET_FULL_RECT)
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shade.modulate.a = 0.0
		root.add_child(shade)
		root.move_child(shade, 0)
	var tw := shade.create_tween()
	tw.tween_property(shade, "modulate:a", 1.0 if to_black else 0.0, time)
	await tw.finished


# ---------------------------------------------------------------------------
# 光屏 panel, leaderboard, ending
# ---------------------------------------------------------------------------

func open_panel(tab: String = "stats", wait_close := false) -> void:
	if panel == null:
		panel = GlassPanel.new()
		root.add_child(panel)
		panel.closed.connect(func(): panel_closed.emit(); get_tree().paused = false)
	panel.open(tab)
	raise_overlays()
	get_tree().paused = true
	if autoplay:
		await get_tree().process_frame
		panel.close()
		return
	if wait_close:
		await panel_closed


func leaderboard() -> void:
	var board: Array = DB.day_info(GS.day).get("leaderboard", [])
	var v := VBoxContainer.new()
	var me_shown := false
	var rank := 1
	for e in board:
		var line := "%2d. %s   %skm   %s" % [rank, e.get("name", ""), DB._num(e.get("km", 0)), e.get("asset", "")]
		v.add_child(UITheme.label(line, UITheme.GOLD if rank <= 3 else UITheme.TEXT))
		rank += 1
	if not me_shown:
		v.add_child(UITheme.label("…", UITheme.DIM))
		v.add_child(UITheme.label("你：%s   %dkm" % [GS.nick, int(GS.km_total)], UITheme.PINK))
	await popup("公路求生排行榜", v)


func ending(id: String) -> void:
	var e: Dictionary = DB.common.get("endings", {}).get(id, {})
	if autoplay:
		print("ENDING %s  km_total %.0f  coins %s  titles %s" % [id, GS.km_total, GS.coins, GS.titles])
		get_tree().quit(0)
		return
	get_tree().paused = false
	await card(e.get("title", "第一阶段结束"), e.get("sub", "新手保护期已结束。公路，才刚刚开始。"), 5.0)
	get_tree().change_scene_to_file("res://scenes/main.tscn")
