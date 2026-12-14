class_name GameMain
extends Node
## Boot: input map, RetroScreen post-process, UI, title screen, world.

static var autostart := false     # set before reloading the scene to skip the title

var screen: RetroScreen
var ui: GameUI
var world: RoadWorld
var title: Control

const KEYS := {
	"throttle": [KEY_W, KEY_UP], "brake": [KEY_S, KEY_DOWN],
	"steer_left": [KEY_A, KEY_LEFT], "steer_right": [KEY_D, KEY_RIGHT],
	"interact": [KEY_E, KEY_F], "attack": [KEY_J, KEY_SPACE], "kick": [KEY_K, KEY_L],
}


func _ready() -> void:
	_input_map()
	screen = RetroScreen.new()
	var pal_path := "res://assets/sprites/road_palette.res"
	if ResourceLoader.exists(pal_path):
		screen.palette = load(pal_path)
	else:
		screen.palette_enabled = false
	screen.ambient = Color(1, 1, 1)
	screen.ground_squash = 0.5
	screen.light_bands = 8
	screen.vignette = 0.25
	add_child(screen)
	# the post-process rect must not swallow clicks meant for the game
	for c in screen.find_children("*", "Control", true, false):
		(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui = GameUI.new()
	add_child(ui)
	if autostart:
		autostart = false
		_start(false)
	else:
		_title()


func _input_map() -> void:
	for a in KEYS:
		if not InputMap.has_action(a):
			InputMap.add_action(a)
		for k in KEYS[a]:
			var e := InputEventKey.new()
			e.physical_keycode = k
			InputMap.action_add_event(a, e)


func _title() -> void:
	GS.phase = "title"
	ui.show_hud(false)
	title = Control.new()
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.theme = UITheme.get_theme()
	ui.root.add_child(title)
	var bg := TitleBackdrop.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.add_child(bg)
	var v := VBoxContainer.new()
	var bw := GameUI.fit_w(300.0, 32.0)
	v.custom_minimum_size = Vector2(bw, 0)
	title.add_child(v)
	var t := UITheme.label("公路求生", UITheme.GOLD, 48)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_constant_override("outline_size", 8)
	t.add_theme_color_override("font_outline_color", Color(0.15, 0.05, 0))
	v.add_child(t)
	var s := UITheme.label("第一阶段 · 七天新手保护期", UITheme.DIM, 12)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	v.add_child(Control.new())
	var nick := LineEdit.new()
	nick.placeholder_text = "网名（默认：戚许）"
	nick.alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(nick)
	v.add_child(UITheme.button("新的旅程", func():
		GS.new_game()
		if nick.text.strip_edges() != "":
			GS.nick = nick.text.strip_edges().left(12)
		_start(true), bw))
	if GS.has_save():
		v.add_child(UITheme.button("继续（自动存档）", func():
			if GS.load_game():
				_start(false), bw))
	if GS.has_save("manual"):
		v.add_child(UITheme.button("读取手动存档", func():
			if GS.load_game("manual"):
				_start(false), bw))
	v.add_child(UITheme.button("存档导入 / 导出", func():
		await ui.save_manager(true, func():
			title.queue_free()
			title = null
			_title()), bw))
	var c := UITheme.label("改编自网文《公路求生：榜一说她要走到公路尽头》", UITheme.DIM)
	c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_child(c)
	var place := func():
		v.reset_size()
		v.position = Vector2((GameUI.W - v.size.x) / 2.0, maxf(16.0, GameUI.H * 0.31 - (60.0 if GameUI.narrow else 0.0)))
		c.size = Vector2(GameUI.W - 24, 0)
		c.reset_size()
		c.size.x = GameUI.W - 24
		c.position = Vector2(12, GameUI.H - c.size.y - 6)
	place.call()
	place.call_deferred()
	ui.layout_changed.connect(place)
	title.tree_exiting.connect(func(): ui.layout_changed.disconnect(place))


func _start(fresh: bool) -> void:
	if title:
		title.queue_free()
		title = null
	world = RoadWorld.new()
	world.ui = ui
	world.screen = screen
	add_child(world)
	move_child(world, 0)
	ui.show_hud(true)
	ui._refresh_hud()
	GS.phase = "drive"
	if fresh:
		world.state = "busy"
		await Story.play_and_wait("intro")
		world.state = "drive"
	Story.notify("loaded", {"day": GS.day})
